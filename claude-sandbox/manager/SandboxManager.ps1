# Sandbox-Manager: richtet WSL2-Sandboxen für KI-Werkzeuge (Claude Code u. a.) ein und verwaltet sie.
# Läuft unter Windows 10/11 mit Windows PowerShell 5.1 (WinForms), keine zusätzliche Software nötig.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:Root     = Join-Path $env:LOCALAPPDATA 'ClaudeSandbox'
$script:DataFile = Join-Path $script:Root 'sandboxes.json'
$script:Version  = '0.0.0'
foreach ($vf in @((Join-Path $PSScriptRoot 'VERSION'), (Join-Path $PSScriptRoot '..\VERSION'))) {
    if (Test-Path $vf) { $script:Version = (Get-Content $vf -Raw).Trim(); break }
}
$script:Repo     = 'slamander-productions/ai-tools'
$script:Busy     = $false
$script:Base     = 'Ubuntu-24.04'

# ---------------------------------------------------------------- Werkzeuge, die installiert werden können
$script:Tools = [ordered]@{
    claude = @{ Label = 'Claude Code';  Command = 'claude'; Node = $false
                User  = 'curl -fsSL https://claude.ai/install.sh | bash' }
    codex  = @{ Label = 'Codex CLI';    Command = 'codex';  Node = $true
                User  = 'npm install -g @openai/codex' }
    gemini = @{ Label = 'Gemini CLI';   Command = 'gemini'; Node = $true
                User  = 'npm install -g @google/gemini-cli' }
}

# ---------------------------------------------------------------- Daten
function Load-Data {
    $list = @()
    if (Test-Path $script:DataFile) {
        try {
            $j = Get-Content $script:DataFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($s in @($j.sandboxes)) {
                if (-not $s -or -not $s.name) { continue }
                $mounts = @()
                foreach ($m in @($s.mounts)) {
                    if ($m -and $m.path) { $mounts += [pscustomobject]@{ path = [string]$m.path; readOnly = [bool]$m.readOnly; enabled = [bool]$m.enabled } }
                }
                $list += [pscustomobject]@{ name = [string]$s.name; user = [string]$s.user; command = [string]$s.command; mounts = $mounts; imported = [bool]$s.imported }
            }
        } catch { Log "Die Datei $($script:DataFile) ließ sich nicht lesen: $($_.Exception.Message)" }
    }
    $script:Sandboxes = $list
}
function Save-Data {
    New-Item -ItemType Directory -Force -Path $script:Root | Out-Null
    $obj = [pscustomobject]@{ sandboxes = @($script:Sandboxes) }
    ($obj | ConvertTo-Json -Depth 6) | Set-Content -Path $script:DataFile -Encoding UTF8
}

