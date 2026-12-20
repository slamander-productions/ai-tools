# Claude Sandbox

Isolierte WSL2-Umgebungen („Sandboxen“) für KI-Werkzeuge auf Windows. **Claude Code** ist der Standard,
andere Werkzeuge (Codex CLI, Gemini CLI oder jeder beliebige Befehl) laufen genauso.

Das Werkzeug besteht aus zwei Teilen:

| Teil | Ordner | Aufgabe |
|---|---|---|
| **Sandbox-Manager** (Windows-Oberfläche) | [`manager/`](manager) | Installiert bei Bedarf WSL, richtet Sandboxen ein, verwaltet mehrere, hängt Ordner **dauerhaft** ein |
| **IDE-Plugin** für CLion und Rider | [`plugin/`](plugin) | Startet das Werkzeug aus der IDE und hängt Ordner pro Projekt ein; **beim Schließen wird ausgehängt** |

Beide arbeiten mit denselben Sandboxen und kommen sich nicht in die Quere: Was der Manager dauerhaft einhängt,
trennt das Plugin nie.

## Warum eine Sandbox?

Das KI-Werkzeug läuft in einer eigenen Linux-Distribution ohne Zugriff auf Windows. Sichtbar ist nur, was du
ausdrücklich einhängst (und pro Ordner auf Wunsch nur lesbar). Die Sandbox hat weder Windows-Laufwerke
(`automount` aus) noch Windows-Programme (`interop` aus) und der Benutzer hat kein `sudo`.

## Voraussetzungen

- Windows 10 (22H2) oder Windows 11
- Internetverbindung bei der Einrichtung
- Alles Weitere (WSL, Ubuntu, Claude Code …) installiert der Manager auf Nachfrage

## Installation (Manager)

In **Windows PowerShell** (nicht als Administrator nötig):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/slamander-productions/ai-tools/main/claude-sandbox/manager/install.ps1)))
```

Das lädt den Stand von `main` nach `%LOCALAPPDATA%\ClaudeSandbox\manager`, legt den Startmenü-Eintrag
**Sandbox-Manager** an und startet den Manager.

Alternativ aus einem Klon des Repos: `claude-sandbox\manager\Sandbox-Manager.cmd` doppelklicken.

## Installation (IDE-Plugin, optional)

Das Plugin für CLion und Rider startet das Werkzeug aus der IDE. Kurzfassung:

1. ZIP aus dem [Release „Claude Sandbox Plugin“](https://github.com/slamander-productions/ai-tools/releases/tag/claude-sandbox-plugin) herunterladen.
2. In der IDE *Einstellungen > Plugins > Zahnrad > Plugin von Datenträger installieren…*, ZIP wählen.
3. Für automatische Updates unter *Manage Plugin Repositories…* diese Adresse eintragen:
   `https://github.com/slamander-productions/ai-tools/releases/download/claude-sandbox-plugin/updatePlugins.xml`
4. IDE neu starten, unter *Einstellungen > Tools > Claude Sandbox* den Namen der Sandbox eintragen.

