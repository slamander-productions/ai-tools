#!/usr/bin/env bash
# Baut das Plugin (JDK 21+ nötig, die IDE-Plattform wird heruntergeladen) und veröffentlicht es mit der GitHub CLI
# im Release "claude-sandbox-plugin" zusammen mit updatePlugins.xml. Linux, macOS, WSL.
# Aufruf im Ordner plugin:  ./release.sh        (mit Release)
#                           ./release.sh --no-release   (nur bauen)
set -euo pipefail
cd "$(dirname "$0")"
REPO=slamander-productions/ai-tools
TAG=claude-sandbox-plugin
VERSION=$(tr -d '\r\n ' < ../VERSION)
ZIP=claude-sandbox-plugin-$VERSION.zip

chmod +x gradlew
./gradlew buildPlugin -PplatformPath= --console=plain
test -f "build/distributions/$ZIP"
cat > build/updatePlugins.xml <<XML
<?xml version="1.0" encoding="UTF-8"?>
<plugins>
  <plugin id="com.claudesandbox.ide" url="https://github.com/$REPO/releases/download/$TAG/$ZIP" version="$VERSION">
    <name>Claude Sandbox (WSL)</name>
    <idea-version since-build="261"/>
    <description>Startet Claude Code (oder ein anderes KI-Werkzeug) in einer isolierten WSL2-Sandbox und verwaltet die sichtbaren Windows-Ordner.</description>
  </plugin>
</plugins>
XML
echo "Gebaut: build/distributions/$ZIP"
[ "${1:-}" = "--no-release" ] && exit 0
gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 || gh release create "$TAG" --repo "$REPO" \
  --title "Claude Sandbox Plugin" --notes "Plugin für CLion und Rider. Die aktuelle Version steht in updatePlugins.xml, Änderungen in claude-sandbox/CHANGELOG.md."
gh release upload "$TAG" "build/distributions/$ZIP" build/updatePlugins.xml --repo "$REPO" --clobber
echo "Veröffentlicht: https://github.com/$REPO/releases/tag/$TAG"
