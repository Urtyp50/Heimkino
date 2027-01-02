#!/usr/bin/env python3
"""MCP server (stdio) for the Behringer DEQ2496 Ultracurve Pro.

MIDI goes through the local Chrome Web-MIDI bridge in ./bridge (server.py on
127.0.0.1:8766 + bridge.html in Chrome). The server starts the bridge and opens
the Chrome page itself when needed. Standard library only (Python 3.9+).

Protocol notes: DEQ2496-protokoll.md (reverse engineered + confirmed on the
device, firmware 2.5). Every write is read back from the edit buffer and
verified; the tool result says whether the device accepted the value.
"""
import json, math, os, re, subprocess, sys, time, urllib.request, datetime

HERE = os.path.dirname(os.path.abspath(__file__))
BRIDGE = "http://127.0.0.1:8766"
BACKUPS = os.path.join(HERE, "backups")
DEV = 0x00  # SysEx device id = MIDI channel 1
HDR = [0xF0, 0x00, 0x20, 0x32, DEV, 0x12]

# ---------------------------------------------------------------- tables
BW = ["1/60", "2/60", "3/60", "4/60", "5/60", "1/10", "1/9", "1/8", "1/7", "1/6", "1/5", "1/4",
      "1/3", "1/2", "3/4", "1", "3/2", "2", "3", "4", "5", "6", "7", "8", "10",
      "LS6", "LS12", "HS6", "HS12", "LOWCUT", "HIGHCUT"]
PEQ_TYPE = ["off", "parametric", "fbd_auto", "fbd_single", "fbd_lock"]


def bw_octaves(label):
    if "/" in label:
        a, b = label.split("/")
        return float(a) / float(b)
    return float(label)


def freq_from_idx(i):
    return 20.0 * 2 ** (i / 60.0)


def idx_from_freq(f):
    return int(round(60 * math.log2(f / 20.0)))


def gain_db(idx):          # confirmed: smaller value = boost, 0.5 dB steps, 30 = 0 dB
    return (30 - idx) / 2.0


def gain_idx(db):
    return int(round(30 - 2 * db))


# ---------------------------------------------------------------- bridge
def _http(path, data=None, timeout=15):
    req = urllib.request.Request(BRIDGE + path, data=data, method="POST" if data is not None else "GET")
    return urllib.request.urlopen(req, timeout=timeout).read().decode()


def bridge_status():
    try:
        return json.loads(_http("/status", timeout=3))
    except Exception:
        return None


