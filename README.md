# ai-tools

Sammlung kleiner Tools für die Arbeit mit Claude (und anderen KI-Werkzeugen).

Jedes Tool liegt in einem eigenen Unterordner und hat eine eigene Anleitung und Version.

## Tools

| Tool | Beschreibung | Version |
|------|--------------|---------|
| [claude-usage-bar](claude-usage-bar/) | Taskleisten-Anzeige für 5h- und Wochen-Verbrauch von Claude (Windows) | 1.0.4 |
| [claude-sandbox](claude-sandbox/) | Isolierte WSL2-Sandboxen für Claude Code und andere KI-Werkzeuge: Windows-Manager mit Oberfläche und IDE-Plugin | 1.0.1 |

## Installation und Updates

Die Installation und das Update stehen in der README des jeweiligen Tools.
Ausgeliefert wird immer vom Branch `main`.

## Neues Tool anlegen

1. Branch erstellen: `git switch -c tool/<name>`
2. `_template/` nach `<name>/` kopieren und anpassen.
3. Fertig? Nach `main` übernehmen und die Tabelle oben ergänzen.

Regeln für alle Tools (Installation, Update, Doku, Datenschutz, Versionierung) stehen in [CLAUDE.md](CLAUDE.md).
Bewährtes Vorgehen für Windows-/PowerShell-Tools: [docs/windows-powershell-tools.md](docs/windows-powershell-tools.md).

## Versionierung

`MAJOR.MIGRATION.PATCH`, z. B. `1.0.3`

- **MAJOR**: nur auf ausdrücklichen Wunsch des Maintainers.
- **MIGRATION**: nicht rückgängig machbare Änderungen (Migrationen). Nur nach Rückfrage.
- **PATCH**: normale Änderungen.
