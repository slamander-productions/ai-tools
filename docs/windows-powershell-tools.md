# Leitfaden: Windows-Tools mit PowerShell

Bewährtes Vorgehen aus `claude-usage-bar` (getestet und funktionierend) für Tools, die unter Windows laufen, per PowerShell installiert werden und sich von GitHub aktualisieren. Ergänzt die Regeln in [CLAUDE.md](../CLAUDE.md).

## 1. Aufbau

```
<tool>/
  README.md  VERSION  CHANGELOG.md
  <Tool>.ps1        Hauptprogramm
  Start.vbs         startet das Hauptprogramm ohne Konsolenfenster
  Install.ps1  Update.ps1  Uninstall.ps1
```

- **Programmdateien und Nutzerdaten trennen.** Programm nach `%LOCALAPPDATA%\<Tool>\app`, Einstellungen/Cache nach `%LOCALAPPDATA%\<Tool>`. So überschreibt ein Update nie Nutzerdaten, und nichts davon landet im Repo.
- **Skripte ermitteln ihren Ort selbst:** `$dir = Split-Path -Parent $MyInvocation.MyCommand.Path`. Nie vom aktuellen Ordner abhängen.
- **Version nur in `VERSION`** (eine Zeile). Programm, Update und README-Tabelle lesen/spiegeln sie.

## 2. Installationsbefehl (README)

Läuft aus jedem Ordner, ist beliebig oft ausführbar (idempotent) und aktualisiert dabei gleich:

```powershell
$repo = "$env:USERPROFILE\.ai-tools"
if (-not (Test-Path "$repo\.git")) { git clone https://github.com/slamander-productions/ai-tools.git $repo }
git -C $repo pull --ff-only origin main
powershell -NoProfile -ExecutionPolicy Bypass -File "$repo\<tool>\Install.ps1"
```

`Install.ps1` beendet eine laufende Instanz (sonst läuft sie doppelt), kopiert die Dateien nach `%LOCALAPPDATA%`, legt bei Bedarf den Autostart an (`.lnk` im Startup-Ordner, Ziel `wscript.exe Start.vbs`) und startet das Tool.

## 3. Update direkt von GitHub

`Update.ps1` mit zwei Wegen:

1. **HTTPS:** `VERSION` von `raw.githubusercontent.com/<org>/<repo>/main/<tool>/VERSION` holen, mit der lokalen vergleichen (`[version]`), bei neuerer Version alle Dateien in ein Temp-Verzeichnis laden und erst danach kopieren (kein halbes Update bei Abbruch).
2. **Fallback Git** (z. B. wenn das Repo privat ist, dann liefert Raw einen 404): `git -C "$env:USERPROFILE\.ai-tools" pull --ff-only origin main`, Dateien aus dem Klon kopieren.

Ausgabe bei Erfolg `UPDATED vALT -> vNEU`; ein Menüpunkt im Tool kann das auswerten und neu starten. Das Tool kann sich nicht selbst aus einer alten Version reparieren: Fehler im Update-Skript erfordern einmal den erneuten Installationsbefehl.

## 4. Typische Fallen

- **Git und `$ErrorActionPreference = 'Stop'`:** Git schreibt normale Meldungen („From https://…“) nach stderr. Windows PowerShell 5.1 macht daraus einen Abbruch. Vor dem Git-Aufruf auf `'Continue'` stellen und nur `$LASTEXITCODE` auswerten. Außerdem `$env:GIT_TERMINAL_PROMPT = '0'`, damit es nicht auf eine Eingabe wartet.
- **Raw-Dateien privater Repos** sind ohne Anmeldung nicht erreichbar (404). Git-Fallback einplanen oder Repo öffentlich halten.
- **Netzwerkaufrufe nie im UI-Thread.** Bei GUI-Tools im Hintergrund (`[powershell]::Create()` + `BeginInvoke`) laufen lassen und per Timer abholen; sonst hängt die Oberfläche.
- **Backoff bei Fehlern** (z. B. HTTP 429, `Retry-After` beachten), letzten guten Wert im Cache halten und als „nicht aktuell“ markieren.
- **Umlaute in `.ps1`:** Windows PowerShell 5.1 liest Dateien ohne BOM als ANSI. Skripte mit Umlauten als UTF-8 **mit BOM** speichern oder Umlaute in Meldungen vermeiden (`ae`, `ue`).
- **Zeitzonen:** API-Zeiten als UTC parsen und intern in UTC rechnen.
- **Tokens/Zugangsdaten:** nur lesen, nie loggen, nie ins Repo, nur an den vorgesehenen Dienst senden.
- **Windows-PowerShell 5.1 ist Standard.** Kein `pwsh`-only-Syntax (z. B. `??`, `&&`), außer es wird ausdrücklich vorausgesetzt.

## 5. Ablauf einer Änderung (mehrere Rollen im selben Checkout)

1. `git status` und aktuellen Branch prüfen; fremde uncommittete Änderungen nicht anfassen.
2. Nicht im geteilten Checkout den Branch wechseln, sondern einen Worktree nutzen: `git worktree add <pfad> tool/<name>`, dort arbeiten, committen, danach `git worktree remove <pfad>`.
3. `VERSION` (PATCH), `CHANGELOG.md` und die Versionsspalte in der Haupt-README erhöhen.
4. Nur eigene Dateien stagen (`git add <ordner>`, kein `git add -A`).
5. Nach `main` mergen (`--no-ff`). **Push nur nach Rückfrage.**
6. Nach dem Push das Tool auf einem Windows-Rechner einmal mit dem README-Installationsbefehl und dem Update-Menüpunkt prüfen. Ohne Windows-Test im Bericht offen sagen, dass nicht getestet wurde.

## 6. Datenschutz-Check vor jedem Release

Suche im Tool-Ordner nach Benutzername, E-Mail, Hostname und festen Pfaden (`C:\Users\…`, `/home/…`). Screenshots und Fehlerbilder mit Pfaden gehören nach `.tmp/` (ist ignoriert), nicht ins Repo.
