# <Tool-Name>

Kurze Beschreibung: Was macht das Tool und wofür ist es gut?

## Voraussetzungen

- ...

## Installation

Die Befehle funktionieren aus jedem Ordner und können beliebig oft ausgeführt werden.

Linux / macOS / WSL (bash):

```bash
[ -d "$HOME/.ai-tools/.git" ] || git clone https://github.com/slamander-productions/ai-tools.git "$HOME/.ai-tools"
# Installationsschritte hier, z. B. "$HOME/.ai-tools/<tool-name>/install.sh"
```

Windows (CMD):

```bat
if not exist "%USERPROFILE%\.ai-tools\.git" git clone https://github.com/slamander-productions/ai-tools.git "%USERPROFILE%\.ai-tools"
rem Installationsschritte hier
```

## Nutzung

Beispiele und Befehle.

## Update

Update direkt von GitHub (Branch `main`), z. B.:

```bash
git -C "$HOME/.ai-tools" pull --ff-only origin main
```

Plugins bieten zusätzlich, wenn möglich, ein automatisches Update.
Die installierte Version steht in der Datei `VERSION`.

## Deinstallation

...

## Versionierung

`MAJOR.MIGRATION.PATCH` – siehe [Haupt-README](../README.md#versionierung).
Änderungen stehen in [CHANGELOG.md](CHANGELOG.md).
