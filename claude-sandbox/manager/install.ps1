# Installiert oder aktualisiert den Sandbox-Manager direkt von GitHub (Branch main).
# Aufruf:  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/slamander-productions/ai-tools/main/claude-sandbox/manager/install.ps1)))
param([switch]$NoLaunch)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$repo = 'slamander-productions/ai-tools'
$target = Join-Path $env:LOCALAPPDATA 'ClaudeSandbox\manager'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('cs-install-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
try {
    Write-Host 'Lade den aktuellen Stand von GitHub...'
    $zip = Join-Path $tmp 'repo.zip'
    Invoke-WebRequest -UseBasicParsing "https://github.com/$repo/archive/refs/heads/main.zip" -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $src = Get-ChildItem -Path $tmp -Directory | Select-Object -First 1
    $tool = Join-Path $src.FullName 'claude-sandbox'
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    Copy-Item -Path (Join-Path $tool 'manager\*') -Destination $target -Recurse -Force
    Copy-Item -Path (Join-Path $tool 'VERSION') -Destination (Join-Path $target 'VERSION') -Force
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
# Startmenü-Eintrag
$lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Sandbox-Manager.lnk'
$sh = New-Object -ComObject WScript.Shell
$l = $sh.CreateShortcut($lnk)
$l.TargetPath = Join-Path $target 'Sandbox-Manager.cmd'
$l.WorkingDirectory = $target
$l.Description = 'Sandboxen für KI-Werkzeuge verwalten'
$l.Save()
Write-Host "Version $((Get-Content (Join-Path $target 'VERSION') -Raw).Trim()) installiert in $target"
Write-Host 'Startmenü: "Sandbox-Manager"'
if (-not $NoLaunch) { Start-Process -FilePath (Join-Path $target 'Sandbox-Manager.cmd') }
