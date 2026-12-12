# Behringer DEQ2496 – MIDI-SysEx-Protokoll (Referenz für das macOS-Tool)

Quellen:
- **[OFF]** Offizielle *Behringer DEQ2496 MIDI SysEx Implementation V1.4* (PDF, im Repo `Rsantct/deq2496/doc/`)
- **[RE]** Reverse Engineering von *DEQ2496-Control V1.0.0.10* (BigD, VB6, nativ kompiliert)
- **[BCTL]** `behringerctl` (Malvineous, GPL-3.0)

Status-Kennzeichnung: ✅ = aus Doku **und** Binary bestätigt · 🔍 = nur aus Binary · ⚠️ = Annahme, an Hardware prüfen

---

## 1. Rahmenformat ✅

```
F0 00 20 32 <DevID> 12 <Cmd> <Daten…> F7
```
- `00 20 32` = Behringer-Hersteller-ID
- `DevID` 0x00–0x7E, **0x7F = Broadcast** (wird von jedem Gerät angenommen)
- `12` = Modell-ID DEQ2496 (`7F` = jedes Behringer-Gerät)
- Antworten des Geräts kommen immer mit `DevID = 00`.

Voraussetzung am Gerät (UTILITY, Seite 2): MIDI = ON, SysEx senden **und** empfangen = ON.

## 2. Befehle ✅

| Cmd | Richtung | Format | Bedeutung |
|---|---|---|---|
| `01` | → | `F0 00 20 32 7F 12 01 F7` | Identify. Antwort `…12 02 <ASCII…> 00 F7` (z. B. „DEQ2496 V2.5“) |
| `20` | ↔ | `…20 <preset> <lenH> <lenL> <data…> F7` | Preset schreiben (0 = Edit-Buffer, 1–64). Ist auch die **Antwort** auf `60` |
| `21` | ↔ | `…21 <preset> <modul 0–7> <len> <data…> F7` | Modul-Preset schreiben / Antwort auf `61` |
| `22` | → | `…22 <modul> <lrmode> <offset> <len> <data…> F7` | **Einzelwert setzen** (Live-Steuerung) |
| `24` | → | `…24 <kanal 0–15> F7` | MIDI-Kanal setzen |
| `34`/`35` | ↔ | 7/8-kodiert + XOR | Firmware-Flash (nicht im Tool verwenden) |
| `60` | → | `F0 00 20 32 7F 12 60 <preset> F7` | Preset anfordern (0 = aktuelle Einstellungen) |
| `61` | → | `…61 <preset> <modul> F7` | Modul-Preset anfordern |
| `76` | → | `F0 00 20 32 00 12 76 F7` | Screenshot anfordern. Antwort `…12 36 <80×46 Bytes> F7` (7 Pixel/Byte, 320×80) |

**Hinweise:**
- Für ein leeres Preset antwortet das Gerät auf `60` gar nicht. Timeout etwa 500 ms. [BCTL]
- `lrmode` im `22`-Befehl: `0` = Dual Mono, `1` = Stereo Link. Er muss zum aktuellen Kanalmodus passen (Preset-Byte 359).

### 2-Byte-Werte (len = 2) ✅🔍
Beide Bytes sind 7-Bit, **MSB zuerst**: `hi = v >> 7`, `lo = v & 0x7F`.
Belegt durch die Sende-Routine (0x69F3E0: `Hex(Int(v/128)) & " " & Hex(v And 127)`) und die Leseroutinen (`b[n]*128 + b[n+1]`).
Beispiel aus dem Binary: `F0 00 20 32 00 12 22 01 00 17 02 00 00 F7` setzt PEQ-Frequenz links (Offset 23) auf 0 (= 20 Hz).

## 3. Parametertabelle für Cmd `22` ✅ [OFF]

`L`/`R` = linker/rechter Kanal. Bei mehreren Bändern ist Offset = Basis + Bandindex. „(+2)“ heißt, dass 2-Byte-Werte im Abstand 2 liegen.

### Modul 0 – GEQ (31 Bänder)
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 0 | 1 | 0/1 | Kanalanzeige (UI) |
| 1 | 1 | 0/1 | Modus: uncorrected / TRUE RESPONSE |
| 2 | 1 | 0–30 | ausgewähltes Band (UI) |
| 3–33 | 1 | 0–60 | Gain L, Band 0–30 |
| 34–64 | 1 | 0–60 | Gain R, Band 0–30 |
| 65 / 66 | 1 | 0–60 | Gain-Offset L / R |

