# Claude Usage Bar

Kleine Leiste auf der Windows-Taskleiste, die den Claude-Verbrauch anzeigt:
zwei Balken (5-Stunden-Session und Woche) mit weißem Zeit-Marker.

- **Grün**: Verbrauch liegt vor der verstrichenen Zeit
- **Gelb**: bis 10 % darüber
- **Rot**: mehr als 10 % darüber
- **Oranger Punkt**: Werte sind nicht aktuell (Fehler oder Cache)

Die Werte kommen von der Anthropic-OAuth-Usage-Schnittstelle (Abonnement). Es werden nur deine lokalen Claude-Zugangsdaten (`~/.claude/.credentials.json`) gelesen und ausschließlich an `api.anthropic.com` gesendet.

## Voraussetzungen

- Windows 10/11 mit Windows PowerShell 5.1 (vorinstalliert)
- Claude Code einmal angemeldet (`claude`), sodass die Zugangsdaten existieren

## Installation

```bat
if not exist "%USERPROFILE%\.ai-tools\.git" git clone https://github.com/slamander-productions/ai-tools.git "%USERPROFILE%\.ai-tools"
git -C "%USERPROFILE%\.ai-tools" pull --ff-only origin main
powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\.ai-tools\claude-usage-bar\Install.ps1"
```

Die Befehle funktionieren aus jedem Ordner und können beliebig oft ausgeführt werden (erneut ausführen = aktualisieren). Install.ps1 kopiert die Dateien nach `%LOCALAPPDATA%\ClaudeUsageBar\app`, richtet den Autostart ein und startet die Leiste.

## Nutzung

- **Ziehen** mit der linken Maustaste: Leiste verschieben (Position wird gemerkt)
- **Rechtsklick**: Jetzt aktualisieren, Aktualisierungsintervall (30 s – 10 min), Mit Windows starten, Auf Updates prüfen, Beenden
- **Maus darüber halten**: Details und Stand

Einstellungen und Cache liegen in `%LOCALAPPDATA%\ClaudeUsageBar` und werden von Updates nicht angefasst.

## Update

Direkt von GitHub (Branch `main`): Rechtsklick → **Auf Updates prüfen** oder

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\ClaudeUsageBar\app\Update.ps1"
```

Die installierte Version steht in der Datei `VERSION`.

## Deinstallation

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\ClaudeUsageBar\app\Uninstall.ps1"
```

Beendet die Leiste, entfernt den Autostart und löscht alle Dateien samt Einstellungen.

## Hinweise

- Die Schnittstelle ist inoffiziell und kann sich ändern. Bei Fehlern (z. B. 429) wartet die Leiste automatisch länger.
- Abgelaufener Token: einmal `claude` starten.

## Versionierung

`MAJOR.MIGRATION.PATCH` – siehe [Haupt-README](../README.md#versionierung).
Änderungen stehen in [CHANGELOG.md](CHANGELOG.md).
