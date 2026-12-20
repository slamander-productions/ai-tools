# Claude Usage Bar - Update direkt von GitHub (Branch main).
# 1) Oeffentliches Repo: VERSION und Dateien per HTTPS von GitHub.
# 2) Privates Repo (HTTPS nicht erreichbar): Fallback ueber Git im Klon unter %USERPROFILE%\.ai-tools.
# Nutzerdaten (Position, Einstellungen) liegen in %LOCALAPPDATA%\ClaudeUsageBar und bleiben unberuehrt.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$base  = 'https://raw.githubusercontent.com/slamander-productions/ai-tools/main/claude-usage-bar'
$repo  = Join-Path $env:USERPROFILE '.ai-tools'
$dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$files = 'UsageBar.ps1', 'Start.vbs', 'Update.ps1', 'Uninstall.ps1', 'README.md', 'CHANGELOG.md', 'VERSION'

$localFile = Join-Path $dir 'VERSION'
$local = if (Test-Path $localFile) { (Get-Content $localFile -Raw).Trim() } else { '0.0.0' }

function Install-Files($fetch) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('cub-' + [guid]::NewGuid())
    $null = New-Item -ItemType Directory $tmp
    try {
        foreach ($f in $files) { & $fetch $f (Join-Path $tmp $f) }
        foreach ($f in $files) { Copy-Item (Join-Path $tmp $f) (Join-Path $dir $f) -Force }
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

$remote = $null; $mode = ''
try {
    $remote = (Invoke-RestMethod "$base/VERSION" -TimeoutSec 15).ToString().Trim()
    $mode = 'http'
} catch {
    $httpErr = $_.Exception.Message
    # Fallback: Git (funktioniert auch mit privatem Repo und gespeicherter Anmeldung)
    if ((Test-Path (Join-Path $repo '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {
        $env:GIT_TERMINAL_PROMPT = '0'
        # git schreibt Fortschritt ("From ...") nach stderr: das darf unter 'Stop' kein Fehler sein
        $ErrorActionPreference = 'Continue'
        $null = & git -C $repo pull --ff-only origin main 2>&1
        $gitExit = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        if ($gitExit -eq 0 -and (Test-Path (Join-Path $repo 'claude-usage-bar\VERSION'))) {
            $remote = (Get-Content (Join-Path $repo 'claude-usage-bar\VERSION') -Raw).Trim()
            $mode = 'git'
        }
    }
}
if (-not $remote) {
    Write-Output "Update-Pruefung fehlgeschlagen: $httpErr`nBei privatem Repo wird Git und ein Klon unter $repo benoetigt."
    exit 1
}
if ([version]$remote -le [version]$local) { Write-Output "Bereits aktuell (v$local)."; exit 0 }

try {
    if ($mode -eq 'http') {
        Install-Files { param($f, $dst) Invoke-WebRequest "$base/$f" -OutFile $dst -TimeoutSec 30 }
    } else {
        Install-Files { param($f, $dst) Copy-Item (Join-Path $repo "claude-usage-bar\$f") $dst }
    }
} catch { Write-Output "Update fehlgeschlagen: $($_.Exception.Message)"; exit 1 }
Write-Output "UPDATED v$local -> v$remote"
