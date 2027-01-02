# MCP-Server fürs Heimkino

Drei MCP-Server, über die Claude (oder ein anderer MCP-Client) die Geräte im Heimkino lesen und steuern kann. Alle laufen lokal über stdio.

| Server | Gerät | Technik |
|---|---|---|
| [deq2496](deq2496/) | Behringer DEQ2496 Ultracurve Pro | MIDI-SysEx über eine Web-MIDI-Bridge in Chrome (Interface: iConnectivity mioXC). Python 3.9+, nur Standardbibliothek |
| [marantz](marantz/) | Marantz SR7012 (geht auch mit anderen Denon/Marantz-Receivern) | Telnet-Steuerport 23. Python 3.9+, nur Standardbibliothek |
| [rew](rew/) | Room EQ Wizard | [`rew-mcp`](https://github.com/koltyj/REW-mcp) 2.0.0 von npm (der Fix für `/measurements` aus dem früher genutzten Fork ist enthalten). Spricht mit der REW-API (Port 4735) und speichert Sitzungen in `~/.rew-mcp` |

## Sicherheit

Jeder Schreibbefehl wird vom Gerät zurückgelesen und geprüft. Das Ergebnis meldet, ob der Wert angenommen wurde.

- **DEQ2496:** Ein Schreibbefehl ändert sofort, was die Lautsprecher spielen. Vor Änderungen legt `deq_backup` den Edit-Buffer als `.hex` in `deq2496/backups/` ab.
- **Marantz:** Solange am Gerät das Setup-Menü offen ist, ignoriert der Receiver viele Befehle. `marantz_snapshot` sichert die Einstellungen als JSON in `marantz/snapshots/`.

## Einrichtung

```sh
cd mcp/rew && npm ci
```

Eintrag in der MCP-Konfiguration (bei Claude Code `~/.claude.json` → `mcpServers`). `<repo>` ist der Pfad zu diesem Repo:

```json
{
  "deq2496": {
    "command": "/usr/bin/python3",
    "args": ["-I", "<repo>/mcp/deq2496/deq2496_mcp.py"]
  },
  "marantz": {
    "command": "/usr/bin/python3",
    "args": ["-I", "<repo>/mcp/marantz/marantz_mcp.py"],
    "env": { "MARANTZ_HOST": "192.168.1.135" }
  },
  "rew": {
    "command": "node",
    "args": ["<repo>/mcp/rew/node_modules/rew-mcp/dist/index.js"]
  }
}
```

Voraussetzungen:

- **DEQ2496:** Am Gerät unter UTILITY → MIDI SETUP muss SysEx senden **und** empfangen eingeschaltet sein. Den Bridge-Server (`bridge/server.py`, 127.0.0.1:8766) und die Chrome-Seite startet der MCP-Server bei Bedarf selbst.
- **Marantz:** `MARANTZ_HOST` auf die IP des Receivers setzen. Lautsprecher-Entfernungen lassen sich übers Netzwerk weder lesen noch setzen.
- **REW:** REW mit eingeschalteter API (Port 4735) muss laufen.

## Dateien

- `deq2496/DEQ2496-protokoll.md`: Protokoll-Notizen, am Gerät gemessen (Firmware 2.5). Ergänzt das Referenzprotokoll [DEQ2496-protokoll.md](../DEQ2496-protokoll.md) im Repo-Hauptverzeichnis.
- `deq2496/backups/`: gesicherte Presets, darunter die Einmessung vom 09.12.2026 (`dba_calibrated_2026-12-09.hex`).
- `marantz/snapshots/`: gesicherte Receiver-Einstellungen.
