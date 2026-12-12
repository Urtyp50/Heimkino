# DEQ2496 Control für macOS

Native macOS-App (SwiftUI + CoreMIDI) zur Fernsteuerung des **Behringer Ultracurve Pro DEQ2496** über MIDI-SysEx.

## Voraussetzungen

- macOS 13 (Ventura) oder neuer, Apple Silicon oder Intel
- Xcode 15 oder neuer (oder die Command Line Tools mit Swift 5.9+)
- ein MIDI-Interface mit macOS-Treiber; MIDI IN und OUT sind beide mit dem DEQ2496 verbunden
- am DEQ2496: **UTILITY** zweimal drücken (Seite 2), dort **MIDI ON** sowie **SysEx Senden und Empfangen ON** einstellen

## Starten

**Mit Xcode:** `Package.swift` öffnen, oben das Schema **DEQ2496App** und „My Mac“ wählen, dann ⌘R.

**Im Terminal:**
```
cd DEQ2496Control
swift run -c release DEQ2496App
```

**Tests** (Protokoll-Logik, laufen auch unter Linux):
```
swift test
```

## Bedienung

1. **Verbindung:** MIDI-Eingang und -Ausgang wählen, dann **Verbinden**. Die App sendet „Identify“ und liest danach automatisch die aktuellen Einstellungen.
2. **GEQ, PEQ, DEQ, Dynamik, Width, I/O & Delay, Feedback-Destroyer, Bypass:** Jede Änderung wird sofort gesendet. Bei Slider-Bewegungen bündelt die App die Nachrichten.
3. **Presets:** Speicherplätze 1–64 einlesen, aktivieren und überschreiben. Die aktuellen Einstellungen lassen sich als `.bin`-Datei sichern und laden. Das Format ist mit *DEQ2496-Control* (Windows) austauschbar.
4. **REW-Import** (PEQ-Seite oder ⌘I): In REW den Equalizer auf **FBQ2496** stellen, die Filter berechnen lassen und mit *File → Export → Export filter settings as text* exportieren. Die App zeigt eine Vorschau mit den gerundeten Gerätewerten und überträgt danach bis zu 10 Filter auf den linken Kanal, den rechten oder beide. Q-basierte Exporte, z. B. „Generic“, werden in Oktaven umgerechnet. Gains außerhalb von ±15 dB werden begrenzt.
5. **Display:** zeigt den aktuellen Bildschirm des Geräts.

Änderungen direkt am Gerät überträgt der DEQ2496 nicht von selbst. Danach **Neu lesen** (⌘R) drücken.

## Besonderheiten

- **Stereo Link (Firmware 2.5):** Zwei Gruppen von Werten ignoriert das Gerät per SysEx: die PEQ-Frequenz von Filter 6–10 und bei DEQ 3 Attack, Release und Frequenz. Für diese Werte schreibt die App automatisch das komplette Edit-Preset neu (Befehl `20 00`).
- **PEQ im Modus Single/Auto:** Das Gerät setzt Bandbreite und Gain beim Aus- und Einschalten oder bei einem Preset-Wechsel zurück. Dauerhaft bleiben die Werte nur in einem gespeicherten Preset.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `Sources/DEQ2496Kit` | Protokoll: SysEx-Rahmen, Parameteradressen (Befehl `22`), Preset-Layout (378 Bytes), Wertetabellen, Formatierung. Plattformunabhängig und getestet. |
| `Sources/DEQ2496App` | macOS-App: CoreMIDI (`MIDIManager`), Zustand (`DeviceModel`), Oberfläche |
| `Tests/DEQ2496KitTests` | 23 Tests, u. a. mit Original-Nachrichten aus dem Windows-Tool |

Die Protokolldetails stehen in `../DEQ2496-protokoll.md`.

## Noch nicht am Gerät verifiziert

- Bytereihenfolge der Bypass-Schalter im Preset (Bytes 343–354)
- Wie die Width-Asymmetrie im Preset gespeichert ist. Die App sendet sie korrekt, zeigt nach „Neu lesen“ aber womöglich einen falschen Wert an.
