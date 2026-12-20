# Changelog

## 1.0.9
- Tray-Icons: hellgrauer Rest statt dunkelgrau (mehr Kontrast zur Fuellfarbe), Zeit-Punkt schwarz mit weissem Rand, Wochen-Ring dunkel.

## 1.0.8
- Tray-Icons als Kuchendiagramm (Fuellung = Verbrauch) mit Punkt am Rand (= verstrichene Zeit) statt Zahl; Wochen-Icon mit Ring.

## 1.0.7
- Zwei Tray-Icons (5h als Quadrat, Woche als Kreis) mit Prozentzahl und Ampelfarbe, Klick blendet die Leiste ein/aus.
- Menue: "Leiste anzeigen" und "Tray-Icons anzeigen" (werden gespeichert).

## 1.0.6
- Vollbild-Erkennung ueber Windows (SHQueryUserNotificationState) zusaetzlich zur eigenen Pruefung.
- Leiste wird nur noch nach oben geholt, wenn noetig (nicht mehr jede Sekunde).

## 1.0.5
- Fix: Leiste blendet sich aus, wenn auf ihrem Monitor eine Vollbild-Anwendung im Vordergrund ist, statt sie zu ueberlagern.

## 1.0.4
- Fix: Update ueber Git brach wegen Git-Ausgabe auf stderr mit Fehler ab.

## 1.0.3
- Update: Fallback ueber Git, wenn das Repository privat ist.
- Anleitung in PowerShell.

## 1.0.2
- Anleitung: feste Pfade, aus jedem Ordner und mehrfach ausführbar.

## 1.0.1
- Claude-Logo links neben den Balken.

## 1.0.0
- Erste stabile Version.

## 0.0.1
- Erste Version: zwei Balken (5h-Session, Woche) mit Zeit-Marker auf der Windows-Taskleiste.
- Rechtsklick-Menue: Aktualisieren, Intervall, Autostart, Update von GitHub, Beenden.
- Nutzerdaten in `%LOCALAPPDATA%\ClaudeUsageBar`.
- Install-, Update- und Uninstall-Skript.
