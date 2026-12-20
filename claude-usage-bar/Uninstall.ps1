# Claude Usage Bar - Deinstallation: beendet die Leiste, entfernt Autostart und alle Dateien.
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match 'UsageBar\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'ClaudeUsageBar.lnk') -ErrorAction SilentlyContinue
$data = Join-Path $env:LOCALAPPDATA 'ClaudeUsageBar'
# Das laufende Skript selbst liegt evtl. dort: Loeschen per verzoegertem Aufruf
Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', "Start-Sleep 2; Remove-Item '$data' -Recurse -Force -ErrorAction SilentlyContinue"
Write-Output 'Claude Usage Bar wurde entfernt.'