**GEQ-Gain: dB = 15 − 0,5·v** (0 = +15 dB, 30 = 0 dB, 60 = −15 dB) ✅🔍 (Formel aus Form_GEQR: `(v−30)/2` mit umgekehrtem Vorzeichen)
Alternativ per Control Change im DIRECT-Modus: CC 1–31 = GEQ L, CC 33–63 = GEQ R, Wert 0–60.

### Modul 1 – PEQ (10 Filter pro Seite)
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 0 | 1 | 1–2 | Seite (UI) |
| 2 | 1 | 0–19 | Filter-Nr. (L1–10, R1–10) |
| 3–12 | 1 | 0–30 | Bandbreite/Typ L |
| 13–22 | 1 | 0–30 | Bandbreite/Typ R |
| 23–41 (+2) | 2 | 0–600 | Frequenz L |
| 43–61 (+2) | 2 | 0–600 | Frequenz R |
| 63–72 | 1 | 0–105 | Gain L |
| 73–82 | 1 | 0–105 | Gain R |
| 83–92 | 1 | 0–4 | Modus L: OFF, PARAM, AUTO, SNGL, LOCK |
| 93–102 | 1 | 0–4 | Modus R |

- **Bandbreite 0–24:** 1/60, 2/60, 3/60, 4/60, 5/60, 1/10, 1/9, 1/8, 1/7, 1/6, 1/5, 1/4, 1/3, 1/2, 3/4, 1, 3/2, 2, 3, 4, 5, 6, 7, 8, 10 Oktaven
- **25–30:** Low Shelf 6 dB, Low Shelf 12 dB, High Shelf 6 dB, High Shelf 12 dB, Low Cut, High Cut
- **PEQ-Gain:** v ≤ 60 → dB = 15 − 0,5·v; v > 60 → dB = −15 − (v − 60) (bis −60 dB bei v = 105)

### Modul 2 – DEQ (3 dynamische EQs pro Seite)
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 0 | 1 | 1–3 | Seite (UI) |
| 2 | 1 | 0–5 | DEQ-Nr. (L1–3, R1–3) |
| 3–5 / 6–8 | 1 | 0–60 | M-Gain L / R (dB = 15 − 0,5·v) |
| 9–11 / 12–14 | 1 | 0–60 | Threshold L / R (dB = −v) |
| 15–17 / 18–20 | 1 | 0–10 | Ratio L / R (Tabelle `deq_ratio`) |
| 21–25 / 27–31 (+2) | 2 | 0–200 | Attack L / R (Tabelle `attack_ms`) |
| 33–37 / 39–43 (+2) | 2 | 0–255 | Release L / R (Tabelle `release_ms`) |
| 45–47 / 48–50 | 1 | 0–4 | Filter L / R: L6, L12, H6, H12, BP |
| 51–55 / 57–61 (+2) | 2 | 0–600 | Frequenz L / R |
| 63–65 / 66–68 | 1 | 0–19 | Bandbreite L / R (Tabelle `deq_bw`, 1/10 … 10 Okt.) |

### Modul 3 – WIDTH
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 2 | 2 | 0–180 | Asymmetrie −90°…+90° (v − 90) |
| 4 | 1 | 0–30 | Stereobreite 0,0…3,0 (v/10) |
| 5 | 1 | 0–90 | Rotation −45°…+45° (v − 45) |
| 6 | 1 | 24–36 | Bass Trim −3…+3 dB ((v − 30)/2) |
| 7 | 1 | 0–105 | Frequenz 350…1400 Hz (350 + 10·v) |
| 8 | 1 | 10–30 | Shuffle 1,0…3,0 (v/10) |

