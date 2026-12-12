# DEQ2496 MIDI/SysEx-Protokoll

Stand 16.11.2026. Gerät: Behringer DEQ2496, Firmware **V 2.5**, Geräte-ID 0, Stereo-Link aktiv.
Interface: iConnectivity mioXC, angesteuert über Web MIDI in Chrome (`bridge/`).

Quellen und wie verlässlich sie sind:
- **[G] am Gerät gemessen**: Wert geschrieben, Preset zurückgelesen, Änderung beobachtet, danach wiederhergestellt.
- **[P] aus dem Programm** DEQ2496-Control 1.0.0.10 (REA/Ghidra): beobachtet im Code.
- **[D] gedeutet**: Einheit oder Bedeutung aus Wertebereich, Fensternamen im Programm und Gerätefunktion geschlossen — noch nicht am Klang/Display bestätigt.

Rohdaten: `captures/edit_buffer_60_00.hex` (Ausgangsstand), `captures/scan_mod*.jsonl` (Adress-Suchlauf),
`captures/ranges2.jsonl` (Wertebereiche).

---

## 1. Voraussetzung am Gerät

UTILITY → Seite 2 **MIDI SETUP**: `MIDI = ON`, `RECEIVE SYSTEM EXCLUSIVE = ON`,
**`SEND SYSTEM EXCLUSIVE = ON`** (stand ab Werk auf OFF – dann antwortet das Gerät nicht). [G]

## 2. Rahmen

```
F0 00 20 32 <ID> 12 <Befehl> <Daten…> F7
```
`00 20 32` Behringer, `12` DEQ2496, `<ID>` = MIDI-Kanal − 1, `7F` = alle Geräte. [G][P]

| Befehl | Zweck | Anfrage | Antwort | |
|---|---|---|---|---|
| `01` | Geräteabfrage | `F0 00 20 32 7F 12 01 F7` | Befehl `02`, ASCII `DEQ2496 V 2.5`, `00` | [G] |
| `60` | Preset lesen (`00` = aktuelle Einstellungen) | `… 12 60 <nn> F7` | Befehl `20`, 378 Bytes | [G] |
| `20` | Preset schreiben | `… 12 20 <nn> <Daten> F7` | – | [P] nicht getestet |
| `22` | Einzelwert setzen | siehe 3. | – | [G] |
| `76` | Bildschirm lesen | `… 12 76 F7` | Befehl `36`, 1 Bit/Pixel, 7 Pixel je Byte | [P] nicht getestet |
| `24` | MIDI-Kanal setzen | `… 12 24 <k> F7` | – | [P] nicht getestet |
| Program Change | Preset aufrufen | `C<k> <nn>` | – | laut Autor |

## 3. Einzelwert setzen (`22`)

```
F0 00 20 32 <ID> 12 22 <Modul> <Kanal> <Parameter> <Anzahl> <Wert…> F7
```
- `<Kanal>` = **1** wirkt im Stereo-Link auf beide Seiten. `0` hatte im Stereo-Link keine Wirkung. [G]
  Das Originalprogramm setzt hier den Wert aus Preset-Byte `0x167` (= Link-Modus, siehe 5.). [P]
- `<Anzahl>` = 1 oder 2. **2-Byte-Werte: oberes 7-Bit-Byte zuerst** (`hi lo`, Wert = hi·128 + lo). [G]
- Werte außerhalb des gültigen Bereichs werden **verworfen**, nicht begrenzt. [G]
- Den PEQ-Filtertyp ändern **setzt das Gain dieses Filters zurück** (auf 30 = 0 dB). [G]
- Modul `127`, Parameter `0` = Seite am Display umschalten (Wert = Modulnummer). [P]

## 4. Preset-Daten (Antwort auf `60`, 378 Bytes, Index ab `F0`)

| Position | Inhalt | |
|---|---|---|
| 0–6 | `F0 00 20 32 <ID> 12 20` | [G] |
| 7 | Preset-Nummer | [G] |
| 8–9 | Länge, 14 Bit (`02 5D` = 349) | [G] |
| 10 … `0x166` | Einstellungen, siehe Modul-Tabellen | [G] |
| `0x167` | Kanal-Modus: 1 = Stereo Link, 0 = Dual Mono | [G] Wert / [P] Bedeutung |
| `0x168`–`0x177` | Preset-Name, ASCII, 16 Zeichen | [G] |
| `0x178`, `0x179` | `01 F7` | [G] |

14-Bit-Werte stehen im Preset ebenfalls **hi, lo**. Links/rechts liegen je nach Modul abwechselnd (GEQ) oder als zwei Blöcke (PEQ, DEQ, Dynamik).

## 5. Modul-Tabellen

Spalten: Parameter (`22`) · Position im Preset (L / R) · Bereich [G] · Ausgangswert · Bedeutung.