# ---------------------------------------------------------------- Pfade (gleiche Abbildung wie im IDE-Plugin)
function Normalize-Path([string]$p) {
    $s = $p.Trim().Replace('\', '/')
    while ($s.Length -gt 3 -and $s.EndsWith('/')) { $s = $s.Substring(0, $s.Length - 1) }
    if ($s.Length -ge 2 -and $s[1] -eq ':') { $s = ([string]$s[0]).ToUpper() + $s.Substring(1) }
    if ($s.Length -eq 2 -and $s[1] -eq ':') { $s += '/' }
    return $s
}
function Get-Relative([string]$p) {
    $n = Normalize-Path $p
    $drive = $n[0]
    $rest = ''
    if ($n.Length -gt 3) { $rest = $n.Substring(3) }
    if ($drive -eq 'C') { return $rest }
    if ($rest -eq '') { return [string]$drive }
    return "$drive/$rest"
}
function Get-Target([string]$homeDir, [string]$p) {
    $rel = Get-Relative $p
    if ($rel -eq '') { return $homeDir }
    return "$homeDir/$rel"
}
function Get-Display([string]$p) {
    $rel = Get-Relative $p
    if ($rel -eq '') { return '~' }
    return "~/$rel"
}

# ---------------------------------------------------------------- Protokoll und Prozesse
function Log([string]$text) {
    if ($script:LogBox) {
        $script:LogBox.AppendText(($text -replace "`r", '') + "`r`n")
        $script:LogBox.SelectionStart = $script:LogBox.TextLength
        $script:LogBox.ScrollToCaret()
        [System.Windows.Forms.Application]::DoEvents()
    } else { Write-Host $text }
}
function Quote-Arg([string]$a) {
    if ($a -ne '' -and $a -notmatch '[\s"]') { return $a }
    return '"' + ($a -replace '"', '\"') + '"'
}
function Quote-Sh([string]$s) { return "'" + ($s -replace "'", "'\''") + "'" }

# Startet ein Programm, zeigt die Ausgabe live im Protokoll und hält die Oberfläche bedienbar.
function Invoke-Proc {
    param([string]$File, [string[]]$ProcArgs, [string]$Stdin = $null, [switch]$Utf16, [switch]$Quiet)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = (($ProcArgs | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = ($null -ne $Stdin)
    $enc = New-Object System.Text.UTF8Encoding($false)
    if ($Utf16) { $enc = [System.Text.Encoding]::Unicode }
    $psi.StandardOutputEncoding = $enc
    $psi.StandardErrorEncoding = $enc
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    if ($null -ne $Stdin) {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes(($Stdin -replace "`r`n", "`n"))
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $p.StandardInput.Close()
    }
    $out = New-Object System.Text.StringBuilder
    $tOut = $p.StandardOutput.ReadLineAsync()
    $tErr = $p.StandardError.ReadLineAsync()
    $doneOut = $false; $doneErr = $false
    while (-not ($doneOut -and $doneErr)) {
        $progress = $false
        if (-not $doneOut -and $tOut.IsCompleted) {
            $line = $tOut.Result
            if ($null -eq $line) { $doneOut = $true } else { $tOut = $p.StandardOutput.ReadLineAsync(); $progress = $true; $line = ($line -replace "[\0\uFEFF\r]", ''); [void]$out.AppendLine($line); if (-not $Quiet) { Log $line } }
        }
        if (-not $doneErr -and $tErr.IsCompleted) {
            $line = $tErr.Result
            if ($null -eq $line) { $doneErr = $true } else { $tErr = $p.StandardError.ReadLineAsync(); $progress = $true; $line = ($line -replace "[\0\uFEFF\r]", ''); [void]$out.AppendLine($line); if (-not $Quiet) { Log $line } }
        }
        if (-not $progress) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 30 }
    }
    $p.WaitForExit()
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $out.ToString() }
}
function Invoke-Wsl([string[]]$WslArgs, [switch]$Utf16, [switch]$Quiet) {
    return Invoke-Proc -File 'wsl.exe' -ProcArgs $WslArgs -Utf16:$Utf16 -Quiet:$Quiet
}
# Skript in der Distribution ausführen. Es wird erst in eine Datei geschrieben, damit Programme, die stdin lesen
# (apt, curl), das Skript nicht "aufessen".
function Invoke-WslScript([string]$Distro, [string]$User, [string]$Body, [switch]$Quiet) {
    $uargs = @('-d', $Distro)
    if ($User) { $uargs += @('-u', $User) }
    $name = '/tmp/cs-' + [guid]::NewGuid().ToString('N') + '.sh'
    $w = Invoke-Proc -File 'wsl.exe' -ProcArgs ($uargs + @('--cd', '/tmp', '--', 'sh', '-c', "cat > $name")) -Stdin $Body -Quiet
    if ($w.Code -ne 0) { return $w }
    $r = Invoke-Proc -File 'wsl.exe' -ProcArgs ($uargs + @('--cd', '/tmp', '--', 'sh', $name)) -Quiet:$Quiet
    [void](Invoke-Proc -File 'wsl.exe' -ProcArgs ($uargs + @('--', 'rm', '-f', $name)) -Quiet)
    return $r
}
function Set-Busy([bool]$b) {
    $script:Busy = $b
    if ($script:Form) { $script:Form.UseWaitCursor = $b; foreach ($c in $script:BusyControls) { $c.Enabled = -not $b }; if (-not $b) { Update-Buttons } }
}

# ---------------------------------------------------------------- WSL
function Test-WslInstalled {
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { return $false }
    $r = Invoke-Wsl @('--status') -Utf16 -Quiet
    return ($r.Code -eq 0)
}
function Get-DistroNames {
    $r = Invoke-Wsl @('-l', '-q') -Utf16 -Quiet
    if ($r.Code -ne 0) { return @() }
    return @($r.Out -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
function Get-RunningNames {
    $r = Invoke-Wsl @('--list', '--running', '-q') -Utf16 -Quiet
    if ($r.Code -ne 0) { return @() }
    return @($r.Out -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
function Install-Wsl {
    Log 'Installiere WSL (Administratorrechte nötig)...'
    try {
        $p = Start-Process -FilePath 'wsl.exe' -ArgumentList '--install', '--no-distribution' -Verb RunAs -Wait -PassThru
        Log "WSL-Installation beendet (Code $($p.ExitCode)). Danach ist meist ein Neustart von Windows nötig."
        [System.Windows.Forms.MessageBox]::Show("WSL wurde installiert. Starte Windows neu, falls WSL danach nicht funktioniert, und öffne den Manager erneut.", 'WSL', 'OK', 'Information') | Out-Null
    } catch { Log "Abgebrochen oder fehlgeschlagen: $($_.Exception.Message)" }
}
function Ensure-WslVersion {
    $r = Invoke-Wsl @('--version') -Utf16 -Quiet
    $ok = $false
    if ($r.Code -eq 0 -and $r.Out -match '(\d+)\.(\d+)\.(\d+)') {
        $v = [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])"
        $ok = ($v -ge [version]'2.4.4')
    }
    if (-not $ok) {
        Log 'WSL ist zu alt für benannte Distributionen, aktualisiere (wsl --update)...'
        [void](Invoke-Wsl @('--update') -Utf16)
    }
}

# ---------------------------------------------------------------- Sandbox einrichten
function Install-Tools([string]$distro, [string]$user, [string[]]$toolKeys) {
    if (-not $toolKeys -or $toolKeys.Count -eq 0) { return }
    $needNode = $false
    foreach ($k in $toolKeys) { if ($script:Tools[$k].Node) { $needNode = $true } }
    if ($needNode) {
        Log 'Installiere Node.js...'
        $node = @'
export DEBIAN_FRONTEND=noninteractive
if command -v node >/dev/null 2>&1 && [ "$(node -p 'process.versions.node.split(".")[0]')" -ge 20 ]; then exit 0; fi
curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
apt-get install -y nodejs
'@
        $r = Invoke-WslScript $distro 'root' $node
        if ($r.Code -ne 0) { Log 'Node.js ließ sich nicht installieren.'; return }
    }
    foreach ($k in $toolKeys) {
        $t = $script:Tools[$k]
        Log "Installiere $($t.Label)..."
        $pre = @'
mkdir -p "$HOME/.local/bin" "$HOME/.npm-global/bin"
for f in "$HOME/.profile" "$HOME/.bashrc"; do
  grep -q 'claude-sandbox-path' "$f" 2>/dev/null || printf '%s\n' 'export PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$PATH" # claude-sandbox-path' >> "$f"
done
export PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"
command -v npm >/dev/null 2>&1 && npm config set prefix "$HOME/.npm-global"
'@
        $r = Invoke-WslScript $distro $user ($pre + "`n" + $t.User)
        if ($r.Code -ne 0) { Log "$($t.Label): Installation fehlgeschlagen (Code $($r.Code))." } else { Log "$($t.Label) ist installiert." }
    }
}

function New-Sandbox([string]$name, [string]$user, [string[]]$toolKeys) {
    if (-not (Test-WslInstalled)) { Log 'WSL ist nicht installiert.'; return }
    if ((Get-DistroNames) -contains $name) { Log "Eine WSL-Distribution namens '$name' gibt es schon. Nutze 'Vorhandene hinzufügen'."; return }
    Ensure-WslVersion
    Log "Lade $($script:Base) und lege '$name' an (das kann einige Minuten dauern)..."
    $r = Invoke-Wsl @('--install', '-d', $script:Base, '--name', $name, '--no-launch') -Utf16
    if ($r.Code -ne 0 -or -not ((Get-DistroNames) -contains $name)) { Log 'Anlegen fehlgeschlagen. Prüfe die Meldungen oben (Internet, WSL-Version).'; return }
    Log 'Richte Benutzer und Isolation ein...'
    $setup = @"
set -e
sed -i '/^command/d' /etc/wsl-distribution.conf 2>/dev/null || true
id -u $user >/dev/null 2>&1 || useradd -m -s /bin/bash $user
passwd -l $user >/dev/null 2>&1 || true
cat > /etc/wsl.conf <<'EOF'
[boot]
systemd=true

[automount]
enabled=false
mountFsTab=true

[interop]
enabled=false
appendWindowsPath=false

[user]
default=$user
EOF
mkdir -p /etc/claude-sandbox
touch /etc/claude-sandbox/persistent.list
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl git ca-certificates
"@
    $r = Invoke-WslScript $name 'root' $setup
    if ($r.Code -ne 0) { Log 'Grundeinrichtung fehlgeschlagen.'; return }
    [void](Invoke-Wsl @('--terminate', $name) -Utf16 -Quiet)
    Install-Tools $name $user $toolKeys
    $cmd = 'bash'
    foreach ($k in @('claude', 'codex', 'gemini')) { if ($toolKeys -contains $k) { $cmd = $script:Tools[$k].Command; break } }
    $script:Sandboxes = @($script:Sandboxes) + [pscustomobject]@{ name = $name; user = $user; command = $cmd; mounts = @(); imported = $true }
    Save-Data
    Log "Sandbox '$name' ist fertig."
}

function Add-Existing([string]$name) {
    $r = Invoke-WslScript $name '' 'id -un' -Quiet
    $user = ($r.Out.Trim() -split "`n")[0].Trim()
    if (-not $user) { $user = 'root' }
    $script:Sandboxes = @($script:Sandboxes) + [pscustomobject]@{ name = $name; user = $user; command = 'claude'; mounts = @(); imported = $true }
    Save-Data
    Log "'$name' wird jetzt verwaltet (Benutzer: $user)."
    $n = Import-Mounts $script:Sandboxes[-1]
    Log "$n vorhandene Ordner eingelesen."
}

# ---------------------------------------------------------------- Vorhandene Mounts einlesen
function Unescape-Mount([string]$s) {
    return [regex]::Replace($s, '\\([0-7]{3})', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) [string][char][Convert]::ToInt32($m.Groups[1].Value, 8) })
}
# Liest eingehängte Windows-Ordner (/proc/mounts) und drvfs-Zeilen aus /etc/fstab und trägt sie in die Liste ein.
# Es wird nichts in der Sandbox verändert. Dauerhaft wird ein Ordner erst mit "Übernehmen".
function Import-Mounts($sb) {
    $r = Invoke-WslScript $sb.name $sb.user 'printf "H\t%s\n" "$HOME"' -Quiet
    $homeDir = $null
    foreach ($l in ($r.Out -split "`n")) { if ($l.StartsWith("H`t")) { $homeDir = $l.Substring(2).Trim() } }
    if (-not $homeDir -or -not $homeDir.StartsWith('/')) { Log "Konnte das Home der Sandbox nicht ermitteln: $($r.Out)"; return 0 }
    $dump = @'
awk '$3=="9p"||$3=="drvfs"{print "M\t" ($4 ~ /(^|,)ro(,|$)/ ? "ro" : "rw") "\t" $1 "\t" $2}' /proc/mounts
awk '$1 !~ /^#/ && $3=="drvfs"{print "F\t" ($4 ~ /(^|,)ro(,|$)/ ? "ro" : "rw") "\t" $1 "\t" $2}' /etc/fstab 2>/dev/null
'@
    $r = Invoke-WslScript $sb.name $sb.user $dump -Quiet
    $added = 0
    foreach ($line in ($r.Out -split "`n")) {
        $f = $line.TrimEnd("`r").Split("`t")
        if ($f.Count -lt 4 -or ($f[0] -ne 'M' -and $f[0] -ne 'F')) { continue }
        $src = Unescape-Mount $f[2]
        $tgt = Unescape-Mount $f[3]
        if ($src -notmatch '^[A-Za-z]:\\') { continue }
        $n = Normalize-Path $src
        if ($n -match '^C:/?$') { continue }
        if ((Get-Target $homeDir $n) -ne $tgt) { Log "Übersprungen (Zielordner passt nicht zur Standard-Zuordnung): $src -> $tgt"; continue }
        $dup = @($sb.mounts | Where-Object { (Normalize-Path $_.path) -ieq $n })
        if ($dup.Count -gt 0) { continue }
        $sb.mounts = @($sb.mounts) + [pscustomobject]@{ path = $n; readOnly = ($f[1] -eq 'ro'); enabled = $true }
        $added++
        Log "Eingelesen: $n -> $(Get-Display $n)"
    }
    if ($added -gt 0) { Save-Data }
    return $added
}

# ---------------------------------------------------------------- Dauerhafte Ordner
function Apply-Mounts($sb) {
    $name = $sb.name
    $r = Invoke-WslScript $name $sb.user 'printf "%s\n%s\n%s\n" "$HOME" "$(id -u)" "$(id -g)"' -Quiet
    $lines = @($r.Out -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($lines.Count -lt 3 -or -not $lines[0].StartsWith('/')) { Log "Konnte das Home der Sandbox nicht ermitteln: $($r.Out)"; return }
    $homeDir = $lines[0]; $uid = $lines[1]; $gid = $lines[2]

    $active = @($sb.mounts | Where-Object { $_.enabled })
    foreach ($m in $active) {
        $n = Normalize-Path $m.path
        if ($n -match '^C:/?$') { Log "Die Wurzel von C: lässt sich nicht einhängen: $($m.path)"; return }
    }
    if ($active.Count -gt 0) {
        $mk = ($active | ForEach-Object { Quote-Sh (Get-Target $homeDir $_.path) }) -join ' '
        [void](Invoke-WslScript $name $sb.user "mkdir -p $mk" -Quiet)
    }
    $targets = New-Object System.Collections.Generic.List[string]
    $fstab = New-Object System.Collections.Generic.List[string]
    $mounts = New-Object System.Collections.Generic.List[string]
    foreach ($m in ($active | Sort-Object { (Get-Relative $_.path).Split('/').Count })) {
        $src = (Normalize-Path $m.path).Replace('/', '\')
        $tgt = Get-Target $homeDir $m.path
        $mode = 'rw'; if ($m.readOnly) { $mode = 'ro' }
        $opts = "$mode,uid=$uid,gid=$gid,umask=022"
        $targets.Add($tgt)
        $fstab.Add(($src -replace ' ', '\040') + ' ' + ($tgt -replace ' ', '\040') + " drvfs $opts,nofail 0 0 # claude-sandbox")
        $mounts.Add("if mountpoint -q $(Quote-Sh $tgt); then mount -o remount,$mode $(Quote-Sh $tgt); else mount -t drvfs $(Quote-Sh $src) $(Quote-Sh $tgt) -o $opts; fi || echo $(Quote-Sh ('Fehler beim Einhängen: ' + $src))")
    }
    $script = @"
mkdir -p /etc/claude-sandbox
touch /etc/claude-sandbox/persistent.list /etc/fstab
cp /etc/claude-sandbox/persistent.list /tmp/cs-old.list
cat > /tmp/cs-new.list <<'CS_EOF'
$($targets -join "`n")
CS_EOF
grep -v '# claude-sandbox$' /etc/fstab > /tmp/cs-fstab || true
cat >> /tmp/cs-fstab <<'CS_EOF'
$($fstab -join "`n")
CS_EOF
cat /tmp/cs-fstab > /etc/fstab
while IFS= read -r t; do
  [ -n "`$t" ] || continue
  grep -qxF -- "`$t" /tmp/cs-new.list || { mountpoint -q -- "`$t" && { umount -- "`$t" || echo "Lässt sich nicht trennen (in Benutzung?): `$t"; }; }
done < /tmp/cs-old.list
grep -v '^`$' /tmp/cs-new.list > /etc/claude-sandbox/persistent.list || true
$($mounts -join "`n")
rm -f /tmp/cs-old.list /tmp/cs-new.list /tmp/cs-fstab
"@
    $r = Invoke-WslScript $name 'root' $script
    if ($r.Code -eq 0) { Log 'Ordner übernommen. Sie werden bei jedem Start der Sandbox automatisch eingehängt.' } else { Log "Übernehmen fehlgeschlagen (Code $($r.Code))." }
}

# ---------------------------------------------------------------- Update des Managers
function Check-Update {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $remote = (Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/$($script:Repo)/main/claude-sandbox/VERSION").Content.Trim()
    } catch { Log "Update-Prüfung fehlgeschlagen: $($_.Exception.Message)"; return }
    if ([version]$remote -le [version]$script:Version) { Log "Du hast die aktuelle Version ($($script:Version))."; return }
    $a = [System.Windows.Forms.MessageBox]::Show("Version $remote ist verfügbar (installiert: $($script:Version)). Jetzt aktualisieren?", 'Update', 'YesNo', 'Question')
    if ($a -ne 'Yes') { return }
    $inst = Join-Path $PSScriptRoot 'install.ps1'
    if (-not (Test-Path $inst)) { Log 'install.ps1 fehlt neben dem Manager.'; return }
    Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$inst`"" | Out-Null
    $script:Form.Close()
}

# ---------------------------------------------------------------- Dialoge
function Show-ToolsDialog([string]$title, [bool]$withName) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title; $f.StartPosition = 'CenterParent'; $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ClientSize = New-Object System.Drawing.Size(380, 270)
    $y = 12
    $tbName = $null; $tbUser = $null
    if ($withName) {
        $l = New-Object System.Windows.Forms.Label; $l.Text = 'Name der Sandbox (Buchstaben, Ziffern, - _ .)'; $l.Location = '12,12'; $l.AutoSize = $true; $f.Controls.Add($l)
        $tbName = New-Object System.Windows.Forms.TextBox; $tbName.Location = '12,32'; $tbName.Width = 356; $tbName.Text = 'ClaudeSandbox'; $f.Controls.Add($tbName)
        $l2 = New-Object System.Windows.Forms.Label; $l2.Text = 'Benutzer in der Sandbox'; $l2.Location = '12,64'; $l2.AutoSize = $true; $f.Controls.Add($l2)
        $tbUser = New-Object System.Windows.Forms.TextBox; $tbUser.Location = '12,84'; $tbUser.Width = 356
        $u = ($env:USERNAME.ToLower() -replace '[^a-z0-9_-]', ''); if (-not $u -or $u -notmatch '^[a-z_]') { $u = 'dev' }
        $tbUser.Text = $u; $f.Controls.Add($tbUser)
        $y = 120
    }
    $l3 = New-Object System.Windows.Forms.Label; $l3.Text = 'Zu installierende KI-Werkzeuge:'; $l3.Location = "12,$y"; $l3.AutoSize = $true; $f.Controls.Add($l3)
    $checks = @{}
    $y += 22
    foreach ($k in $script:Tools.Keys) {
        $c = New-Object System.Windows.Forms.CheckBox; $c.Text = $script:Tools[$k].Label; $c.Location = "24,$y"; $c.AutoSize = $true
        if ($k -eq 'claude') { $c.Checked = $true }
        $f.Controls.Add($c); $checks[$k] = $c; $y += 26
    }
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'OK'; $ok.Location = '210,230'; $ok.DialogResult = 'OK'; $f.Controls.Add($ok); $f.AcceptButton = $ok
    $ca = New-Object System.Windows.Forms.Button; $ca.Text = 'Abbrechen'; $ca.Location = '293,230'; $ca.DialogResult = 'Cancel'; $f.Controls.Add($ca); $f.CancelButton = $ca
    while ($true) {
        if ($f.ShowDialog($script:Form) -ne 'OK') { return $null }
        $res = @{ Tools = @($script:Tools.Keys | Where-Object { $checks[$_].Checked }) }
        if ($withName) {
            $res.Name = $tbName.Text.Trim(); $res.User = $tbUser.Text.Trim()
            if ($res.Name -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,40}$') { [System.Windows.Forms.MessageBox]::Show('Ungültiger Name.', 'Sandbox') | Out-Null; continue }
            if ($res.User -notmatch '^[a-z_][a-z0-9_-]{0,30}$') { [System.Windows.Forms.MessageBox]::Show('Ungültiger Benutzername (klein, ohne Leerzeichen).', 'Sandbox') | Out-Null; continue }
            if (@($script:Sandboxes | Where-Object { $_.name -eq $res.Name }).Count -gt 0) { [System.Windows.Forms.MessageBox]::Show('Diese Sandbox gibt es schon.', 'Sandbox') | Out-Null; continue }
        }
        return $res
    }
}
function Show-PickDialog([string]$title, [string[]]$items) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title; $f.StartPosition = 'CenterParent'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.ClientSize = New-Object System.Drawing.Size(320, 230)
    $lb = New-Object System.Windows.Forms.ListBox; $lb.Location = '12,12'; $lb.Size = '296,170'; $items | ForEach-Object { [void]$lb.Items.Add($_) }; $f.Controls.Add($lb)
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'OK'; $ok.Location = '150,192'; $ok.DialogResult = 'OK'; $f.Controls.Add($ok); $f.AcceptButton = $ok
    $ca = New-Object System.Windows.Forms.Button; $ca.Text = 'Abbrechen'; $ca.Location = '233,192'; $ca.DialogResult = 'Cancel'; $f.Controls.Add($ca)
    if ($f.ShowDialog($script:Form) -ne 'OK' -or -not $lb.SelectedItem) { return $null }
    return [string]$lb.SelectedItem
}

# ---------------------------------------------------------------- Oberfläche
$script:Form = New-Object System.Windows.Forms.Form
$f = $script:Form
$f.Text = "Sandbox-Manager $($script:Version)"
$f.Size = New-Object System.Drawing.Size(900, 680)
$f.MinimumSize = New-Object System.Drawing.Size(760, 560)
$f.StartPosition = 'CenterScreen'
$f.Font = New-Object System.Drawing.Font('Segoe UI', 9)

function New-Btn([string]$text, [int]$x, [int]$y, [int]$w) {
    $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y); $b.Size = New-Object System.Drawing.Size($w, 28); return $b
}

# Kopfzeile
$lblWsl = New-Object System.Windows.Forms.Label; $lblWsl.Location = '12,12'; $lblWsl.AutoSize = $true; $f.Controls.Add($lblWsl)
$btnWsl = New-Btn 'WSL installieren' 560 6 130; $btnWsl.Anchor = 'Top,Right'; $f.Controls.Add($btnWsl)
$btnUpd = New-Btn 'Nach Updates suchen' 696 6 170; $btnUpd.Anchor = 'Top,Right'; $f.Controls.Add($btnUpd)

# Liste der Sandboxen
$gbList = New-Object System.Windows.Forms.GroupBox; $gbList.Text = 'Sandboxen'; $gbList.Location = '12,40'; $gbList.Size = '230,400'; $gbList.Anchor = 'Top,Bottom,Left'; $f.Controls.Add($gbList)
$lbBox = New-Object System.Windows.Forms.ListBox; $lbBox.Location = '10,20'; $lbBox.Size = '210,300'; $lbBox.Anchor = 'Top,Bottom,Left,Right'; $gbList.Controls.Add($lbBox)
$btnNew = New-Btn 'Neue Sandbox...' 10 326 210; $btnNew.Anchor = 'Bottom,Left'; $gbList.Controls.Add($btnNew)
$btnAdd = New-Btn 'Vorhandene hinzufügen...' 10 360 210; $btnAdd.Anchor = 'Bottom,Left'; $gbList.Controls.Add($btnAdd)

# Details
$gbDet = New-Object System.Windows.Forms.GroupBox; $gbDet.Text = 'Ausgewählte Sandbox'; $gbDet.Location = '252,40'; $gbDet.Size = '620,400'; $gbDet.Anchor = 'Top,Bottom,Left,Right'; $f.Controls.Add($gbDet)
$lblInfo = New-Object System.Windows.Forms.Label; $lblInfo.Location = '10,20'; $lblInfo.Size = '600,18'; $lblInfo.Anchor = 'Top,Left,Right'; $gbDet.Controls.Add($lblInfo)
$lblCmd = New-Object System.Windows.Forms.Label; $lblCmd.Text = 'Start-Befehl:'; $lblCmd.Location = '10,46'; $lblCmd.AutoSize = $true; $gbDet.Controls.Add($lblCmd)
$cbCmd = New-Object System.Windows.Forms.ComboBox; $cbCmd.Location = '95,42'; $cbCmd.Width = 150; [void]$cbCmd.Items.AddRange(@('claude', 'codex', 'gemini', 'bash')); $gbDet.Controls.Add($cbCmd)
$btnStart = New-Btn 'Starten' 255 40 80; $gbDet.Controls.Add($btnStart)
$btnStop = New-Btn 'Beenden' 340 40 80; $gbDet.Controls.Add($btnStop)
$btnTools = New-Btn 'Werkzeuge installieren...' 425 40 190; $btnTools.Anchor = 'Top,Right'; $gbDet.Controls.Add($btnTools)

$lblMounts = New-Object System.Windows.Forms.Label; $lblMounts.Text = 'Dauerhaft eingehängte Windows-Ordner (Haken = eingehängt bei jedem Start)'; $lblMounts.Location = '10,82'; $lblMounts.AutoSize = $true; $gbDet.Controls.Add($lblMounts)
$tree = New-Object System.Windows.Forms.TreeView; $tree.Location = '10,104'; $tree.Size = '600,248'; $tree.CheckBoxes = $true; $tree.Anchor = 'Top,Bottom,Left,Right'; $tree.HideSelection = $false; $gbDet.Controls.Add($tree)
$btnPlus = New-Btn '+ Ordner' 10 360 90; $btnPlus.Anchor = 'Bottom,Left'; $gbDet.Controls.Add($btnPlus)
$btnMinus = New-Btn '- Entfernen' 106 360 90; $btnMinus.Anchor = 'Bottom,Left'; $gbDet.Controls.Add($btnMinus)
$btnRo = New-Btn 'Schreibschutz' 202 360 100; $btnRo.Anchor = 'Bottom,Left'; $gbDet.Controls.Add($btnRo)
$btnImp = New-Btn 'Mounts einlesen' 308 360 110; $btnImp.Anchor = 'Bottom,Left'; $gbDet.Controls.Add($btnImp)
$btnApply = New-Btn 'Übernehmen' 514 360 96; $btnApply.Anchor = 'Bottom,Right'; $gbDet.Controls.Add($btnApply)
$btnDel = New-Btn 'Löschen...' 424 360 80; $btnDel.Anchor = 'Bottom,Right'; $gbDet.Controls.Add($btnDel)

# Protokoll
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Multiline = $true; $script:LogBox.ReadOnly = $true; $script:LogBox.ScrollBars = 'Vertical'
$script:LogBox.Location = '12,448'; $script:LogBox.Size = '860,185'; $script:LogBox.Anchor = 'Bottom,Left,Right'
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas', 9)
$f.Controls.Add($script:LogBox)

$script:BusyControls = @($btnWsl, $btnUpd, $lbBox, $btnNew, $btnAdd, $btnStart, $btnStop, $btnTools, $btnPlus, $btnMinus, $btnRo, $btnImp, $btnApply, $btnDel, $tree, $cbCmd)

function Get-Selected {
    if ($lbBox.SelectedIndex -lt 0) { return $null }
    return @($script:Sandboxes | Where-Object { $_.name -eq [string]$lbBox.SelectedItem })[0]
}

$script:InTree = $false
function Refresh-Tree {
    $script:InTree = $true
    $tree.Nodes.Clear()
    $sb = Get-Selected
    if ($sb) {
        foreach ($m in ($sb.mounts | Sort-Object path)) {
            $n = Normalize-Path $m.path
            $drive = $n.Substring(0, 2)
            $dn = $null
            foreach ($x in $tree.Nodes) { if ($x.Name -eq $drive) { $dn = $x } }
            if (-not $dn) { $dn = $tree.Nodes.Add($drive); $dn.Name = $drive; $dn.ForeColor = [System.Drawing.Color]::Gray }
            $cur = $dn
            $segs = @(); if ($n.Length -gt 3) { $segs = $n.Substring(3).Split('/') }
            for ($i = 0; $i -lt $segs.Count; $i++) {
                $next = $null
                foreach ($x in $cur.Nodes) { if ($x.Name -eq $segs[$i]) { $next = $x } }
                if (-not $next) {
                    $next = $cur.Nodes.Add($segs[$i]); $next.Name = $segs[$i]
                    if ($i -lt $segs.Count - 1) { $next.ForeColor = [System.Drawing.Color]::Gray }
                }
                $cur = $next
            }
            $leaf = $cur
            $ro = ''; if ($m.readOnly) { $ro = '  [schreibgeschützt]' }
            $leaf.Text = $leaf.Name + '   ->  ' + (Get-Display $m.path) + $ro
            $leaf.Tag = $m
            $leaf.Checked = [bool]$m.enabled
            $leaf.ForeColor = [System.Drawing.Color]::Black
        }
        $tree.ExpandAll()
    }
    $script:InTree = $false
}
function Refresh-List([string]$select) {
    $lbBox.Items.Clear()
    foreach ($s in $script:Sandboxes) { [void]$lbBox.Items.Add($s.name) }
    if ($select -and $lbBox.Items.Contains($select)) { $lbBox.SelectedItem = $select }
    elseif ($lbBox.Items.Count -gt 0) { $lbBox.SelectedIndex = 0 }
    Refresh-Details
}
function Refresh-Details {
    $sb = Get-Selected
    if ($sb) {
        $lblInfo.Text = "Distribution: $($sb.name)    Benutzer: $($sb.user)"
        $cbCmd.Text = $sb.command
    } else {
        $lblInfo.Text = 'Keine Sandbox ausgewählt.'
        $cbCmd.Text = ''
    }
    Refresh-Tree
    Update-Buttons
}
function Update-Buttons {
    if ($script:Busy) { return }
    $has = ($null -ne (Get-Selected))
    foreach ($c in @($btnStart, $btnStop, $btnTools, $btnPlus, $btnMinus, $btnRo, $btnImp, $btnApply, $btnDel, $tree, $cbCmd)) { $c.Enabled = $has }
}
function Update-WslStatus {
    $ok = Test-WslInstalled
    if ($ok) { $lblWsl.Text = 'WSL: bereit'; $lblWsl.ForeColor = [System.Drawing.Color]::DarkGreen } else { $lblWsl.Text = 'WSL: nicht installiert oder nicht einsatzbereit'; $lblWsl.ForeColor = [System.Drawing.Color]::Firebrick }
    $btnWsl.Visible = -not $ok
    return $ok
}
function Run-Busy([scriptblock]$work) {
    if ($script:Busy) { return }
    Set-Busy $true
    try { & $work } catch { Log "Fehler: $($_.Exception.Message)" } finally { Set-Busy $false }
}

$lbBox.Add_SelectedIndexChanged({ if (-not $script:Busy) { Refresh-Details } })
$cbCmd.Add_Leave({ $sb = Get-Selected; if ($sb -and $cbCmd.Text.Trim()) { $sb.command = $cbCmd.Text.Trim(); Save-Data } })

$tree.Add_AfterCheck({
    param($s, $e)
    if ($script:InTree) { return }
    $m = $e.Node.Tag
    if ($m) { $m.enabled = $e.Node.Checked; Save-Data } else { $script:InTree = $true; $e.Node.Checked = $false; $script:InTree = $false }
})

$btnWsl.Add_Click({ Run-Busy { Install-Wsl; [void](Update-WslStatus) } })
$btnUpd.Add_Click({ Run-Busy { Check-Update } })

$btnNew.Add_Click({
    if (-not (Update-WslStatus)) { Log 'Zuerst WSL installieren.'; return }
    $r = Show-ToolsDialog 'Neue Sandbox' $true
    if (-not $r) { return }
    Run-Busy { New-Sandbox $r.Name $r.User $r.Tools; Refresh-List $r.Name }
})
$btnAdd.Add_Click({
    if (-not (Update-WslStatus)) { return }
    $known = @($script:Sandboxes | ForEach-Object { $_.name })
    $cands = @(Get-DistroNames | Where-Object { $known -notcontains $_ })
    if ($cands.Count -eq 0) { Log 'Keine weiteren WSL-Distributionen gefunden.'; return }
    $pick = Show-PickDialog 'Vorhandene Distribution' $cands
    if ($pick) { Run-Busy { Add-Existing $pick; Refresh-List $pick } }
})
$btnTools.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    $r = Show-ToolsDialog "Werkzeuge in $($sb.name)" $false
    if ($r -and $r.Tools.Count -gt 0) { Run-Busy { Install-Tools $sb.name $sb.user $r.Tools } }
})
$btnStart.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    $cmd = $cbCmd.Text.Trim(); if (-not $cmd) { $cmd = 'bash' }
    $sb.command = $cmd; Save-Data
    $dir = '~'
    $n = $tree.SelectedNode
    if ($n -and $n.Tag) { $dir = Get-Display $n.Tag.path }
    $a = @('-d', $sb.name, '-u', $sb.user, '--cd', $dir, '--', 'bash', '-lic', $cmd)
    Start-Process -FilePath 'wsl.exe' -ArgumentList (($a | ForEach-Object { Quote-Arg $_ }) -join ' ') | Out-Null
    Log "Gestartet: $cmd in $dir ($($sb.name))"
})
$btnStop.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    Run-Busy { [void](Invoke-Wsl @('--terminate', $sb.name) -Utf16); Log "'$($sb.name)' beendet. Dauerhafte Ordner werden beim nächsten Start wieder eingehängt." }
})
$btnPlus.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Windows-Ordner, der in der Sandbox sichtbar sein soll'
    if ($d.ShowDialog($f) -ne 'OK') { return }
    $n = Normalize-Path $d.SelectedPath
    if ($n -match '^C:/?$') { [System.Windows.Forms.MessageBox]::Show('Die Wurzel von C: lässt sich nicht einhängen. Wähle einen Unterordner.', 'Ordner') | Out-Null; return }
    $dup = @($sb.mounts | Where-Object { (Normalize-Path $_.path) -ieq $n })
    if ($dup.Count -gt 0) { $dup[0].enabled = $true } else { $sb.mounts = @($sb.mounts) + [pscustomobject]@{ path = $n; readOnly = $false; enabled = $true } }
    Save-Data; Refresh-Tree
    Log "Hinzugefügt: $n -> $(Get-Display $n). Mit 'Übernehmen' wird er eingehängt."
    Log 'Hinweis: Die Claude App kann eingehängte Ordner beim Anlegen eines neuen Chats ablehnen. Siehe README.'
})
$btnMinus.Add_Click({
    $sb = Get-Selected; $n = $tree.SelectedNode
    if (-not $sb -or -not $n -or -not $n.Tag) { return }
    $p = $n.Tag.path
    $sb.mounts = @($sb.mounts | Where-Object { $_.path -ne $p })
    Save-Data; Refresh-Tree
    Log "Entfernt: $p. Mit 'Übernehmen' wird er getrennt."
})
$btnRo.Add_Click({
    $n = $tree.SelectedNode
    if (-not $n -or -not $n.Tag) { return }
    $n.Tag.readOnly = -not $n.Tag.readOnly
    Save-Data; Refresh-Tree
})
$btnImp.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    Run-Busy { $n = Import-Mounts $sb; Log "$n Ordner eingelesen (bereits bekannte wurden übersprungen)."; Refresh-Tree }
})
$btnApply.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    Run-Busy { Apply-Mounts $sb }
})
$btnDel.Add_Click({
    $sb = Get-Selected; if (-not $sb) { return }
    $a = [System.Windows.Forms.MessageBox]::Show("Die Sandbox '$($sb.name)' wird mit ALLEN Dateien darin unwiderruflich gelöscht. Eingehängte Windows-Ordner bleiben unberührt. Fortfahren?", 'Sandbox löschen', 'YesNo', 'Warning')
    if ($a -ne 'Yes') { return }
    Run-Busy {
        $r = Invoke-Wsl @('--unregister', $sb.name) -Utf16
        if ($r.Code -eq 0 -or -not ((Get-DistroNames) -contains $sb.name)) {
            $script:Sandboxes = @($script:Sandboxes | Where-Object { $_.name -ne $sb.name }); Save-Data
            Log "'$($sb.name)' gelöscht."; Refresh-List ''
        } else { Log 'Löschen fehlgeschlagen.' }
    }
})

$f.Add_Shown({
    Load-Data
    $ok = Update-WslStatus
    if ($ok) {
        $names = Get-DistroNames
        $gone = @($script:Sandboxes | Where-Object { $names -notcontains $_.name })
        if ($gone.Count -gt 0) { Log ('Nicht mehr vorhanden, aus der Liste entfernt: ' + (($gone | ForEach-Object { $_.name }) -join ', ')); $script:Sandboxes = @($script:Sandboxes | Where-Object { $names -contains $_.name }); Save-Data }
    }
    if ($ok) {
        # Einmalig pro Sandbox: bereits eingehängte Ordner automatisch übernehmen.
        $todo = @($script:Sandboxes | Where-Object { -not $_.imported })
        if ($todo.Count -gt 0) {
            Run-Busy {
                foreach ($t in $todo) {
                    Log "Lese vorhandene Ordner von '$($t.name)' ein..."
                    [void](Import-Mounts $t)
                    $t.imported = $true
                }
                Save-Data
            }
        }
    }
    Refresh-List ''
    Log "Sandbox-Manager $($script:Version) bereit."
})

[void]$f.ShowDialog()