### Modul 4 – DYN (Kompressor/Expander + Limiter)
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 3 / 4 | 1 | 0/1 | Modus L / R: Expander, Kompressor |
| 5 / 6 | 1 | 0–60 | M-Gain L / R (dB = 15 − 0,5·v) |
| 7 / 8 | 1 | 0–60 | Threshold L / R (dB = −v) |
| 9 / 10 | 1 | 0–15 | Ratio L / R (Tabelle `dyn_ratio`) |
| 11 / 13 | 2 | 0–200 | Attack L / R |
| 15 / 17 | 2 | 0–255 | Release L / R |
| 19 / 20 | 1 | 0–30 | Knee L / R (dB) |
| 21 / 23 | 2 | 0–200 | Limiter Hold L / R (Tabelle `hold_ms`, 0…1000 ms) |
| 25 / 27 | 2 | 0–240 | Limiter Threshold L / R (dB = −v/10) |
| 29 / 31 | 2 | 0–255 | Limiter Release L / R |

### Modul 5 – I/O
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 1 | 1 | 0–3 | Eingang: MAIN IN … DIG IN XLR |
| 2 | 1 | 0–3 | AUX/DIG OUT: INPUT … BEHIND WIDTH |
| 3 | 1 | 0–3 | RTA-Eingang: INPUT … RTA/MIC |
| 4 | 1 | 0–6 | Clock: 44,1 / 48 / 88,2 / 96 kHz / WordClock / XLR / OPT |
| 5 | 1 | 0–60 | Gain-Offset EQ (dB = 15 − 0,5·v) |
| 6 | 1 | 0/1 | Protokoll S/PDIF / AES3 |
| 7 | 1 | 0/1 | Noiseshaper |
| 8 | 1 | 0–3 | Dither OFF / 24 / 20 / 16 Bit |
| 9 | 1 | 0/1 | Delay-Pfad MAIN / AUX |
| 10 | 1 | 0–2 | Delay-Einheit ms / ft / m |
| 11 / 13 | 2 | 0–15000 | Delay L / R: **ms = v · 0,02** (max. 300 ms) 🔍 |
| 15 | 2 | 0–400 | Temperatur: **°C = v/10** 🔍 |
| 17 | 1 | 60…0 | Pegel Rauschgenerator −60…0 dB |

Delay-Umrechnung (aus Form_DELAY, 🔍): `c = 331,6 + 0,6·T` [m/s], `m = ms/1000 · c`, `ft = m · 3,28`, `°F = °C · 1,8 + 32`.

### Modul 6 – FBD (Feedback Destroyer)
| Offset | len | Wert | Bedeutung |
|---|---|---|---|
| 1 | 1 | 0–19 | FBD-Filter-Nr. |
| 2 | 1 | 63–105 | Max. Tiefe −18…−60 dB (PEQ-Gain-Skala) |
| 3 | 1 | 30–90 | Empfindlichkeit −3,0…−9,0 dB (−v/10) |
| 4 | 1 | 30–85 | Threshold 0…−40 dB |
| 5 / 6 | 1 | 0/1 | aktiv L / R |

Die FBD-Filter selbst sind PEQ-Filter im Modus AUTO/SNGL/LOCK (Modul 1).

### Modul 7 – BYPASS (global)
| Offset | Wert | Bedeutung |
|---|---|---|
| 0 | 0–5 | ausgewähltes Modul: GEQ, PEQ, DEQ, WIDTH, DYN, LIMIT |
| 1–6 | 0/1 | Bypass L je Modul |
| 7–12 | 0/1 | Bypass R je Modul |
| 17 / 18 | 0/1 | Bypass-Relais L / R |

