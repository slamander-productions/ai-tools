# Baut das Plugin. Nutzt das Java, das in CLion oder Rider mitgeliefert wird; eine eigene Java-Installation ist nicht nötig.
$ErrorActionPreference = "Stop"
$candidates = @(
    "C:\Program Files\JetBrains\CLion 2026.1\jbr",
    "C:\Program Files\JetBrains\JetBrains Rider 2026.1.0.1\jbr",
    "C:\Program Files\JetBrains\IntelliJ IDEA 2026.1\jbr"
)
$jbr = $candidates | Where-Object { Test-Path "$_\bin\java.exe" } | Select-Object -First 1
if (-not $jbr) { throw "Kein JBR gefunden. Setze JAVA_HOME auf ein JDK (21 oder neuer)." }
$env:JAVA_HOME = $jbr
Set-Location $PSScriptRoot
$ErrorActionPreference = "Continue"   # Java-Hinweise auf stderr sind keine Fehler
& .\gradlew.bat buildPlugin --console=plain
if ($LASTEXITCODE -eq 0) { Write-Host "`nFertig: $PSScriptRoot\build\distributions" -ForegroundColor Green }