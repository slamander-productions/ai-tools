# Claude Usage Bar - zwei Balken (5h-Session, Woche) mit Zeit-Marker, sitzt auf der Windows-Taskleiste.
# Rechtsklick = Menue, Ziehen = verschieben.
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)] public struct WinRect { public int Left, Top, Right, Bottom; }
public static class Win {
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("shell32.dll")] public static extern int SHQueryUserNotificationState(out int state);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out WinRect r);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int index);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int max);
}
'@

$dir     = Split-Path -Parent $MyInvocation.MyCommand.Path
# Nutzerdaten liegen ausserhalb des Programmordners, damit Updates sie nie ueberschreiben
$dataDir = Join-Path $env:LOCALAPPDATA 'ClaudeUsageBar'
if (-not (Test-Path $dataDir)) { $null = New-Item -ItemType Directory -Path $dataDir }
$cache   = Join-Path $dataDir 'usage.json'      # letzter erfolgreicher Abruf
$posFile = Join-Path $dataDir 'position.txt'
$cfgFile = Join-Path $dataDir 'config.json'
$verFile = Join-Path $dir 'VERSION'
$version = if (Test-Path $verFile) { (Get-Content $verFile -Raw).Trim() } else { '?' }
$cred    = Join-Path $env:USERPROFILE '.claude\.credentials.json'
$W = 238; $H = 34; $OX = 18   # $OX = Platz links fuer das Logo
$MIN_INTERVAL = 30

$script:interval = 60
if (Test-Path $cfgFile) { try { $script:interval = [int](Get-Content $cfgFile -Raw | ConvertFrom-Json).intervalSeconds } catch {} }
$script:interval = [math]::Max($MIN_INTERVAL, $script:interval)
function Save-Config { @{ intervalSeconds = $script:interval } | ConvertTo-Json | Set-Content $cfgFile }

function ToUtc($v) {
    if ($v -is [datetime]) { return $v.ToUniversalTime() }
    [datetimeoffset]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
}

$script:data = $null      # zuletzt bekannte Werte (live oder Cache)
$script:status = ''       # Fehlertext, leer = alles ok
$script:stale = $false
$script:backoff = 0
$script:nextFetch = [datetime]::MinValue
$script:job = $null

# Cache beim Start laden, damit sofort etwas sichtbar ist
try {
    $j = Get-Content $cache -Raw -ErrorAction Stop | ConvertFrom-Json
    $script:data = @{
        five  = @{ used = [double]$j.fiveHour.percentUsed; reset = ToUtc $j.fiveHour.resetsAt; hours = 5 }
        week  = @{ used = [double]$j.weekly.percentUsed;   reset = ToUtc $j.weekly.resetsAt;   hours = 168 }
        stamp = (Get-Item $cache).LastWriteTime
    }
    $script:stale = $true
} catch {}

# Abruf laeuft im Hintergrund, damit die Oberflaeche nie haengt
$fetchScript = {
    param($credPath)
    $res = @{ ok = $false; msg = ''; retry = 0 }
    try {
        if (-not (Test-Path $credPath)) { $res.msg = 'Keine Anmeldung gefunden (claude starten und anmelden)'; return $res }
        $o = (Get-Content $credPath -Raw | ConvertFrom-Json).claudeAiOauth
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod -Uri 'https://api.anthropic.com/api/oauth/usage' -TimeoutSec 15 -Headers @{
            Authorization = "Bearer $($o.accessToken)"; 'anthropic-beta' = 'oauth-2025-04-20' }
        $res.ok = $true
        $res.fiveUsed = [double]$r.five_hour.utilization; $res.fiveReset = [string]$r.five_hour.resets_at
        $res.weekUsed = [double]$r.seven_day.utilization; $res.weekReset = [string]$r.seven_day.resets_at
    } catch {
        $res.msg = $_.Exception.Message
        try {
            $resp = $_.Exception.Response
            if ($resp) {
                $res.code = [int]$resp.StatusCode
                $ra = $resp.Headers['Retry-After']; if ($ra) { $res.retry = [int]$ra }
            }
        } catch {}
        if ($o -and $o.expiresAt -and ([DateTimeOffset]::FromUnixTimeMilliseconds($o.expiresAt) -lt [DateTimeOffset]::UtcNow)) {
            $res.msg = 'Token abgelaufen - einmal "claude" starten, dann geht es weiter'
        }
    }
    return $res
}