### Modul 8 – UTIL · 9 – RTA · 11 – MEMORY · 12 – METER · 127 – MENU
| Mod | Offset | Wert | Bedeutung |
|---|---|---|---|
| 8 | 1 | 0–15 | Display-Kontrast |
| 8 | 3 | 0/1 | MIDI an/aus |
| 8 | 4 | 0–15 | MIDI-Kanal |
| 8 | 5–7 | 0/1 | Senden CC / PC / SysEx |
| 8 | 8–10 | 0/1 | Empfangen CC / PC / SysEx |
| 8 | 11 | 0/1 | CC-Modus DIRECT / NRPN |
| 9 | 1 | 0–2 | RTA-Kanal L / R / L+R |
| 9 | 2 | 0–12 | Max. Pegel 0…−60 dB (−5·v) |
| 9 | 4 | 0–3 | Bereich 15 / 30 / 60 / 90 dB |
| 9 | 5 | 0–60 | RTA-Frequenz (Tabelle `rta_freq_hz`, 1/6 Okt.) |
| 9 | 9 | 0–3 | Rate FAST / MID / SLOW / AVRG |
| 9 | 10 | 0–4 | Peak OFF / FAST / MID / SLOW / HOLD |
| 9 | 13 | 0/1 | Phantomspeisung Messmikro |
| **9** | **127** | 0/1 | **RTA-Werte über MIDI senden** |
| 11 | 2 | 0–64 | Preset-Nr. |
| 11 | 3 | 0–5 | Modul für Recall |
| 11 | 6 | 0–2 | GEQ-Recall COPY / ADD / SUB |
| 12 | 1 | 0–2 | Meter-Quelle INPUT / OUTPUT / DIGOUT |
| 12 | 2 | 0–2 | SPL-Bewertung OFF / dB(A) / dB(C) |
| **12** | **127** | 0/1 | **Meterwerte über MIDI senden** |
| 2 / 4 | 127 | 0/1 | DEQ- / DYN-Pegel senden |
| 5 | 127 | 0/1 | Samplerate senden |
| 127 | 0 | 0–12 | Menü auf dem Gerät anzeigen (GEQ … METER) |

Außerdem: Program Change 0–64 ruft Presets ab (0 = INITIAL DATA).

## 4. Preset-Datenblock (Antwort auf `60`) 🔍

Die komplette SysEx-Antwort ist **378 Bytes** lang. Die Bytes sind **nicht** 7/8-kodiert, 2-Byte-Werte stehen als MSB, LSB. Die Offsets unten beziehen sich auf die **gesamte Nachricht inklusive F0**. So arbeitet auch DEQ2496-Control, und so sind die `.bin`-Dateien aufgebaut.

| Offset | Inhalt | Quelle im Binary |
|---|---|---|
| 0–6 | `F0 00 20 32 00 12 20` | – |
| 7 | Preset-Nr. | Form_MEM |
| 8–9 | Länge MSB/LSB | – |
| 10–12 | ⚠️ unbekannt (vermutlich GEQ-Modus/UI) | – |
| **13–74** | **GEQ-Gains, verschränkt: L Band i = 13 + 2i, R Band i = 14 + 2i** (i = 0…30) | Form_GEQR 0x6A6C60 |
| 75–76 | GEQ: 2 weitere Werte (⚠️ vermutlich Gain-Offset L/R) | Form_GEQR |
| 77–81 | ⚠️ unbekannt | – |
| **82–131** | **PEQ L**: 10 Filter × 5 Bytes | REW-Import, Form_PEQ |
| **132–181** | **PEQ R**: 10 Filter × 5 Bytes | |
| | Filter n (Basis + 5n): `+0` Bandbreite/Typ, `+1/+2` Frequenz (MSB/LSB, 0–600), `+3` Gain (0–105), `+4` Modus (0–4) | |
| 182–188 | ⚠️ unbekannt | – |
| **189–221** | **DEQ L**: 3 Bänder × 11 Bytes | Form_DEQ 0x6F4920 |
| **222–254** | **DEQ R**: 3 Bänder × 11 Bytes | |
| | Band n (Basis + 11n): `+0` M-Gain, `+1` Threshold, `+2` Ratio, `+3/4` Attack, `+5/6` Release, `+7` Filtertyp, `+8/9` Frequenz, `+10` Bandbreite | |
| 255–261 | ⚠️ unbekannt | – |
| **262–267** | **WIDTH**: Asymmetrie, Breite, Rotation, Bass Trim, Frequenz, Shuffle (je 1 Byte) ⚠️ Kodierung der Asymmetrie (0–180) in einem 7-Bit-Byte am Gerät prüfen | Form_WIDTH 0x6CA120 |
| 268–274 | ⚠️ unbekannt | – |
| **275–283** | **DYN L**: Modus, M-Gain, Threshold, Ratio, Attack (2), Release (2), Knee | Form_DYN2 0x6ED390 |
| **284–292** | **DYN R** (gleicher Aufbau) | |
| **293–298** | **Limiter L**: Hold (2), Threshold (2), Release (2) | |
| **299–304** | **Limiter R** | |
| 305–308 | ⚠️ unbekannt | – |
| **309–326** | **I/O = 309 + Offset aus Tabelle Modul 5** (Eingang 310 … Dither 317, Delay-Pfad 318, Einheit 319, Delay L 320/321, Delay R 322/323, Temperatur 324/325) | Form_IO, Form_DELAY, Form_RTA |
| 327–332 | ⚠️ unbekannt (Rauschpegel 326/327?) | – |
| **333–337** | **FBD**: Max. Tiefe, Empfindlichkeit, Threshold, aktiv L, aktiv R | Form_FBD |
| 338–342 | ⚠️ unbekannt | – |
| **343–354** | **Bypass**, je Modul verschränkt: L = 343 + 2k, R = 344 + 2k (k = GEQ, PEQ, DEQ, WIDTH, DYN, LIMIT) ⚠️ Reihenfolge prüfen | Form_Bypass, 0x6A1370 |
| 355–358 | ⚠️ unbekannt | – |
| **359** | **Kanalmodus: 00 = Dual Mono, 01 = Stereo Link** | 0x69F1A6 |
| **360–375** | **Preset-Titel**, 16 ASCII-Zeichen | Form_MEM |
| 376 | ⚠️ vermutlich Schreibschutz-Flag | Form_MEM |
| 377 | `F7` | – |

