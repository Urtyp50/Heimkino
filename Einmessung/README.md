# Heimkino-Einmessung

Werkzeuge und Unterlagen für das Einmessen des Kellerkinos (Marantz SR7012, Behringer DEQ2496, Double Bass Array mit 4 Subs, Klipsch RF-7).

## MCP-Server (in `~/.claude.json` eingetragen, laufen in jeder Claude-Sitzung)

| Name | Ort | Zweck |
|---|---|---|
| `rew` | `~/mcp-servers/rew-mcp` | Room EQ Wizard steuern und Messungen auswerten (rew-mcp 1.0.0, npm). REW muss mit aktivierter API laufen (Port 4735). Messung starten braucht REW Pro. |
| `deq2496` | `~/mcp-servers/deq2496-mcp` | DEQ2496 über MIDI (mioXC + Chrome-Web-MIDI-Bridge): PEQ, Delay, Presets, Sicherungen. |
| `marantz` | `~/mcp-servers/marantz-mcp` | Marantz SR7012 über Telnet (192.168.1.135:23): Lautstärke, Eingang, Pegel, Trennfrequenzen, Audyssey, Sicherungen. |

Sicherungen:
- DEQ: `~/mcp-servers/deq2496-mcp/backups` (u. a. DBA-Einmessung vom 09.12.2026, altes Preset „ERTE WAHLL“)
- Marantz: `~/mcp-servers/marantz-mcp/snapshots`

## In diesem Ordner
- `DEQ2496-protokoll.md` – entschlüsseltes MIDI/SysEx-Protokoll des DEQ2496
- `bridge/` – MIDI-Bridge (server.py, bridge.html) und Hilfsskripte
- `captures/` – Preset-Dumps und REW-Messkurven der bisherigen Einmessung
- `deq2496-remote.html`, `DEQ2496 Remote starten.command` – Bedienoberfläche für den DEQ
- `midi-desk.html` – MIDI-Testseite

## Stand (10.12.2026)
- DBA eingemessen (direkt am DEQ): Dual Mono, hinten 14 ms / 180° / ca. 8 dB leiser, PEQ 28,6 / 31 / 75,5 Hz. Gespeichert als DEQ-Preset 1 „CLAUDE“.
- Offen: Loch bei 84 Hz über den Marantz; Audyssey und Dynamic EQ waren am 10.12. wieder an.
- Nächster Schritt: mit dem miniDSP UMIK-1 komplett neu einmessen (Plan Phase 0–7).
