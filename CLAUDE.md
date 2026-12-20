# ai-tools – Projektregeln

Sammel-Repository für kleine Tools zum Arbeiten mit Claude (öffentlich auf GitHub).
Jedes Tool lebt in einem eigenen Unterordner.

## Regeln für alle Tools

- **Einfache Installation** direkt aus dem Repo.
- **Update-Möglichkeit** direkt von GitHub, wo immer es möglich ist.
- **Ordentliche Anleitungen** zu Installation und Nutzung (README pro Tool).
- **Plugins** (z. B. für Claude Code) sollen, wenn möglich, zusätzlich eine **automatische Update-Möglichkeit** bieten.
- **Fehlerresistente Befehle in Anleitungen:** Shell-/CMD-Befehle zur Installation dürfen **nicht vom aktuellen Ordner** der Kommandozeile abhängen. Sie nutzen feste Zielpfade (z. B. `"$HOME/.ai-tools"`, `%USERPROFILE%\.ai-tools`) oder `git -C <pfad>` statt `cd`, setzen Pfade in Anführungszeichen und lassen sich gefahrlos mehrfach ausführen (idempotent, z. B. klonen oder aktualisieren). Skripte ermitteln ihren eigenen Ort selbst.
- **Keine persönlichen Informationen** (Name, E-Mail, Pfade, Hostnamen, Rechnerdetails) in Code, Doku, Beispielen, Commits oder Logs. Die Tools sind öffentlich. Pfade generisch halten (`~`, `$HOME`, `<pfad>`).

## Branch-Workflow

- Jedes Tool wird auf einem **eigenen Branch** entwickelt.
- Fertige Änderungen werden auf den **Release-Branch** übernommen; von dort wird ausgeliefert (Installation/Updates beziehen sich auf den Release-Branch).
- Der Release-Branch heißt **`main`** (Remote-Default).

## Zusammenarbeit mehrerer Rollen im selben Checkout

Verschiedene Rollen (Sessions/Agenten) arbeiten gleichzeitig im **selben Checkout**. Daher gilt:

- Immer darauf achten, dass man sich nicht gegenseitig stört (Branch, Arbeitsverzeichnis, Index, Dateien).
- Vor dem Start `git status` und aktuellen Branch prüfen. Fremde, uncommittete Änderungen nicht überschreiben, verwerfen oder mitcommitten.
- Branch nicht wechseln, solange eine andere Rolle Änderungen offen hat. Nur eigene Dateien stagen (kein blindes `git add -A`).
- Wenn nötig **warten** bzw. nachfragen, statt in laufende Arbeit hineinzugreifen.

## Versionierung (wo sinnvoll): `MAJOR.MIGRATION.PATCH`

1. **MAJOR** – ändert sich nur, wenn der Nutzer es ausdrücklich sagt.
2. **MIGRATION** – nicht rückgängig machbare Updates (Migrationen o. ä.). Erhöhung **nur nach Rückfrage** beim Nutzer.
3. **PATCH** – normale Erhöhung bei jeder Änderung.

Jedes Tool führt seine Version an einer Stelle (z. B. `VERSION`-Datei), die auch das Update-Verfahren nutzt.

## Struktur eines Tools

Neue Tools starten von `_template/` (README, VERSION, CHANGELOG) in einem eigenen Unterordner und Branch `tool/<name>`.
Neue Tools werden in der Tabelle der Haupt-README eingetragen.