## 5. Wertetabellen

Alle Tabellen stehen maschinenlesbar in `DEQ2496-tables.json`, extrahiert aus den ComboBox-Listen des Binarys:

| Schlüssel | Einträge | Inhalt / Formel |
|---|---|---|
| `freq_hz` | 601 | 20 Hz … 20 kHz, ≈ 20·2^(n/60). Das Gerät rundet auf feste Werte, deshalb immer die Tabelle verwenden |
| `peq_bw` | 31 | 25 Bandbreiten + 6 Filtertypen (Index = Wert) |
| `peq_bw_oct` | 25 | Bandbreite in Oktaven (für REW-Import) |
| `deq_bw` | 20 | 1/10 … 10 Oktaven |
| `attack_ms` | 201 | 0 … 200 ms ≈ 1,02687^n − 1 |
| `release_ms` | 256 | 20 … 4000 ms = 20 · 200^(n/255) |
| `hold_ms` | 201 | 0 … 1000 ms |
| `deq_ratio` / `dyn_ratio` | 11 / 16 | Ratio-Bezeichnungen |
| `geq_freq_hz` | 31 | ISO-Terzmitten |
| `rta_freq_hz` | 61 | RTA-Bänder, 1/6 Oktave |

## 6. Firmware-Eigenheiten (Firmware 2.5, laut BigD) 🔍

1. **Stereo Link + PEQ-Filter > 5:** Die Frequenz lässt sich weder per SysEx noch per NRPN setzen.
   **Workaround:** Edit-Buffer lesen (`60 00`), die Bytes im Preset-Block ändern und mit `20 00 …` zurückschreiben.
2. **Stereo Link + DEQ #3:** Attack, Release und Frequenz lassen sich nicht per SysEx setzen. Gleicher Workaround. DEQ2496-Control patcht dafür die Bytes 214–220 (0x6F5D30).
3. **PEQ im Modus SNGL/AUTO:** Das Gerät setzt BW und Gain beim Aus-/Einschalten oder Preset-Wechsel auf die Standardwerte zurück. Dauerhaft bleiben die Werte nur, wenn sie in einem Preset gespeichert sind.
4. **Identify:** Bei MIDI-Kanal > 16 reagiert das Gerät nur noch auf Device-ID 1. [BCTL]
5. **Screenshot:** Es fehlen die letzten 7 Bytes. [BCTL]
6. Änderungen am Gerät selbst werden **nicht** automatisch gesendet. Zum Abgleich den Edit-Buffer neu lesen. Alternativ für Live-Werte `9/127` (RTA) und `12/127` (Meter) einschalten.

## 7. Offene Punkte (nur mit Hardware klärbar)

- Unbekannte Preset-Bereiche (siehe ⚠️ in Abschnitt 4)
- Kodierung der Width-Asymmetrie im Preset
- Reihenfolge der Bypass-Bytes 343–354
- Format der RTA- und Meter-Datenströme nach Aktivierung von `9/127` bzw. `12/127`