function Start-Fetch {
    if ($script:job) { return }
    $ps = [powershell]::Create()
    $null = $ps.AddScript($fetchScript).AddArgument($cred)
    $script:job = @{ ps = $ps; handle = $ps.BeginInvoke() }
}

function Finish-Fetch {
    $ps = $script:job.ps
    $res = $null
    try { $res = $ps.EndInvoke($script:job.handle) | Select-Object -Last 1 } catch { $res = @{ ok = $false; msg = $_.Exception.Message; retry = 0 } }
    $ps.Dispose(); $script:job = $null
    if ($res.ok) {
        $script:data = @{
            five  = @{ used = $res.fiveUsed; reset = ToUtc $res.fiveReset; hours = 5 }
            week  = @{ used = $res.weekUsed; reset = ToUtc $res.weekReset; hours = 168 }
            stamp = Get-Date
        }
        $script:status = ''; $script:stale = $false; $script:backoff = 0
        $script:nextFetch = (Get-Date).AddSeconds($script:interval)
        try {
            @{ fiveHour = @{ percentUsed = $res.fiveUsed; resetsAt = $res.fiveReset }
               weekly   = @{ percentUsed = $res.weekUsed; resetsAt = $res.weekReset } } | ConvertTo-Json | Set-Content $cache
        } catch {}
    } else {
        $script:stale = $true
        $script:status = if ($res.code -eq 429) { 'Anthropic begrenzt die Abfragen (429) - Anzeige wartet und versucht es spaeter erneut' } else { [string]$res.msg }
        $script:backoff = if ($script:backoff -eq 0) { [math]::Max($script:interval * 2, 120) } else { [math]::Min($script:backoff * 2, 900) }
        $wait = [math]::Max($script:backoff, [int]$res.retry)
        $script:nextFetch = (Get-Date).AddSeconds($wait)
    }
}

function Elapsed($w) {
    $dur   = [timespan]::FromHours($w.hours)
    $start = $w.reset - $dur
    $e = ([datetime]::UtcNow - $start).TotalSeconds / $dur.TotalSeconds * 100
    [math]::Max(0, [math]::Min(100, $e))
}

$form = New-Object Windows.Forms.Form
$form.FormBorderStyle = 'None'; $form.ShowInTaskbar = $false; $form.TopMost = $true
$form.StartPosition = 'Manual'; $form.Size = New-Object Drawing.Size($W, $H)
$form.BackColor = [Drawing.Color]::FromArgb(32, 32, 32)
$sc = [Windows.Forms.Screen]::PrimaryScreen
if (Test-Path $posFile) {
    $p = (Get-Content $posFile -Raw).Trim() -split ','
    $form.Location = New-Object Drawing.Point([int]$p[0], [int]$p[1])
} else {
    $tbTop = $sc.WorkingArea.Bottom
    $tbH = $sc.Bounds.Bottom - $tbTop
    $y = if ($tbH -gt 0) { $tbTop + [int](($tbH - $H) / 2) } else { $sc.Bounds.Bottom - $H - 4 }
    $form.Location = New-Object Drawing.Point(($sc.Bounds.Right - 520 - $W), $y)
}
$dbl = [Windows.Forms.Control].GetProperty('DoubleBuffered', [Reflection.BindingFlags]'NonPublic,Instance')
$dbl.SetValue($form, $true)

$tip = New-Object Windows.Forms.ToolTip

