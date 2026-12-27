# Lichtung

iPhone-App zum Aufräumen deiner Fotos. **Rechts bleibt. Links ist weg.**

Oben stehen zwei Knöpfe für zwei Arbeitsweisen.

**Wischen**

- **Übersicht:** Jedes Jahr ist eine Farbschicht. Die Farbe kommt aus den Fotos des Jahres, die Höhe zeigt den Speicherplatz. Ein Tipp klappt die Monate auf.
- **Wischen:** Nach links zerfällt das Foto unter deinem Finger zu Staub. Lässt du vorher los, heilt es wieder. Nach rechts bleibt es im Licht.
- **Prüfen:** Vor dem Löschen siehst du alles noch einmal. Antippen rettet ein Foto.
- **Finale:** Aus dem Staub der gelöschten Fotos wird die Zahl, um die dein iPhone leichter ist.

Unter „Extras“ gibt es eigene Stapel für „An diesem Tag“, neue Fotos, Screenshots, Videos und große Dateien, außerdem die kurze Einführung. Beim Wischen helfen Zoom mit zwei Fingern und Rückgängig.

**Videos** laufen von selbst und immer stumm. Antippen hält das Video an und startet es wieder. Der Knopf oben rechts auf dem Video schaltet den Ton ein und aus.

**Doppelte**

- **Finden:** Die App sucht im Hintergrund nach Serien vom selben Motiv und nach Kopien. Zu einer Serie gehören Fotos, die höchstens zwei Minuten auseinanderliegen. Kopien findet sie in der ganzen Mediathek.
- **Vorschlagen:** Von jeder Gruppe bleibt das beste Foto. Es zählen Gesichter (offene Augen, Blick zur Kamera, Schärfe), Schärfe, Auflösung und Dateigröße. Deine Favoriten schlägt die App nie zum Löschen vor.
- **Vergleichen:** Antippen zeigt die Fotos in groß. Vergrößerst du eine Stelle, zeigt das nächste Foto dieselbe Stelle.
- **Aufräumen:** Jede Gruppe hat ihren eigenen Löschknopf. Der rote Balken unten räumt alle Gruppen auf einmal auf. Beides bestätigst du in der Nachfrage von iOS.
- **Alle behalten:** Die Gruppe verschwindet aus der Liste und kommt nicht wieder.

## Auf dein iPhone bringen

Die App läuft ab iOS 17. iOS verlangt, dass jede App mit einer Apple-ID signiert ist. Eine kostenlose Apple-ID genügt, dann läuft die App 7 Tage und muss danach erneuert werden. Für TestFlight oder den App Store brauchst du das kostenpflichtige Apple Developer Program.

### Mit einem Mac

1. `Lichtung.xcodeproj` im aktuellen Xcode öffnen.
2. Links das Projekt anklicken, dann Target „Lichtung“ › *Signing & Capabilities* › bei *Team* deine Apple-ID wählen. Meldet Xcode, dass die Kennung vergeben ist, ändere den *Bundle Identifier*.
3. iPhone anschließen, oben als Ziel auswählen und auf ▶ drücken.
4. Auf dem iPhone einmalig erlauben: *Einstellungen › Datenschutz & Sicherheit › Entwicklermodus* und danach *Einstellungen › Allgemein › VPN & Geräteverwaltung*.

Zum Erneuern drückst du in Xcode noch einmal auf ▶.

**Neue Version einspielen:** Das alte Projekt in Xcode schließen, den Code neu herunterladen und `Lichtung.xcodeproj` aus dem neuen Ordner öffnen. Danach Team und iPhone auswählen und auf ▶ drücken. Die App wird überschrieben, deine Entscheidungen bleiben erhalten.

**Bricht die App ab?** iPhone anschließen und die App mit ▶ aus Xcode starten. Xcode hält dann an der Stelle an, an der es hakt.

### Mit einem Windows-PC

Du brauchst die Datei `Lichtung.ipa`. GitHub baut sie bei jeder Änderung: *Actions › Lichtung › neuester Lauf › Artifacts › Lichtung-IPA*.

1. [Sideloadly](https://sideloadly.io) oder [AltStore](https://altstore.io) auf dem PC installieren und das iPhone per Kabel anschließen.
2. Die IPA auswählen, mit deiner Apple-ID anmelden und übertragen.
3. Auf dem iPhone dieselben zwei Schalter wie beim Mac erlauben.

### Nur mit dem iPhone

AltStore Classic ab Version 2.3 kann IPA-Dateien laut Anbieter auch ohne Computer signieren. Die Ersteinrichtung direkt auf dem iPhone setzt iOS 27 voraus. Dieser Weg ist nicht getestet.

## Was mit deinen Fotos passiert

- Beim ersten Start fragt die App nach Zugriff auf deine Mediathek. Für alle Funktionen wählst du *Vollen Zugriff erlauben*.
- Alles bleibt auf dem iPhone. Die App hat keine Server und keine Statistik. Nur Fotos, die bei dir in iCloud liegen, lädt iOS zum Anzeigen nach.
- Wischen löscht nichts, es merkt nur vor. Gelöscht wird erst, wenn du am Ende bestätigst. Danach fragt iOS selbst noch einmal nach.
- Auch die Suche nach Doppelten läuft nur auf dem iPhone. Sie erkennt, ob Gesichter zu sehen sind, aber nicht, wer darauf ist.
- Gelöschte Fotos liegen 30 Tage im Album „Zuletzt gelöscht“. Erst wenn du es leerst, wird der Platz frei.
- Nutzt du iCloud-Fotos, verschwinden sie auch auf deinen anderen Geräten.

## Vorschau im Browser

Im Ordner `Vorschau` liegt eine spielbare Fassung für den Browser. Du wählst eigene Fotos aus und probierst das Wischen damit aus. Sie zeigt noch die Übersicht aus Version 1.1 und keine Doppelten. Löschen kann sie nichts, das erlaubt iOS nur Apps.

```sh
cd Vorschau && python3 -m http.server
```

Dann `http://localhost:8000` öffnen.

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `Lichtung/App` | Start, Takt und Wechsel zwischen den Bildschirmen |
| `Lichtung/Home` | die zwei Knöpfe, Jahre und Monate als Farbschichten mit Linseneffekt |
| `Lichtung/Duplicates` | doppelte Fotos finden, bewerten, vergleichen |
| `Lichtung/Stage` | Wischbühne und Wippe WEG/BLEIBT |
| `Lichtung/Dust` | Metal-Renderer für Staub, Licht und Körner |
| `Lichtung/Review`, `Finale`, `Welcome`, `Tutorial` | Prüfen, Abschluss, erster Start, Einführung |
| `Lichtung/Photos` | Mediathek, Stapel, vorgemerkte Fotos, Videos |
| `Lichtung/Design` | Dehnschrift, Farben, Federn, Haptik |
| `LichtungTests`, `LichtungUITests` | Tests, auch für das echte Löschen im Simulator |

Die App nutzt keine fremden Pakete. Die Metal-Shader übersetzt sie beim Start, deshalb brauchst du die separate Metal-Toolchain von Xcode 26 nicht.

Die Buchstaben sind Umrisse der Schrift [Anybody](https://github.com/Etcetera-Type-Co/Anybody) unter der [SIL Open Font License](Lizenzen/Anybody-OFL.txt). Die Bilder in `Testmedien` sind für dieses Projekt gerenderte 3D-Bilder. Sie füllen nur den Simulator beim Testen und stecken nicht in der App.