Ausführlich: [plugin/README.md](plugin/README.md#installieren).

## Nutzung

1. **WSL**: Oben links zeigt der Manager, ob WSL bereit ist. Falls nicht, `WSL installieren` (Administratorrechte,
   danach evtl. Windows neu starten).
2. **Neue Sandbox…**: Name und Benutzer eingeben, Werkzeuge ankreuzen (Standard: Claude Code). Der Manager lädt
   Ubuntu 24.04, legt Benutzer und Isolation an und installiert die Werkzeuge. Das dauert einige Minuten.
3. **Mehrere Sandboxen**: Links erscheint jede Sandbox in der Liste, jede mit eigenen Ordnern und eigenem
   Start-Befehl. `Vorhandene hinzufügen…` übernimmt eine bereits bestehende WSL-Distribution.
4. **Ordner dauerhaft einhängen**: Im Baum rechts mit `+ Ordner` einen Windows-Ordner wählen. Der Haken bestimmt, ob
   er eingehängt sein soll, `Schreibschutz` schaltet auf nur lesbar, `- Entfernen` nimmt ihn aus der Liste.
   `Mounts einlesen` übernimmt Ordner, die in der Sandbox schon eingehängt sind (auch von Hand oder durch das Plugin).
   `Übernehmen` hängt sofort ein bzw. aus und trägt die Ordner so ein, dass sie bei jedem Start der Sandbox wieder
   da sind (`/etc/fstab`).
5. **Starten**: Öffnet ein Konsolenfenster mit dem gewählten Start-Befehl (`claude`, `codex`, `gemini`, `bash` oder
   eigener Befehl). Ist im Baum ein Ordner markiert, startet das Werkzeug dort, sonst im Home.
6. **Werkzeuge installieren/aktualisieren…** installiert weitere Werkzeuge nachträglich oder aktualisiert sie.
7. **Beenden** stoppt die Sandbox, **Sandbox löschen…** entfernt sie samt Inhalt (Windows-Ordner bleiben unberührt).

### Ordnerstruktur in der Sandbox

Die Windows-Struktur ab `C:` bleibt im Home erhalten:

| Windows | Sandbox |
|---|---|
| `C:\Projects` | `~/Projects` |
| `C:\Users\me\code` | `~/Users/me/code` |
| `D:\data` | `~/D/data` |

Die Wurzel von `C:` selbst lässt sich nicht einhängen.

### Zusammenspiel mit dem IDE-Plugin

Im Plugin (*Einstellungen > Tools > Claude Sandbox*) den Namen der Sandbox eintragen. Das Plugin hängt die Ordner des
Projekts beim Öffnen ein und beim Schließen wieder aus, **außer** sie sind im Manager dauerhaft eingetragen
(Liste `/etc/claude-sandbox/persistent.list` in der Sandbox). Einbauen und Bauen: [plugin/README.md](plugin/README.md).

## Update

- **Manager**: Button `Nach Updates suchen` (vergleicht mit `VERSION` auf `main` und aktualisiert), oder den
  Installationsbefehl oben erneut ausführen.
- **KI-Werkzeuge**: `Werkzeuge installieren…` oder in der Sandbox z. B. `claude update`.
- **Plugin**: automatisch über ein Plugin-Repository in Rider/CLion, Einrichtung in [plugin/README.md](plugin/README.md#automatische-updates-in-rider-und-clion). Alternativ von Datenträger installieren.

## Deinstallation

Sandboxen im Manager löschen, dann `%LOCALAPPDATA%\ClaudeSandbox` und den Startmenü-Eintrag „Sandbox-Manager“
entfernen. Das Plugin in der IDE unter *Plugins* deinstallieren.

## Bekannte Einschränkung: Claude App

Eingehängte Ordner sind über `\\wsl.localhost\<Sandbox>\…` von Windows aus nicht lesbar. Die Claude App prüft den
Ordner beim Anlegen eines neuen Chats offenbar über diesen Weg und lehnt ihn ab
([Fehlermeldung](docs/claude-app-ordnerfehler.png)). Abhilfe: Chat anlegen, solange der Ordner ausgehängt ist,
danach einhängen.

## Sicherheit

Ein eingehängter Ordner ist in der Sandbox les- und, wenn nicht schreibgeschützt, beschreibbar. Das KI-Werkzeug kann
dort Windows-Dateien ändern oder löschen. Hänge nur ein, was bearbeitet werden soll, und nutze `Schreibschutz` für
alles, was nur gelesen werden muss.

## Versionierung

`MAJOR.MIGRATION.PATCH` – siehe [Haupt-README](../README.md#versionierung). Die Version steht in `VERSION`,
Änderungen in [CHANGELOG.md](CHANGELOG.md).
