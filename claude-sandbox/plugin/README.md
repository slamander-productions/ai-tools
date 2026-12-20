# Claude Sandbox – IDE-Plugin für CLion und Rider

Startet Claude Code (oder ein anderes Werkzeug, Befehl einstellbar) in einer WSL2-Sandbox und verwaltet, welche Windows-Ordner darin sichtbar sind. Die Sandbox richtest du mit dem [Sandbox-Manager](../README.md) ein (Standardname `ClaudeSandbox`).

## Was das Plugin tut

- **Ordnerverwaltung und Claude-Start sind getrennt:**
  - **Sandbox-Ordner verwalten:** Das Tool-Fenster „Claude Sandbox“ am rechten Rand (Würfel-Symbol). Es startet Claude nicht. Zusätzlich gibt es *Tools > Sandbox-Ordner verwalten*.
  - **Claude Code in Sandbox starten** (Button mit Claude-Symbol in der Mitte der Haupt-Toolbar) öffnet Claude in einem Terminal-Tab im Ordner des aktuellen Projekts. Der Button ändert die Ordnerliste nie. Er hängt nur die aktivierten Ordner wieder ein (nach einem Neustart der Distribution sind sie weg). Den Startordner wählt er in dieser Reihenfolge:
    1. Das Projekt liegt in der Distribution (`\\wsl.localhost\ClaudeSandbox\...`): genau dieser Ordner.
    2. Das Projekt liegt auf Windows und ein aktiver Mount deckt es ab: der zugeordnete Ordner, zum Beispiel `C:\Projects\X` nach `~/Projects/X`.
    3. Der zugeordnete Ordner existiert in der Sandbox, ist aber nicht gemountet (zum Beispiel nur Unterordner sind gemountet): dieser Ordner. Eine Meldung weist darauf hin.
    4. Sonst das Home, mit einer Meldung.
- **Automatisch einhängen beim Öffnen eines Projekts (Standard):** Beim Öffnen eines Projekts werden dessen aktivierte Ordner im Hintergrund gemountet, ohne Klick. Das startet bei Bedarf auch die Distribution. Abschaltbar unter *Einstellungen > Tools > Claude Sandbox*. Ist kein Ordner aktiviert, passiert nichts.
- **Beim Schließen des Projekts** (auch beim Beenden der IDE) werden die Ordner wieder getrennt, außer eine andere offene Instanz braucht sie noch (siehe „Mehrere Instanzen“).
- **Eigenes Fenster statt IDE-Terminal (Standard):** Unter *Einstellungen > Tools > Claude Sandbox* lässt sich „Claude in eigenem Fenster öffnen“ ausschalten, dann läuft Claude als Tab im IDE-Terminal. Im Standard läuft Claude in einem normalen Windows-Konsolenfenster, das du auf jeden Bildschirm schieben kannst. (Ein Tab, den man aus dem IDE-Terminal herauszieht, startet die Sitzung neu.)
- **Tool-Fenster „Claude Sandbox“** (rechts): zeigt die gemounteten Ordner als Baum ab dem Laufwerk. Ein Haken bedeutet: soll gemountet sein. Mit „+“ wählst du Ordner im Explorer-Dialog aus, mit „−“ entfernst du sie.
- **Struktur wie in Windows**, ab `C:` im Home der Distribution:

  | Windows | Sandbox |
  |---|---|
  | `C:\Projects` | `~/Projects` |
  | `C:\Users\me\code` | `~/Users/me/code` |
  | `D:\data` | `~/D/data` |

  Die Wurzel von `C:` selbst lässt sich nicht einhängen, sie würde das Home überdecken.
- **Schreibschutz pro Ordner** (Stift-Symbol): mountet den Ordner mit `ro`.
- **Die Auswahl gehört zum Projekt:** Sie steht in `<Projekt>\.sandbox\mounts.json`. Jedes Projekt, also jede Instanz, hat seine eigene Liste. Neben der Datei liegt eine `.gitignore` mit `*`, weil die Pfade rechnerspezifisch sind. Die Datei lässt sich von Hand bearbeiten (Tool-Fenster: „Aktualisieren“ liest sie neu ein). Die frühere, globale Liste aus `claudeSandbox.xml` wird nicht mehr benutzt.

## Voraussetzungen