$form.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    $font = New-Object Drawing.Font('Segoe UI', 7)
    # Claude-Funke (zwoelf Strahlen) links neben den Balken
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(217, 119, 87), 1.8)
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $cx = 9; $cy = $H / 2
    for ($i = 0; $i -lt 12; $i++) {
        $a = $i * [math]::PI / 6; $len = if ($i % 2) { 5.5 } else { 7.5 }
        $g.DrawLine($pen, $cx + 1.5 * [math]::Cos($a), $cy + 1.5 * [math]::Sin($a), $cx + $len * [math]::Cos($a), $cy + $len * [math]::Sin($a))
    }
    $txt  = [Drawing.Brushes]::Gainsboro
    foreach ($r in @(@('5h', 'five', 5), @('Wo', 'week', 21))) {
        $y = $r[2]; $x0 = 22 + $OX; $bw = $W - $x0 - 34; $bh = 9
        $g.DrawString($r[0], $font, $txt, 2 + $OX, $y - 3)
        $g.FillRectangle((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(64, 64, 64))), $x0, $y, $bw, $bh)
        if ($script:data) {
            $w = $script:data[$r[1]]
            $used = [math]::Max(0, [math]::Min(100, $w.used)); $el = Elapsed $w
            $col = if ($used -le $el) { [Drawing.Color]::FromArgb(80, 200, 120) }
                   elseif ($used -le $el + 10) { [Drawing.Color]::FromArgb(240, 190, 60) }
                   else { [Drawing.Color]::FromArgb(235, 90, 80) }
            $g.FillRectangle((New-Object Drawing.SolidBrush($col)), $x0, $y, [float]($bw * $used / 100), $bh)
            $mx = $x0 + [float]($bw * $el / 100)
            $g.DrawLine((New-Object Drawing.Pen([Drawing.Color]::White, 2)), $mx, $y - 2, $mx, $y + $bh + 2)
            $g.DrawString(('{0:0}%' -f $used), $font, $txt, $x0 + $bw + 3, $y - 3)
        } else {
            $g.DrawString('keine Daten', $font, $txt, $x0 + 4, $y - 3)
        }
    }
    # orangener Punkt = Werte sind nicht aktuell
    if ($script:stale) { $g.FillEllipse([Drawing.Brushes]::Orange, $W - 8, 2, 6, 6) }
})

function Update-Tip {
    if (-not $script:data) { $tip.SetToolTip($form, $script:status); return }
    $f = $script:data.five; $k = $script:data.week
    $t = "Claude Usage Bar $version`n5h: {0:0}% verbraucht, {1:0}% der Zeit um`nWoche: {2:0}% verbraucht, {3:0}% der Zeit um`nStand: {4:HH:mm:ss}" -f `
        $f.used, (Elapsed $f), $k.used, (Elapsed $k), $script:data.stamp
    if ($script:status) { $t += "`n! $script:status" }
    $tip.SetToolTip($form, $t)
}

# Taskleiste klaut gern den Vordergrund: ohne Aktivierung wieder nach oben legen
function Keep-OnTop {
    $HWND_TOPMOST = [IntPtr](-1)
    # NOSIZE | NOMOVE | NOACTIVATE | SHOWWINDOW
    [void][Win]::SetWindowPos($form.Handle, $HWND_TOPMOST, 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010 -bor 0x0040)
}

# Vollbild erkennen: Vordergrundfenster ohne Titelleiste, das den ganzen Monitor der Leiste fuellt
# (Video, Spiel, F11-Browser, Praesentation). Desktop und Taskleiste zaehlen nicht.
function Test-Fullscreen {
    # 1) Windows selbst weiss, ob eine Vollbild-/Praesentations-Anwendung laeuft (2 = Vollbild, 3 = Direct3D-Vollbild, 4 = Praesentation, 7 = Store-App)
    $st = 0
    if ([Win]::SHQueryUserNotificationState([ref]$st) -eq 0 -and @(2, 3, 4, 7) -contains $st) { return $true }
    # 2) Eigene Pruefung des Vordergrundfensters
    $h = [Win]::GetForegroundWindow()
    if ($h -eq [IntPtr]::Zero -or $h -eq $form.Handle) { return $false }
    $sb = New-Object Text.StringBuilder 64
    [void][Win]::GetClassName($h, $sb, 64)
    if (@('Progman', 'WorkerW', 'Shell_TrayWnd', 'Shell_SecondaryTrayWnd') -contains $sb.ToString()) { return $false }
    if (([Win]::GetWindowLong($h, -16) -band 0xC00000) -ne 0) { return $false }   # GWL_STYLE, WS_CAPTION
    $r = New-Object WinRect
    if (-not [Win]::GetWindowRect($h, [ref]$r)) { return $false }
    $mine = [Windows.Forms.Screen]::FromHandle($form.Handle).Bounds
    $theirs = [Windows.Forms.Screen]::FromHandle($h).Bounds
    if (-not $mine.Equals($theirs)) { return $false }   # Vollbild auf anderem Monitor stoert nicht
    return ($r.Left -le $theirs.Left -and $r.Top -le $theirs.Top -and $r.Right -ge $theirs.Right -and $r.Bottom -ge $theirs.Bottom)
}
$script:hidden = $false

function Test-TrayActive {
    $h = [Win]::GetForegroundWindow()
    $sb = New-Object Text.StringBuilder 64
    [void][Win]::GetClassName($h, $sb, 64)
    return (@('Shell_TrayWnd', 'Shell_SecondaryTrayWnd') -contains $sb.ToString())
}

