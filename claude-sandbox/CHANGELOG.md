# Changelog

## 1.0.3
- Doku: Installation des IDE-Plugins aus dem Release (inklusive Plugin-Repository für Updates) in beiden READMEs beschrieben.

## 1.0.2
- Plugin-Updates in Rider/CLion über ein Plugin-Repository: ZIP und `updatePlugins.xml` liegen im Release `claude-sandbox-plugin` (Adresse siehe plugin/README.md). Veröffentlicht wird mit `plugin/release.sh` (Linux/macOS/WSL) oder `plugin/release.ps1` (Windows). `updatePlugins.xml` liegt nicht mehr im Repo.
- Das Plugin lässt sich auch ohne installierte IDE bauen (`-PplatformPath=` leer lädt CLion).

## 1.0.1
- Plugin: automatische Updates über ein Plugin-Repository (`updatePlugins.xml`), Release-Skript `plugin/release.ps1` und Anleitung.

## 1.0.0
- Erste stabile Version: Sandbox-Manager für Windows (mehrere Sandboxen, Werkzeugauswahl, dauerhafte Ordner, Import vorhandener Mounts, Update von GitHub) und IDE-Plugin für CLion und Rider.

## 0.0.5
- Manager: Das automatische Einlesen beim ersten Start (0.0.4) ist wieder entfernt. Der Import läuft nur noch beim Hinzufügen einer vorhandenen Sandbox und über den Knopf `Mounts einlesen`.

## 0.0.3
- Manager: Beschriftungen und Knopfbreiten angepasst, nichts wird mehr abgeschnitten.

## 0.0.2
- Manager: `Mounts einlesen` übernimmt bereits eingehängte Windows-Ordner (`/proc/mounts`) und drvfs-Zeilen aus `/etc/fstab` in die Liste. `Vorhandene hinzufügen…` macht das automatisch. Es wird nichts in der Sandbox verändert, dauerhaft wird ein Ordner erst mit `Übernehmen`.

## 0.0.1
- Erste Version im Repository.
- IDE-Plugin für CLion und Rider (Mounts pro Projekt, Aushängen beim Schließen) übernommen. Die Version des Plugins
  folgt jetzt der Datei `VERSION`.
- Neu: Sandbox-Manager für Windows (Oberfläche): WSL-Installation auf Nachfrage, mehrere Sandboxen, Werkzeugauswahl
  (Claude Code, Codex CLI, Gemini CLI, eigener Start-Befehl), dauerhafte Ordner-Mounts, Update von GitHub.
- Das Plugin trennt dauerhaft eingehängte Ordner des Managers nicht.