### Modul 0 – GEQ (31 Bänder, 20 Hz … 20 kHz)
| Par. | Position | Bereich | Bedeutung |
|---|---|---|---|
| 3–33 | `0x0D + 2·(Par−3)` / +1 | 0–60 | Band 1–31 Gain; 30 = 0 dB, 0,5 dB/Schritt → −15 … +15 dB [D] |
| 65 | `0x4B` / `0x4C` | 0–60 | GEQ-Gesamtpegel, 30 = 0 dB [D] |
| 2 | `0x0C` | 0–30 | ausgewähltes Band am Display [D] |
| 34–64 | – | – | rechte Seite einzeln; im Stereo-Link ohne Wirkung [G] |

### Modul 1 – PEQ (10 Filter, Filter n = 0…9)
Je Filter 5 Bytes: L ab `0x52 + 5n`, R ab `0x84 + 5n`.
| Par. | Byte im Filter | Bereich | Bedeutung |
|---|---|---|---|
| 3 + n | +0 | 0–30 | Breite: 0–24 = 1/60, 2/60, 3/60, 4/60, 5/60, 1/10, 1/9, 1/8, 1/7, 1/6, 1/5, 1/4, 1/3, 1/2, 3/4, 1, 3/2, 2, 3, 4, 5, 6, 7, 8, 10 Oktaven; 25–30 = Low Shelf 6 dB, Low Shelf 12 dB, High Shelf 6 dB, High Shelf 12 dB, Lowcut, Highcut [P: Listen im Programm, Bereich G] |
| 23 + 2n (2 Byte) | +1/+2 | 0–600 | Frequenz, **f = 20 Hz · 2^(Wert/60)** (1/60 Oktave) [D]; Beispiel 170 → 142,5 Hz |
| 63 + n | +3 | 0–60 (bei Typ 0: 0–105) | Gain, 30 = 0 dB, 0,5 dB/Schritt [D] |
| 83 + n | +4 | 0–4 | Modus: Off, Parametric, Auto (FBD), Single (FBD), Lock (FBD) [P: Liste im Programm, Bereich G] |
| 2 | `0x51` | 0–9 | ausgewählter Filter [D] |
| 0 | `0x4F` | fest | – |
Hinweis: 1-Byte-Schreiben auf einen Frequenz-Parameter setzt nur das untere Byte. [G]
Parameter 43 + 2n (rechte Seite) wirken im Stereo-Link auf beide Seiten. [G]

### Modul 2 – DEQ (Dynamischer EQ, 3 Bänder; L ab `0xBD`, R ab `0xDE`, Band-Abstand 11 Bytes)
| Par. (Band b = 0…2) | Position L | Bereich | Bedeutung [D] |
|---|---|---|---|
| 3 + b | `0xBD + 11b` | 0–60 | Gain/Grenze (30 = 0 dB) |
| 9 + b | `0xBE + 11b` | 0–60 | Gain (30 = 0 dB) |
| 15 + b | `0xBF + 11b` | 0–10 | Bandbreite/Q |
| 21 + 2b | `0xC1 + 11b` | 0–127 | Schwelle (Threshold) |
| 33 + 2b (2 Byte) | `0xC2 + 11b` | 0–255 | Attack/Release |
| 45 + b | `0xC4 + 11b` | 0–4 | Filtertyp |
| 51 + b | `0xC6 + 11b` | 0–127 | Ratio/Mischung |
| 53 (2 Byte) | `0xD0` | 0–600 | Frequenz (wie PEQ) |
| 63 + b | `0xC7 + 11b` | 0–19 | Ratio-Index |
| 0 | `0xBA` | 1–3 | Modus |
| 2 | `0xBC` | 0–5 | Seite/Auswahl |
Rechte Seite: Parameter +6 (z. B. 27/29, 39/41, 57/59) bzw. Position +0x21. [G]

### Modul 3 – Width
| Par. | Position | Bereich | Bedeutung [D] |
|---|---|---|---|
| 0 | `0x103` | 1–2 | Modus |
| 2 | `0x106` | 0–127 | Breite |
| 4 | `0x107` | 0–30 | |
| 5 | `0x108` | 0–90 | |
| 7 | `0x10A` | 0–105 | |

### Modul 4 – Dynamik (Kompressor/Expander und Limiter; L ab `0x113`, R ab `0x11C`)
| Par. L / R | Position L / R | Bereich | Bedeutung [D] |
|---|---|---|---|
| 5 / 6 | `0x114` / `0x11D` | 0–60 | Gain (30 = 0 dB) |
| 7 / 8 | `0x115` / `0x11E` | 0–60 | |
| 9 / 10 | `0x116` / `0x11F` | 0–15 | Ratio, Tabelle `1:1.1 … 1:100` (16 Stufen) [P] |
| 11 / 13 | `0x118` / `0x121` | 0–127 | Threshold |
| 15 / 17 (2 Byte) | `0x119` / `0x122` | 0–255 | Attack/Release |
| 19 / 20 | `0x11B` / `0x124` | 0–30 | |
| 21 / 23 | `0x126` / `0x12C` | 0–127 | Limiter Threshold |
| 25 / 27 | `0x128` / `0x12E` | 0–127 | |
| 29 / 31 (2 Byte) | `0x129` / `0x12F` | 0–255 | Limiter Release |
| 0 | `0x110` | 1–3 | Modus |
| 2 | `0x112` | 0–1 | |