# Verschieben per Ziehen
$script:drag = $null
$form.Add_MouseDown({ param($s, $e) if ($e.Button -eq 'Left') { $script:drag = $e.Location } })
$form.Add_MouseMove({ param($s, $e) if ($script:drag) {
    $form.Location = New-Object Drawing.Point(($form.Left + $e.X - $script:drag.X), ($form.Top + $e.Y - $script:drag.Y)) } })
$form.Add_MouseUp({ if ($script:drag) { $script:drag = $null; "$($form.Left),$($form.Top)" | Set-Content $posFile } })

$menu = New-Object Windows.Forms.ContextMenuStrip
$null = $menu.Items.Add('Jetzt aktualisieren', $null, { $script:backoff = 0; $script:nextFetch = [datetime]::MinValue })

$sub = New-Object Windows.Forms.ToolStripMenuItem('Aktualisierung alle ...')
foreach ($s in 30, 60, 120, 300, 600) {
    $it = New-Object Windows.Forms.ToolStripMenuItem("$s Sekunden")
    $it.Tag = $s; $it.Checked = ($s -eq $script:interval)
    $it.Add_Click({
        param($sender, $e)
        $script:interval = [int]$sender.Tag
        foreach ($o in $sub.DropDownItems) { $o.Checked = ($o.Tag -eq $script:interval) }
        Save-Config
        if (-not $script:stale) { $script:nextFetch = (Get-Date).AddSeconds($script:interval) }
    })
    $null = $sub.DropDownItems.Add($it)
}
$null = $menu.Items.Add($sub)

$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'ClaudeUsageBar.lnk'
$auto = New-Object Windows.Forms.ToolStripMenuItem('Mit Windows starten')
$auto.Checked = Test-Path $lnk
$auto.Add_Click({
    if (Test-Path $lnk) { Remove-Item $lnk; $auto.Checked = $false }
    else {
        $sh = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $sh.TargetPath = 'wscript.exe'; $sh.Arguments = '"' + (Join-Path $dir 'Start.vbs') + '"'
        $sh.WorkingDirectory = $dir; $sh.Save(); $auto.Checked = $true
    }
})
$null = $menu.Items.Add($auto)
$null = $menu.Items.Add("Auf Updates pruefen (v$version)", $null, {
    $upd = Join-Path $dir 'Update.ps1'
    if (-not (Test-Path $upd)) { return }
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $upd 2>&1 | Out-String
    if ($out -match 'UPDATED') {
        [void][Windows.Forms.MessageBox]::Show('Update installiert. Die Leiste startet neu.', 'Claude Usage Bar')
        Start-Process wscript.exe ('"' + (Join-Path $dir 'Start.vbs') + '"')
        $form.Close()
    } else {
        [void][Windows.Forms.MessageBox]::Show($out.Trim(), 'Claude Usage Bar')
    }
})
$null = $menu.Items.Add('Beenden', $null, { $form.Close() })
$form.ContextMenuStrip = $menu

# Ein Takt pro Sekunde: Abruf anstossen/abholen, Zeit-Marker weiterruecken, oben halten
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 1000
$timer.Add_Tick({
    if ($script:job -and $script:job.handle.IsCompleted) { Finish-Fetch }
    if (-not $script:job -and (Get-Date) -ge $script:nextFetch) { Start-Fetch }
    Update-Tip
    if (Test-Fullscreen) {
        if (-not $script:hidden) { [void][Win]::ShowWindow($form.Handle, 0); $script:hidden = $true }
    } else {
        # Nur nach oben holen, wenn noetig: nicht mehr topmost oder Taskleiste/Startmenue war zuletzt aktiv.
        # Staendiges Neu-Setzen wuerde die Leiste auch ueber andere Topmost-Fenster schieben.
        $isTop = ([Win]::GetWindowLong($form.Handle, -20) -band 0x8) -ne 0
        $needTop = $script:hidden -or -not $isTop -or (Test-TrayActive)
        $script:hidden = $false
        if ($needTop) { Keep-OnTop }
    }
    $form.Invalidate()
})
$form.Add_FormClosed({ $timer.Stop(); if ($script:job) { $script:job.ps.Stop() } })
$timer.Start()

$form.Add_Shown({ Keep-OnTop })
[Windows.Forms.Application]::Run($form)