def ensure_bridge():
    st = bridge_status()
    if st is None:
        subprocess.Popen([sys.executable, os.path.join(HERE, "bridge", "server.py")],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        for _ in range(20):
            time.sleep(0.25)
            st = bridge_status()
            if st is not None:
                break
    if st is None:
        raise RuntimeError("MIDI-Bridge (server.py) startet nicht.")
    if st.get("page_age_s") is None or st["page_age_s"] > 5:
        subprocess.call(["open", "-a", "Google Chrome", BRIDGE + "/bridge.html"])
        for _ in range(24):
            time.sleep(0.5)
            st = bridge_status()
            if st and st.get("page_age_s") is not None and st["page_age_s"] < 3:
                break
    if not st or st.get("page_age_s") is None or st["page_age_s"] > 5:
        raise RuntimeError("Chrome-Seite der MIDI-Bridge antwortet nicht (Chrome offen? MIDI-Zugriff erlaubt?).")
    if "mio" not in (st.get("ports") or "").lower():
        raise RuntimeError("MIDI-Interface nicht gefunden. Bridge meldet: %s. Ist das mioXC angesteckt?" % st.get("ports"))
    return st


def xfer(msg, wait=1.5, early=False):
    data = " ".join("%02X" % b for b in msg).encode()
    out = _http("/send?wait=%s&early=%d" % (wait, int(early)), data=data, timeout=wait + 10)
    return [[int(x, 16) for x in l.split()] for l in out.split("\n") if l.strip()]


def read_preset(index=0):
    for _ in range(6):
        for m in xfer(HDR + [0x60, index, 0xF7], 3.0, early=True):
            if len(m) == 378 and m[6] == 0x20 and m[7] == index:
                return m
    raise RuntimeError("Keine Antwort vom DEQ auf Preset-Abfrage %d (SEND SYSEX am Gerät an?)." % index)


def setp(mod, b8, par, vals):
    xfer(HDR + [0x22, mod, b8, par, len(vals)] + list(vals) + [0xF7], 0.4)


def identify():
    for m in xfer(HDR + [0x01, 0xF7], 2.0, early=True):
        if len(m) > 7 and m[6] == 0x02:
            return bytes(x for x in m[7:-1] if 32 <= x < 127).decode().strip()
    return None


# ---------------------------------------------------------------- decode
def name_of(b):
    return bytes(b[0x168:0x178]).decode("latin1").strip()


def link_mode(b):
    return b[0x167] == 1


def peq_list(b, side):
    base = 0x52 if side == "L" else 0x84
    out = []
    for n in range(10):
        bw, fh, fl, g, t = b[base + 5 * n: base + 5 * n + 5]
        fi = (fh << 7) | fl
        out.append({"filter": n + 1, "type": PEQ_TYPE[t] if t < len(PEQ_TYPE) else t,
                    "freq_hz": round(freq_from_idx(fi), 1), "bandwidth": BW[bw] if bw < len(BW) else bw,
                    "gain_db": gain_db(g)})
    return out


def delays(b):
    return {"L_ms": round(((b[0x140] << 7) | b[0x141]) * 0.02, 2),
            "R_ms": round(((b[0x142] << 7) | b[0x143]) * 0.02, 2)}


def summary(b):
    return {"name": name_of(b), "channel_mode": "stereo_link" if link_mode(b) else "dual_mono",
            "delay": delays(b),
            "peq_active": {s: [f for f in peq_list(b, s) if f["type"] != "off"] for s in ("L", "R")}}


def backup_path(name):
    """Resolve a backup file; only files inside BACKUPS are allowed."""
    root = os.path.realpath(BACKUPS)
    p = os.path.realpath(os.path.join(root, str(name)))
    if os.path.dirname(p) != root or not p.endswith(".hex") or not os.path.isfile(p):
        raise ValueError("Keine Sicherung mit diesem Namen in backups/ (siehe deq_list_backups).")
    if os.path.getsize(p) > 10000:
        raise ValueError("Datei ist zu groß für eine Preset-Sicherung.")
    return p


def parse_backup(text):
    try:
        b = [int(x, 16) for x in text.split()]
    except ValueError:
        b = []
    if len(b) != 378 or b[:4] != HDR[:4] or b[5] != HDR[5] or b[6] != 0x20 or b[-1] != 0xF7 or not all(0 <= x < 0x80 for x in b[1:-1]):
        raise ValueError("Keine gültige 378-Byte-Preset-Datei.")
    return b


def save_backup(b, label):
    label = re.sub(r"[^\w.-]", "_", label)  # preset names may contain / and the like
    os.makedirs(BACKUPS, exist_ok=True)
    p = os.path.join(BACKUPS, "%s_%s.hex" % (datetime.datetime.now().strftime("%Y%m%d-%H%M%S"), label))
    open(p, "w").write(" ".join("%02X" % x for x in b))
    return p


# ---------------------------------------------------------------- tools
def t_status(a):
    st = ensure_bridge()
    b = read_preset(0)
    return {"bridge": st, "device": identify(), "edit_buffer": summary(b)}


def t_get_peq(a):
    ensure_bridge()
    b = read_preset(0)
    sides = ["L", "R"] if a.get("side", "both") == "both" else [a["side"]]
    return {"channel_mode": "stereo_link" if link_mode(b) else "dual_mono", **{s: peq_list(b, s) for s in sides}}


def _sides(a, b):
    side = a.get("side", "both")
    if link_mode(b):
        if side != "both":
            raise ValueError("DEQ ist im Stereo-Link-Modus: L und R lassen sich nur gemeinsam ändern (side='both').")
        return [("L", 1)]  # b8=1 writes both sides in link mode
    return [(s, 0) for s in (["L", "R"] if side == "both" else [side])]


def t_set_peq(a):
    ensure_bridge()
    n = int(a["filter"]) - 1
    if not 0 <= n <= 9:
        raise ValueError("filter muss 1–10 sein.")
    typ = a.get("type", "parametric")
    if typ not in ("off", "parametric"):
        raise ValueError("type: 'off' oder 'parametric'.")
    before = read_preset(0)
    plan = _sides(a, before)
    for side, b8 in plan:
        off = 0 if side == "L" else 10
        setp(1, b8, 83 + off + n, [PEQ_TYPE.index(typ)]); time.sleep(0.05)
        if typ == "parametric":
            if "bandwidth" in a:
                bw = str(a["bandwidth"]).upper() if str(a["bandwidth"]).upper() in BW else str(a["bandwidth"])
                if bw not in BW:
                    raise ValueError("bandwidth muss eine von %s sein." % ", ".join(BW))
                setp(1, b8, 3 + off + n, [BW.index(bw)]); time.sleep(0.05)
            if "freq_hz" in a:
                fi = idx_from_freq(float(a["freq_hz"]))
                if not 0 <= fi <= 598:
                    raise ValueError("freq_hz muss 20–20000 Hz sein.")
                setp(1, b8, 23 + 2 * off + 2 * n, [fi >> 7, fi & 127]); time.sleep(0.05)
            g = float(a.get("gain_db", 0.0))
            if not -15 <= g <= 15:
                raise ValueError("gain_db muss −15 … +15 dB sein.")
            setp(1, b8, 63 + off + n, [gain_idx(g)]); time.sleep(0.05)
    after = read_preset(0)
    res = {s: peq_list(after, s)[n] for s in ("L", "R")}
    ok = all(res[s]["type"] == typ for s, _ in plan) and (typ == "off" or all(abs(res[s]["gain_db"] - float(a.get("gain_db", 0))) < 0.3 for s, _ in plan))
    return {"verified": ok, "now": res}


def t_set_delay(a):
    ensure_bridge()
    ms = float(a["ms"])
    if not 0 <= ms <= 300:
        raise ValueError("ms muss 0–300 sein.")
    v = int(round(ms / 0.02))
    before = read_preset(0)
    side = a["side"]
    if link_mode(before) and side != "both":
        raise ValueError("Im Stereo-Link-Modus nur side='both'.")
    par = {"L": [11], "R": [13], "both": [11, 13]}[side]
    for p in par:
        setp(5, 0, p, [v >> 7, v & 127]); time.sleep(0.1)
    d = delays(read_preset(0))
    want = round(v * 0.02, 2)
    ok = all(d[k + "_ms"] == want for k in (["L", "R"] if side == "both" else [side]))
    return {"verified": ok, "delay": d,
            "note": None if ok else "Wert nicht übernommen. Delay links (Parameter 11) ist noch nicht am Gerät bestätigt."}


def t_backup(a):
    ensure_bridge()
    idx = int(a.get("slot", 0))
    b = read_preset(idx)
    return {"saved": save_backup(b, "slot%02d_%s" % (idx, name_of(b).replace(" ", "_") or "noname")), "name": name_of(b)}


def t_read_preset(a):
    ensure_bridge()
    b = read_preset(int(a["slot"]))
    return summary(b)


def t_store_preset(a):
    if a.get("confirm") is not True:
        raise ValueError("Überschreibt einen Speicherplatz: nur mit confirm=true, nachdem der Nutzer zugestimmt hat.")
    slot = int(a["slot"])
    if not 1 <= slot <= 64:
        raise ValueError("slot muss 1–64 sein.")
    ensure_bridge()
    old = read_preset(slot)
    bpath = save_backup(old, "before_store_slot%02d_%s" % (slot, name_of(old).replace(" ", "_")))
    cur = read_preset(0)
    msg = list(cur)
    msg[7] = slot
    nm = str(a.get("name", name_of(cur)))[:16].upper().ljust(16)
    if any(ord(c) > 126 or ord(c) < 32 for c in nm):
        raise ValueError("Name nur ASCII.")
    msg[0x168:0x178] = [ord(c) for c in nm]
    assert len(msg) == 378 and all(x < 0x80 for x in msg[1:-1])
    xfer(msg, 1.0)
    time.sleep(1.0)
    chk = read_preset(slot)
    diff = [i for i in range(8, 378) if chk[i] != msg[i]]
    return {"verified": not diff, "slot": slot, "name": name_of(chk), "previous_backup": bpath,
            "previous_name": name_of(old), "mismatched_bytes": diff[:20]}


def t_recall_preset(a):
    slot = int(a["slot"])
    if not 0 <= slot <= 64:
        raise ValueError("slot 0–64 (0 = Initial Data).")
    ensure_bridge()
    before = read_preset(0)
    bpath = save_backup(before, "edit_before_recall")
    xfer([0xC0, slot], 0.5)
    time.sleep(1.5)
    after = read_preset(0)
    target = read_preset(slot) if slot else None
    same = target is not None and all(after[i] == target[i] for i in range(8, 0x168))
    return {"edit_buffer_now": summary(after), "matches_slot": same if slot else None, "backup_of_previous_edit_buffer": bpath,
            "note": "Program Change laut Handbuch; Zuordnung Wert→Platz noch nicht am Gerät bestätigt." if slot and not same else None}


def t_restore_backup(a):
    if a.get("confirm") is not True:
        raise ValueError("Überschreibt einen Speicherplatz: nur mit confirm=true.")
    with open(backup_path(a["file"]), encoding="ascii", errors="replace") as f:
        b = parse_backup(f.read())
    slot = int(a["slot"])
    if not 1 <= slot <= 64:
        raise ValueError("slot muss 1–64 sein.")
    ensure_bridge()
    old = read_preset(slot)
    bpath = save_backup(old, "before_restore_slot%02d" % slot)
    msg = list(b); msg[7] = slot
    xfer(msg, 1.0); time.sleep(1.0)
    chk = read_preset(slot)
    diff = [i for i in range(8, 378) if chk[i] != msg[i]]
    return {"verified": not diff, "slot": slot, "name": name_of(chk), "previous_backup": bpath}


def t_list_backups(a):
    os.makedirs(BACKUPS, exist_ok=True)
    return sorted(os.listdir(BACKUPS))


def t_set_raw(a):
    if a.get("confirm") is not True:
        raise ValueError("Rohzugriff nur mit confirm=true.")
    ensure_bridge()
    before = read_preset(0)
    setp(int(a["module"]), int(a["channel_byte"]), int(a["param"]), [int(v) for v in a["values"]])
    time.sleep(0.2)
    after = read_preset(0)
    return {"changed_bytes": [[hex(i), before[i], after[i]] for i in range(8, 378) if before[i] != after[i]]}


SIDE = {"type": "string", "enum": ["L", "R", "both"]}
TOOLS = [
    ("deq_status", "Bridge, Gerät und Zusammenfassung des aktuellen Edit-Puffers (Name, Kanalmodus, Delay, aktive PEQ-Filter).", {}, [], t_status),
    ("deq_get_peq", "Alle 10 PEQ-Filter lesen (Typ, Frequenz, Bandbreite, Gain).", {"side": SIDE}, [], t_get_peq),
    ("deq_set_peq", "PEQ-Filter setzen. In Dual Mono L/R getrennt, im Stereo-Link nur 'both'. Gain −15…+15 dB (0,5-dB-Schritte), Frequenz 20–20000 Hz (1/60-Oktav-Raster), Bandbreite z. B. '1/2', '1/6', '1', 'LS12'. Wird zurückgelesen und geprüft.",
     {"side": SIDE, "filter": {"type": "integer", "minimum": 1, "maximum": 10}, "type": {"type": "string", "enum": ["off", "parametric"]},
      "freq_hz": {"type": "number"}, "bandwidth": {"type": "string", "enum": BW}, "gain_db": {"type": "number"}}, ["side", "filter"], t_set_peq),
    ("deq_set_delay", "Digital-Delay setzen (0–300 ms, 0,02-ms-Schritte). Rechts ist bestätigt, links noch nicht.", {"side": SIDE, "ms": {"type": "number"}}, ["side", "ms"], t_set_delay),
    ("deq_read_preset", "Gespeichertes Preset lesen (1–64; 0 = Edit-Puffer).", {"slot": {"type": "integer", "minimum": 0, "maximum": 64}}, ["slot"], t_read_preset),
    ("deq_backup", "Preset oder Edit-Puffer als Datei sichern (slot 0 = Edit-Puffer).", {"slot": {"type": "integer", "minimum": 0, "maximum": 64}}, [], t_backup),
    ("deq_list_backups", "Gesicherte Preset-Dateien auflisten.", {}, [], t_list_backups),
    ("deq_store_preset", "Aktuellen Edit-Puffer in einen Speicherplatz schreiben. Sichert den alten Inhalt vorher. Nur mit Zustimmung des Nutzers (confirm=true).",
     {"slot": {"type": "integer", "minimum": 1, "maximum": 64}, "name": {"type": "string", "maxLength": 16}, "confirm": {"type": "boolean"}}, ["slot", "confirm"], t_store_preset),
    ("deq_recall_preset", "Preset laden per MIDI Program Change (0 = Initial Data). Sichert vorher den Edit-Puffer.", {"slot": {"type": "integer", "minimum": 0, "maximum": 64}}, ["slot"], t_recall_preset),
    ("deq_restore_backup", "Gesicherte Preset-Datei in einen Speicherplatz schreiben (confirm=true).",
     {"file": {"type": "string"}, "slot": {"type": "integer", "minimum": 1, "maximum": 64}, "confirm": {"type": "boolean"}}, ["file", "slot", "confirm"], t_restore_backup),
    ("deq_set_raw", "Experten: Rohbefehl 22 (Modul, Kanal-Byte, Parameter, Werte) senden und geänderte Preset-Bytes melden. Siehe DEQ2496-protokoll.md. confirm=true nötig.",
     {"module": {"type": "integer"}, "channel_byte": {"type": "integer"}, "param": {"type": "integer"}, "values": {"type": "array", "items": {"type": "integer"}}, "confirm": {"type": "boolean"}},
     ["module", "channel_byte", "param", "values", "confirm"], t_set_raw),
]

INSTRUCTIONS = ("Steuert einen Behringer DEQ2496 über MIDI-SysEx (Chrome-Web-MIDI-Bridge, mioXC). "
                "Vor dem ersten Schreiben deq_status aufrufen. Schreiben ändert sofort das, was die Lautsprecher spielen: "
                "Pegel-Anhebungen vorsichtig und in kleinen Schritten. Speicherplätze nur mit Zustimmung des Nutzers überschreiben.")


def handle(req):
    m, rid = req.get("method"), req.get("id")
    if m == "initialize":
        pv = req.get("params", {}).get("protocolVersion", "2024-11-05")
        return {"protocolVersion": pv, "capabilities": {"tools": {}},
                "serverInfo": {"name": "deq2496", "version": "0.1.0"}, "instructions": INSTRUCTIONS}
    if m == "ping":
        return {}
    if m == "tools/list":
        return {"tools": [{"name": n, "description": d, "inputSchema": {"type": "object", "properties": p, "required": r, "additionalProperties": False}}
                          for n, d, p, r, _ in TOOLS]}
    if m == "tools/call":
        p = req.get("params", {})
        fn = {n: f for n, _, _, _, f in TOOLS}.get(p.get("name"))
        if not fn:
            raise KeyError("unbekanntes Werkzeug %s" % p.get("name"))
        try:
            res = fn(p.get("arguments") or {})
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=1)}]}
        except Exception as e:
            return {"content": [{"type": "text", "text": "Fehler: %s" % e}], "isError": True}
    raise KeyError("method not found: %s" % m)


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except Exception:
            continue
        if "id" not in req:
            continue  # notification
        try:
            out = {"jsonrpc": "2.0", "id": req["id"], "result": handle(req)}
        except Exception as e:
            out = {"jsonrpc": "2.0", "id": req["id"], "error": {"code": -32601 if isinstance(e, KeyError) else -32603, "message": str(e)}}
        sys.stdout.write(json.dumps(out) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