- Windows 11 mit WSL2 und einer Sandbox aus dem Manager (Standardname `ClaudeSandbox`, anderer Name unter *Einstellungen > Tools > Claude Sandbox*).
- Das Werkzeug (Standard: Claude Code) in der Sandbox installiert, das macht der Manager.
- CLion oder Rider ab 2026.1 (Build 261).

## Installieren

Voraussetzung: eine eingerichtete Sandbox (siehe [Sandbox-Manager](../README.md)) und CLion oder Rider ab 2026.1.

1. **ZIP herunterladen:** `claude-sandbox-plugin-<Version>.zip` aus dem [Release „Claude Sandbox Plugin“](https://github.com/slamander-productions/ai-tools/releases/tag/claude-sandbox-plugin). Nicht entpacken.
2. **In der IDE installieren:** *Einstellungen > Plugins > Zahnrad > Plugin von Datenträger installieren…*, die ZIP wählen, bestätigen.
3. **Automatische Updates einschalten (empfohlen):** *Einstellungen > Plugins > Zahnrad > Manage Plugin Repositories…*, mit `+` diese Adresse eintragen und mit OK schließen:

   ```
   https://github.com/slamander-productions/ai-tools/releases/download/claude-sandbox-plugin/updatePlugins.xml
   ```
4. **IDE neu starten.**
5. **Sandbox einstellen:** *Einstellungen > Tools > Claude Sandbox*, den Namen der Sandbox eintragen (Standard `ClaudeSandbox`) und bei Bedarf den Start-Befehl (Standard `claude`).

Der Button erscheint in der Mitte der Haupt-Toolbar. Falls nicht: Rechtsklick auf die Toolbar > *Toolbar anpassen*, oder *Tools > Claude Code in Sandbox starten*. Die Ordnerverwaltung ist das Tool-Fenster „Claude Sandbox“ am rechten Rand.

**Update:** Mit eingetragener Adresse meldet die IDE neue Versionen selbst unter *Einstellungen > Plugins > Updates*. Ohne sie die neue ZIP aus dem Release wie oben von Datenträger installieren.

**Deinstallieren:** *Einstellungen > Plugins > Installiert*, „Claude Sandbox (WSL)“ deaktivieren oder entfernen, IDE neu starten.

## Selbst bauen

Nur nötig, wenn du das Plugin selbst bauen willst. Sonst nimm die ZIP aus dem Release.

```powershell
.\build.ps1
```

Das Skript nutzt das Java aus CLion, Rider oder IntelliJ IDEA. Eine eigene Java- oder Gradle-Installation brauchst du nicht. Beim ersten Lauf lädt Gradle sich selbst herunter.

Die IDE, gegen die gebaut wird, steht in `gradle.properties` (`platformPath`).

## Automatische Updates in Rider und CLion

Die IDE kann das Plugin über ein eigenes Plugin-Repository aktualisieren, wie ein Plugin aus dem Marketplace.

1. *Einstellungen > Plugins > Zahnrad > Manage Plugin Repositories…* öffnen und diese Adresse eintragen:

   ```
   https://github.com/slamander-productions/ai-tools/releases/download/claude-sandbox-plugin/updatePlugins.xml
   ```
2. Das Plugin einmal installieren: im Tab *Marketplace* nach „Claude Sandbox“ suchen, oder die ZIP aus dem
   [Release „Claude Sandbox Plugin“](https://github.com/slamander-productions/ai-tools/releases/tag/claude-sandbox-plugin)
   per *Plugin von Datenträger installieren…*.
3. Ab jetzt meldet die IDE neue Versionen selbst (*Plugins > Updates*), die IDE danach neu starten.

### Veröffentlichen (für Maintainer)

1. `VERSION` erhöhen, `CHANGELOG.md` ergänzen, committen und `main` pushen.
2. Im Ordner `plugin` ausführen, das baut das Plugin und lädt ZIP und `updatePlugins.xml` in das Release
   `claude-sandbox-plugin` (benötigt die GitHub CLI `gh`, angemeldet):
   - Linux, macOS, WSL (JDK 21 oder neuer, die IDE-Plattform wird heruntergeladen): `bash release.sh`
   - Windows mit installierter IDE: `.\release.ps1`
   `--no-release` bzw. `-NoRelease` baut nur.

## Wie die Mounts funktionieren

Das Plugin ruft `wsl.exe -d ClaudeSandbox -u root` auf und führt `mount -t drvfs` aus. Dafür braucht es **kein sudo-Passwort**. Die Zielordner legt der normale Benutzer an, damit sie ihm gehören. Gemountet wird mit `uid`/`gid` des Benutzers und `umask=022`.

Die Mounts gelten, bis die Distribution beendet wird (`wsl --terminate`). Der Button und das Tool-Fenster stellen sie danach wieder her.

## Mehrere Instanzen

Mehrere Projekte oder IDEs (CLion und Rider) können denselben Ordner einhängen. Dafür führt das Plugin Buch:

- Jede Instanz (IDE-Prozess plus Projekt) legt eine Datei in `%LOCALAPPDATA%\ClaudeSandbox\leases` an. Sie listet die Ordner, die diese Instanz braucht. Die Dateien liegen außerhalb der Projekte, weil sich auch verschiedene Projekte einen Ordner teilen können.
- **Ein Ordner wird erst getrennt, wenn keine lebende Instanz ihn mehr braucht.** Schließt du ein Projekt, bleibt ein gemeinsam genutzter Ordner für die anderen gemountet.
- **Tote Instanzen werden erkannt.** Ob eine Instanz noch lebt, prüft das Plugin über Prozess-ID und Startzeit des Prozesses. Die Startzeit schützt davor, dass Windows eine alte ID an einen fremden Prozess vergibt. Stürzt eine IDE ab, räumt die nächste Instanz beim Mounten oder Schließen ihre Einträge auf und trennt, was sonst niemand braucht.
- **Schreibschutz bei gemeinsamen Ordnern:** Ein Ordner kann nur einmal eingehängt sein. Will eine Instanz ihn schreibbar und eine andere schreibgeschützt, ist er für beide schreibbar. Die Instanz mit Schreibschutz bekommt einen Hinweis.
- Im Tool-Fenster steht hinter einem Ordner, wie viele Instanzen ihn nutzen.
- Eine Sperrdatei sorgt dafür, dass zwei IDEs nicht gleichzeitig mounten oder trennen.
- Lässt sich ein Ordner beim Schließen nicht trennen (zum Beispiel weil dort noch Claude läuft), merkt sich das Plugin ihn und versucht es beim nächsten Mal erneut.

## Bekannte Einschränkung: Claude App

Eingehängte Windows-Ordner sind über `\\wsl.localhost\<Distribution>\...` von Windows aus nicht lesbar
("Zugriff verweigert"). Die Claude App prüft beim **Anlegen eines neuen Chats** den Ordner offenbar über diesen
Weg und lehnt eingehängte Ordner ab. Abhilfe: Chat anlegen, solange der Ordner ausgehängt ist, danach einhängen.
Schon bekannte Ordner lassen sich mit dem Plus-Button weiter nutzen. Das Plugin zeigt dazu beim Hinzufügen
eines Ordners einen Hinweis.

## Sicherheit

Ein gemounteter Ordner ist in der Sandbox **les- und, wenn nicht schreibgeschützt, beschreibbar**. Claude kann dort Windows-Dateien ändern oder löschen. Mounte nur, was Claude bearbeiten soll, und nimm `ro` für alles, was es nur lesen muss.

## Aufbau

| Datei | Aufgabe |
|---|---|
| `PathMapping` | Windows-Pfad zu Linux-Pfad |
| `WslRunner` | ruft `wsl.exe` auf, Skripte über stdin |
| `SandboxService` | mountet, trennt, liest den Zustand, gibt Ordner beim Schließen frei |
| `Leases` | Buchführung der Instanzen, Prozessprüfung, Sperre |
| `ProjectMounts` | Ordnerauswahl pro Projekt (`.sandbox/mounts.json`) |
| `SandboxSettings` | globale Einstellungen |
| `StartupMounter` / `SandboxProjectListener` | Mounten beim Öffnen, Freigeben beim Schließen |
| `SandboxPanel` / `SandboxToolWindowFactory` | Tool-Fenster mit Baum |
| `StartClaudeAction` / `TerminalLauncher` | Toolbar-Button, Terminal-Tab |
| `SandboxConfigurable` | Einstellungsseite |
