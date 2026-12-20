# Veröffentlicht das Plugin unter Windows (mit installierter IDE und der GitHub CLI "gh"). Unter Linux/macOS/WSL: release.sh.
# Baut das Plugin, erzeugt updatePlugins.xml und lädt beides (mit der GitHub CLI "gh") in das Release "claude-sandbox-plugin".
# Aufruf aus dem Ordner plugin:  .\release.ps1          (mit Release)
#                                .\release.ps1 -NoRelease  (nur bauen und updatePlugins.xml schreiben)
param([switch]$NoRelease)
$ErrorActionPreference = 'Stop'
$repo = 'slamander-productions/ai-tools'
$version = (Get-Content (Join-Path $PSScriptRoot '..\VERSION') -Raw).Trim()
$tag = "claude-sandbox-plugin"
$zipName = "claude-sandbox-plugin-$version.zip"

& (Join-Path $PSScriptRoot 'build.ps1')
$zip = Join-Path $PSScriptRoot "build\distributions\$zipName"
if (-not (Test-Path $zip)) { throw "ZIP nicht gefunden: $zip" }

$xml = @"
<?xml version="1.0" encoding="UTF-8"?>
<plugins>
  <plugin id="com.claudesandbox.ide" url="https://github.com/$repo/releases/download/$tag/$zipName" version="$version">
    <name>Claude Sandbox (WSL)</name>
    <idea-version since-build="261"/>
    <description>Startet Claude Code (oder ein anderes KI-Werkzeug) in einer isolierten WSL2-Sandbox und verwaltet die sichtbaren Windows-Ordner.</description>
  </plugin>
</plugins>
"@
$xmlFile = Join-Path $PSScriptRoot 'build\updatePlugins.xml'
[IO.File]::WriteAllText($xmlFile, $xml, (New-Object Text.UTF8Encoding($false)))
Write-Host "updatePlugins.xml für Version $version geschrieben."

if (-not $NoRelease) {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        Write-Host "GitHub CLI (gh) nicht gefunden. Lade $zip und $xmlFile von Hand in das Release '$tag' hoch."
    } else {
        $ErrorActionPreference = 'Continue'
        & gh release view $tag --repo $repo *> $null
        if ($LASTEXITCODE -ne 0) {
            & gh release create $tag --repo $repo --title 'Claude Sandbox Plugin' --notes 'Plugin für CLion und Rider, siehe claude-sandbox/CHANGELOG.md'
        }
        & gh release upload $tag $zip $xmlFile --repo $repo --clobber
    }
}
