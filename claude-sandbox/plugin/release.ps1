# Baut das Plugin, erzeugt updatePlugins.xml und legt (mit der GitHub CLI "gh") ein Release mit der ZIP an.
# Aufruf aus dem Ordner plugin:  .\release.ps1          (mit Release)
#                                .\release.ps1 -NoRelease  (nur bauen und updatePlugins.xml schreiben)
# Vorher: VERSION erhöhen und committen, main auf GitHub pushen (das Release bezieht sich auf main).
param([switch]$NoRelease)
$ErrorActionPreference = 'Stop'
$repo = 'slamander-productions/ai-tools'
$version = (Get-Content (Join-Path $PSScriptRoot '..\VERSION') -Raw).Trim()
$tag = "claude-sandbox-v$version"
$zipName = "claude-sandbox-plugin-$version.zip"

& (Join-Path $PSScriptRoot 'build.ps1')
$zip = Join-Path $PSScriptRoot "build\distributions\$zipName"
if (-not (Test-Path $zip)) { throw "ZIP nicht gefunden: $zip" }

$xml = @"
<?xml version="1.0" encoding="UTF-8"?>
<!-- Plugin-Repository für Rider/CLion. Wird von plugin/release.ps1 erzeugt, nicht von Hand ändern. -->
<plugins>
  <plugin id="com.claudesandbox.ide" url="https://github.com/$repo/releases/download/$tag/$zipName" version="$version">
    <name>Claude Sandbox (WSL)</name>
    <idea-version since-build="261"/>
    <description>Startet Claude Code (oder ein anderes KI-Werkzeug) in einer isolierten WSL2-Sandbox und verwaltet die sichtbaren Windows-Ordner.</description>
  </plugin>
</plugins>
"@
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'updatePlugins.xml'), $xml, (New-Object Text.UTF8Encoding($false)))
Write-Host "updatePlugins.xml für Version $version geschrieben."

if (-not $NoRelease) {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        Write-Host "GitHub CLI (gh) nicht gefunden. Lege das Release von Hand an: Tag $tag, Datei $zip"
    } else {
        & gh release create $tag $zip --repo $repo --title "Claude Sandbox $version" --notes "Plugin für CLion und Rider, siehe claude-sandbox/CHANGELOG.md"
    }
}
Write-Host ''
Write-Host 'Noch zu tun: plugin/updatePlugins.xml committen und nach main pushen. Danach melden Rider/CLion das Update.'
