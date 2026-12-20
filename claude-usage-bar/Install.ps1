# Claude Usage Bar - Installation: kopiert nach %LOCALAPPDATA%\ClaudeUsageBar\app,
# richtet den Autostart ein und startet die Leiste.
$ErrorActionPreference = 'Stop'
$src  = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest = Join-Path $env:LOCALAPPDATA 'ClaudeUsageBar\app'
# Mehrfach ausfuehrbar: laufende Instanz zuerst beenden
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match 'UsageBar\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$null = New-Item -ItemType Directory -Path $dest -Force
foreach ($f in 'UsageBar.ps1', 'Start.vbs', 'Update.ps1', 'Uninstall.ps1', 'README.md', 'CHANGELOG.md', 'VERSION') {
    Copy-Item (Join-Path $src $f) (Join-Path $dest $f) -Force
}
$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'ClaudeUsageBar.lnk'
$sh = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
$sh.TargetPath = 'wscript.exe'; $sh.Arguments = '"' + (Join-Path $dest 'Start.vbs') + '"'
$sh.WorkingDirectory = $dest; $sh.Save()
Start-Process wscript.exe ('"' + (Join-Path $dest 'Start.vbs') + '"')
Write-Output "Installiert nach $dest (Autostart aktiv). Die Leiste ist gestartet."
