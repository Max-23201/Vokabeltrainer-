# Palm Harbor – Open-World-Browsergame (Mobile)

Ein eigenständiges Open-World-Spiel in einer sonnigen Küstenstadt, komplett im Browser (Three.js, keine externen Assets).

## Starten
Die Dateien müssen über einen Webserver geladen werden (ES-Module), z. B.:

```bash
cd game
python3 -m http.server 8080
# dann http://localhost:8080 öffnen (auf dem Handy: IP des Rechners im WLAN)
```

Oder den Ordner `game/` über GitHub Pages / Netlify veröffentlichen.

## Inhalt
- Stadt mit Downtown-Hochhäusern, Art-déco-Hotelmeile, Strand mit Pier und Riesenrad, Kanalviertel mit Booten, Wohnviertel mit Pools, Hafen mit Containern und Kränen, Parks
- Tag-/Nachtzyklus (Start zur goldenen Stunde), Schatten, spiegelnder Autolack, beleuchtete Fenster und Straßenlaternen bei Nacht
- Fahrzeuge: Limousine, Sportwagen, Cabrio, Pickup, SUV, Polizei und ein Helikopter
- Verkehrs-KI mit Ampeln, Fußgänger, Fahndungssystem mit Polizeiverfolgung
- Aufträge (Lieferfahrten mit Zeitbonus, Geldtaschen einsammeln), Minimap mit Route
- Synthetischer Sound: Motor mit Gangwechsel, Reifenquietschen, Sirene, Hupe, Wellen und ein generatives Radio

## Steuerung
| | Handy | Tastatur/Maus |
|---|---|---|
| Laufen / Lenken | linke Bildschirmhälfte ziehen | WASD / Pfeiltasten |
| Kamera | rechts wischen | Maus ziehen |
| Einsteigen / Aussteigen | gelbe Taste | F |
| Gas / Bremse | GAS / BREMSE | W / S |
| Handbremse / Springen | HANDBREMSE / SPRUNG | Leertaste |
| Rennen | RENNEN | Shift |
| Helikopter Höhe | ▲ / ▼ | Leertaste / C |
| Radio / Hupe | ♪ / 📯 | R / H |
| Karte vergrößern | auf Minimap tippen | – |

Die Grafikstufe (Niedrig/Mittel/Hoch) wählst du im Startmenü. Die Auflösung wird bei niedriger Bildrate automatisch reduziert.
