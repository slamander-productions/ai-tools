# Claude Usage Bar

Kleine Leiste auf der Windows-Taskleiste, die den Claude-Verbrauch anzeigt:
zwei Balken (5-Stunden-Session und Woche) mit weißem Zeit-Marker.

- **Grün**: Verbrauch liegt vor der verstrichenen Zeit
- **Gelb**: bis 10 % darüber
- **Rot**: mehr als 10 % darüber
- **Oranger Punkt**: Werte sind nicht aktuell (Fehler oder Cache)
- Bei Vollbild-Anwendungen (Video, Spiel, F11) auf demselben Monitor blendet sich die Leiste automatisch aus und kommt danach zurück.

Die Werte kommen von der Anthropic-OAuth-Usage-Schnittstelle (Abonnement). Es werden nur deine lokalen Claude-Zugangsdaten (`~/.claude/.credentials.json`) gelesen und ausschließlich an `api.anthropic.com` gesendet.

## Voraussetzungen

- Windows 10/11 mit Windows PowerShell 5.1 (vorinstalliert)
- Claude Code einmal angemeldet (`claude`), sodass die Zugangsdaten existieren

## Installation

```powershell
$repo = "$env:USERPROFILE\.ai-tools"
if (-not (Test-Path "$repo\.git")) { git clone https://github.com/slamander-productions/ai-tools.git $repo }
git -C $repo pull --ff-only origin main
powershell -NoProfile -ExecutionPolicy Bypass -File "$repo\claude-usage-bar\Install.ps1"
```

Die Befehle (PowerShell) funktionieren aus jedem Ordner und können beliebig oft ausgeführt werden (erneut ausführen = aktualisieren). Install.ps1 kopiert die Dateien nach `%LOCALAPPDATA%\ClaudeUsageBar\app`, richtet den Autostart ein und startet die Leiste.

## Tray-Icons

Zusätzlich zur Leiste zeigt das Tool zwei Icons im Infobereich der Taskleiste, jeweils als **Kuchendiagramm**: Der farbig gefüllte Teil (ab 12 Uhr im Uhrzeigersinn) ist der Verbrauch, der Rest ist hellgrau, der **schwarze Punkt mit weißem Rand** zeigt, wie weit die Zeit schon ist. Liegt die Füllung vor dem Punkt, wird es knapp. Die Farbe ist die gleiche Ampel wie bei den Balken. Das Icon **ohne Ring** ist die 5-Stunden-Session, das Icon **mit dunklem Ring** die Woche (Details im Tooltip). Die Icons überlagern kein Vollbild. Ein Linksklick blendet die Leiste ein oder aus, per Rechtsklick-Menü lassen sich Leiste und Icons einzeln abschalten.

Windows 11 legt neue Icons zunächst hinter den Pfeil (`^`) im Infobereich. Zum dauerhaften Anzeigen ziehst du sie einmal aus dem Pfeil-Menü in die Taskleiste.

## Nutzung

- **Ziehen** mit der linken Maustaste: Leiste verschieben (Position wird gemerkt)
- **Rechtsklick**: Jetzt aktualisieren, Aktualisierungsintervall (30 s – 10 min), Mit Windows starten, Auf Updates prüfen, Beenden
- **Maus darüber halten**: Details und Stand

Einstellungen und Cache liegen in `%LOCALAPPDATA%\ClaudeUsageBar` und werden von Updates nicht angefasst.

## Update

Direkt von GitHub (Branch `main`): Rechtsklick → **Auf Updates prüfen** oder

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ClaudeUsageBar\app\Update.ps1"
```

Das Update lädt zuerst direkt von GitHub. Ist das Repository privat (oder GitHub nicht erreichbar), nutzt es stattdessen Git im Klon unter `%USERPROFILE%\.ai-tools` (`git pull`) – dafür muss Git installiert und der Zugriff auf das Repository eingerichtet sein.
Die installierte Version steht in der Datei `VERSION`.

## Deinstallation

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ClaudeUsageBar\app\Uninstall.ps1"
```

Beendet die Leiste, entfernt den Autostart und löscht alle Dateien samt Einstellungen.

## Hinweise

- Die Schnittstelle ist inoffiziell und kann sich ändern. Bei Fehlern (z. B. 429) wartet die Leiste automatisch länger.
- Abgelaufener Token: einmal `claude` starten.

## Versionierung

`MAJOR.MIGRATION.PATCH` – siehe [Haupt-README](../README.md#versionierung).
Änderungen stehen in [CHANGELOG.md](CHANGELOG.md).