### Modul 5 – IO / Delay
| Par. | Position | Bereich | Bedeutung [D] |
|---|---|---|---|
| 0 | `0x135` | 1–4 | Seite |
| 1 | `0x136` | 0–3 | Eingang (XLR / OPT / …) [P: Liste im Programm] |
| 2 | `0x137` | 0–3 | Abtastrate (44,1 / 48 / 88,2 / 96 kHz) [P: Liste] |
| 3 | `0x138` | 0–3 | Wortbreite / Takt |
| 4 | `0x139` | 0–6 | |
| 5 | `0x13A` | 0–60 | Pegel (30 = 0 dB) |
| 8 | `0x13D` | 0–3 | |
| 9 | `0x13E` | 0–1 | Delay ein/aus |
| 10 | `0x13F` | 0–2 | Delay-Einheit (ms / feet / meter) [P: Liste] |
| 11 / 13 | `0x141` / `0x143` | 0–127 | |
| 15 (2 Byte) | `0x144` | 0–400 | Delay-Zeit |

### Modul 6 – Feedback-Destroyer
| Par. | Position | Bereich | |
|---|---|---|---|
| 0 | `0x14B` | 2–3 | Modus [D] |
| 1 | `0x14C` | 0–19 | Empfindlichkeit/Tiefe [D] |
Weitere FBD-Werte reagierten nicht – vermutlich nur aktiv, wenn der FBD läuft.

### Modul 7 – Bypass
| Par. | Position | Bereich | Bedeutung [D] |
|---|---|---|---|
| 0 | `0x156` | 0–5 | |
| 1–6 | `0x157`, `0x159`, `0x15B`, `0x15D`, `0x15F`, `0x161` (+1 = rechts) | 0–1 | Bypass je Modul |
| 17 / 18 | – | 0–1 | Relais-Bypass links/rechts [P] |

### Modul 9 – RTA, Modul 12 – Meter
Nicht im Preset gespeichert. Parameter 127 = MIDI-Ausgabe der Messwerte ein/aus. [P]

## 5b. Ergänzungen vom 09.12.2026 (am Gerät bestätigt) [G]

- **Kanal-Modus** steht in UTILITY → Seite 1 „GENERAL SETUP“ → CHANNEL MODE; im Preset `0x167` (0 = Dual Mono, 1 = Stereo Link).
- Im **Dual Mono** muss das Kanal-Byte des `22`-Befehls **0** sein; die rechte Seite hat eigene Parameter
  (PEQ rechts: Typ 93+n, Breite 13+n, Frequenz 43+2n, Gain 73+n; GEQ-Pegel rechts: Modul 0 Par. 66 → `0x4C`).
- **PEQ-Gain ist invertiert:** Wert < 30 = Anhebung, > 30 = Absenkung, 0,5 dB/Schritt → dB = (30 − Wert)/2. −15 dB = 60.
  (Gilt vermutlich auch für den GEQ – noch nicht geprüft.)
- **Delay** (Seite I/O 4 „DIGITAL DELAY“): links `0x140/0x141`, rechts `0x142/0x143`, je 14 Bit in **0,02-ms**-Schritten;
  Temperatur `0x144/0x145` in 0,1 °C; Einheit `0x13F` (0 ms, 1 feet, 2 meter).
  **Delay rechts setzen: Modul 5, Parameter 13, 2 Bytes hi/lo** (Kanal-Byte 0 in Dual Mono). Beispiel 14 ms = 700 → `05 3C`.
- Der GEQ-Pegel rechts (`0x4C`) wirkt nicht auf den Ausgang.

## 6. Noch offen
- Bedeutung der mit [D] markierten Werte am Display gegenprüfen (Einheiten, Tabellen für Q, Attack/Release, Width).
- Dual-Mono-Betrieb (rechte Seite einzeln) – erfordert Umschalten des Kanal-Modus.
- Befehle `20` (Preset schreiben), `76` (Bildschirm) und `24` am Gerät testen.

## 7. Aus dem Handbuch (Kap. 7.1 MIDI-Implementierung), 10.12.2026 [Handbuch, am Gerät noch nicht geprüft]
- **Program Change 0–64:** lädt Preset 1–64, 0 = Initial Data.
- **Control Change 1–31:** GEQ links (20 Hz … 20 kHz), **33–63:** GEQ rechts, Wertebereich 0–61.
- Delay max. **300 ms** je Kanal, Auflösung 0,02 ms.
- Behringers eigene SysEx-Doku gilt laut behringerctl für die Hardware-Version 1 und ist nur teilweise richtig.
