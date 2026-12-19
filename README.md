# Vokabeltrainer-
Vokabeln Lernen einfach gemacht 

## Homescreen-Widgets (Liquid Glass)

Die App enthält eine WidgetKit-Erweiterung (`GlassWidgets/`) mit zwei Widgets:

| Widget | Größe | Inhalt |
| --- | --- | --- |
| **Uhr** | klein | Uhrzeit in Schreibschrift (z. B. „17:23“) und darunter eine analoge Uhr |
| **Wochentag** | mittel | Englischer Wochentag in Schreibschrift und eine Kalenderzeile mit sieben Tagen, der heutige Tag eingekreist |

### Starten

1. `Vokabeltrainer.xcodeproj` in Xcode 16 oder neuer öffnen (für den iOS-26-Look Xcode 26).
2. Unter *Signing & Capabilities* für beide Targets (`Vokabeltrainer`, `GlassWidgetsExtension`) das eigene Team wählen.
3. Die App auf dem iPhone starten, dann den Homescreen gedrückt halten → *Bearbeiten* → *Widget hinzufügen* → „Vokabeltrainer“.

Für echtes Liquid Glass unter iOS 26: Homescreen gedrückt halten → *Bearbeiten* → *Anpassen* → *Klar*. Dann ersetzt das System den Hintergrund durch Glas. Im normalen Farbmodus zeichnen die Widgets einen eigenen mattierten Glas-Hintergrund.

### Aktualisierung

- **Uhr:** ein Timeline-Eintrag pro Minute für die nächste Stunde, danach lädt WidgetKit neu.
- **Wochentag:** Einträge zu jeder Mitternacht, Neuladen alle drei Stunden (übernimmt auch Zeitzonenwechsel).
- Zeitzone und Kalender folgen den Geräteeinstellungen, die Wochentage sind immer Englisch. Monats- und Jahreswechsel ergeben sich aus dem Kalender.

Schrift: [Ms Madi](https://github.com/googlefonts/ms-madi), SIL Open Font License 1.1 (`GlassWidgets/Fonts/OFL.txt`).
