# Claude Usage Bar - Update direkt von GitHub (Branch main).
# Vergleicht VERSION lokal mit GitHub und laedt bei neuerer Version die Programmdateien.
# Nutzerdaten (Position, Einstellungen) liegen in %LOCALAPPDATA%\ClaudeUsageBar und bleiben unberuehrt.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$base  = 'https://raw.githubusercontent.com/slamander-productions/ai-tools/main/claude-usage-bar'
$dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$files = 'UsageBar.ps1', 'Start.vbs', 'Update.ps1', 'Uninstall.ps1', 'README.md', 'CHANGELOG.md', 'VERSION'

try {
    $remote = (Invoke-RestMethod "$base/VERSION" -TimeoutSec 15).ToString().Trim()
} catch { Write-Output "Update-Pruefung fehlgeschlagen: $($_.Exception.Message)"; exit 1 }

$localFile = Join-Path $dir 'VERSION'
$local = if (Test-Path $localFile) { (Get-Content $localFile -Raw).Trim() } else { '0.0.0' }
if ([version]$remote -le [version]$local) { Write-Output "Bereits aktuell (v$local)."; exit 0 }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('cub-' + [guid]::NewGuid())
$null = New-Item -ItemType Directory $tmp
try {
    foreach ($f in $files) { Invoke-WebRequest "$base/$f" -OutFile (Join-Path $tmp $f) -TimeoutSec 30 }
    foreach ($f in $files) { Copy-Item (Join-Path $tmp $f) (Join-Path $dir $f) -Force }
} catch { Write-Output "Update fehlgeschlagen: $($_.Exception.Message)"; exit 1 }
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
Write-Output "UPDATED v$local -> v$remote"
