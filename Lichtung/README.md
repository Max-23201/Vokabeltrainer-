# Lichtung

iPhone-App zum Aufräumen deiner Fotos. **Rechts bleibt. Links ist weg.**

- **Übersicht:** Jeder Monat ist eine Farbschicht. Die Farbe kommt aus den Fotos des Monats, die Höhe zeigt den Speicherplatz.
- **Wischen:** Nach links zerfällt das Foto unter deinem Finger zu Staub. Lässt du vorher los, heilt es wieder. Nach rechts bleibt es im Licht.
- **Prüfen:** Vor dem Löschen siehst du alles noch einmal. Antippen rettet ein Foto.
- **Finale:** Aus dem Staub der gelöschten Fotos wird die Zahl, um die dein iPhone leichter ist.

Dazu gibt es eigene Stapel für „An diesem Tag“, neue Fotos, Screenshots, Videos und große Dateien, außerdem Zoom mit zwei Fingern und Rückgängig.

## Auf dein iPhone bringen

### Mit einem Mac

Du brauchst Xcode 16 oder neuer (für ein iPhone mit iOS 26 Xcode 26) und eine normale Apple-ID. Die App läuft ab iOS 17.

1. `Lichtung.xcodeproj` in Xcode öffnen.
2. Links das Projekt anklicken, dann Target „Lichtung“ › *Signing & Capabilities* › bei *Team* deine Apple-ID wählen. Meldet Xcode, dass die Kennung vergeben ist, ändere den *Bundle Identifier*.
3. iPhone anschließen, oben als Ziel auswählen und auf ▶ drücken.
4. Auf dem iPhone einmalig erlauben: *Einstellungen › Datenschutz & Sicherheit › Entwicklermodus* und danach *Einstellungen › Allgemein › VPN & Geräteverwaltung*.

Mit einer kostenlosen Apple-ID läuft die App 7 Tage, danach drückst du in Xcode noch einmal auf ▶. Für TestFlight oder den App Store brauchst du das kostenpflichtige Apple Developer Program.

### Ohne Mac

Bei jeder Änderung baut GitHub die App: *Actions › Lichtung › neuester Lauf › Artifacts › Lichtung-IPA*. Die Datei ist nicht signiert. Programme wie Sideloadly oder AltStore signieren sie auf deinem Rechner mit deiner Apple-ID und übertragen sie aufs iPhone. Auch hier gelten die 7 Tage.

## Was mit deinen Fotos passiert

- Beim ersten Start fragt die App nach Zugriff auf deine Mediathek. Für alle Funktionen wählst du *Vollen Zugriff erlauben*.
- Alles bleibt auf dem iPhone. Die App hat keine Server und keine Statistik. Nur Fotos, die bei dir in iCloud liegen, lädt iOS zum Anzeigen nach.
- Wischen löscht nichts, es merkt nur vor. Gelöscht wird erst, wenn du am Ende bestätigst. Danach fragt iOS selbst noch einmal nach.
- Gelöschte Fotos liegen 30 Tage im Album „Zuletzt gelöscht“. Erst wenn du es leerst, wird der Platz frei.
- Nutzt du iCloud-Fotos, verschwinden sie auch auf deinen anderen Geräten.

## Vorschau im Browser

Im Ordner `Vorschau` liegt eine spielbare Fassung für den Browser. Du wählst eigene Fotos aus und probierst das Wischen damit aus. Löschen kann sie nichts, das erlaubt iOS nur Apps.

```sh
cd Vorschau && python3 -m http.server
```

Dann `http://localhost:8000` öffnen.

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `Lichtung/App` | Start, Takt und Wechsel zwischen den Bildschirmen |
| `Lichtung/Home` | Farbschichten mit Linseneffekt |
| `Lichtung/Stage` | Wischbühne und Wippe WEG/BLEIBT |
| `Lichtung/Dust` | Metal-Renderer für Staub, Licht und Körner |
| `Lichtung/Review`, `Finale`, `Welcome` | Prüfen, Abschluss, erster Start |
| `Lichtung/Photos` | Mediathek, Stapel, vorgemerkte Fotos, Videos |
| `Lichtung/Design` | Dehnschrift, Farben, Federn, Haptik |
| `LichtungTests`, `LichtungUITests` | Tests, auch für das echte Löschen im Simulator |

Die App nutzt keine fremden Pakete. Die Metal-Shader übersetzt sie beim Start, deshalb brauchst du die separate Metal-Toolchain von Xcode 26 nicht.

Die Buchstaben sind Umrisse der Schrift [Anybody](https://github.com/Etcetera-Type-Co/Anybody) unter der [SIL Open Font License](Lizenzen/Anybody-OFL.txt). Die Bilder in `Testmedien` sind für dieses Projekt gerenderte 3D-Bilder. Sie füllen nur den Simulator beim Testen und stecken nicht in der App.
