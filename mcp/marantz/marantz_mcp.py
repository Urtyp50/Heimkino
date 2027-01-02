#!/usr/bin/env python3
"""MCP server (stdio) for Denon/Marantz AV receivers over the telnet control port (23).

Built and tested for a Marantz SR7012 (2016, HEOS). Standard library only (Python 3.9+).
Every write is read back and verified. The receiver ignores many commands while
its on-screen setup menu is open; the tools report that.

Host: env MARANTZ_HOST (default 192.168.1.135).
"""
import json, os, re, socket, sys, time, datetime

HOST = os.environ.get("MARANTZ_HOST", "192.168.1.135")
PORT = 23
HERE = os.path.dirname(os.path.abspath(__file__))
SNAP = os.path.join(HERE, "snapshots")

LEVEL_CH = ["FL", "FR", "C", "SL", "SR", "SBL", "SBR", "SB", "FHL", "FHR", "TFL", "TFR", "TML", "TMR",
            "FDL", "FDR", "SDL", "SDR", "FWL", "FWR", "TRL", "TRR", "RHL", "RHR", "BDL", "BDR", "SHL", "SHR", "TS", "SW", "SW2"]
XOVER_SP = ["FRO", "CEN", "SUA", "SBK", "FRH", "TFR", "TPM", "FRD", "SUD", "TPR", "RHE", "BKD", "SHE", "TPS", "ALL"]
XOVER_HZ = [40, 60, 80, 90, 100, 110, 120, 150, 200, 250]
LFL_HZ = [80, 90, 100, 110, 120, 150, 200, 250]
SOURCES = ["PHONO", "CD", "DVD", "BD", "TV", "SAT/CBL", "MPLAY", "GAME", "TUNER", "AUX1", "AUX2", "NET", "BT", "USB/IPOD", "HEOS"]


# ---------------------------------------------------------------- telnet
def talk(cmds, wait=0.6):
    for c in cmds:  # one command per line: control characters would smuggle in further commands
        if not re.fullmatch(r"[ -~]{1,64}", c):
            raise ValueError("Ungültiger Befehl: nur druckbare ASCII-Zeichen, höchstens 64.")
    s = socket.create_connection((HOST, PORT), timeout=4)
    s.settimeout(0.25)
    out = b""
    try:
        for c in cmds:
            s.sendall((c + "\r").encode())
            end = time.time() + wait
            while time.time() < end:
                try:
                    d = s.recv(8192)
                    if not d:
                        break
                    out += d
                except socket.timeout:
                    pass
    finally:
        s.close()
    lines = []
    for l in out.decode("latin1").split("\r"):
        l = l.strip()
        if l and l not in lines:
            lines.append(l)
    return lines


def q(prefixes, cmds):
    lines = talk(cmds)
    return [l for l in lines if l.startswith(tuple(prefixes))]


def menu_open():
    r = q(["MNMEN"], ["MNMEN?"])
    return bool(r) and r[-1].endswith("ON")


def lvl_db(v):  # '50' = 0 dB, '445' = -5.5 dB
    return (int(v[:2]) + (0.5 if len(v) == 3 else 0)) - 50


def db_lvl(db):
    v = 50 + db
    if not -12 <= db <= 12 or abs(v * 2 - round(v * 2)) > 1e-6:
        raise ValueError("Pegel −12 … +12 dB in 0,5-dB-Schritten.")
    whole = int(v)
    return "%02d" % whole + ("5" if v - whole else "")


def mv_db(v):  # 'MV40' -> -40 dB, 'MV405' -> -39.5 dB (0 dB = 80)
    n = int(v[:2]) + (0.5 if len(v) == 3 else 0)
    return n - 80


def db_mv(db):
    n = db + 80
    whole = int(n)
    return "%02d" % whole + ("5" if n - whole else "")


# ---------------------------------------------------------------- readers
def status():
    r = talk(["PW?", "ZM?", "MU?", "SI?", "MV?", "MS?", "SSINFAISSIG ?", "SSINFAISFSV ?", "PSMULTEQ: ?", "PSDYNEQ ?", "PSDYNVOL ?",
              "PSSWR ?", "SSSWM ?", "PSLFE ?", "MNMEN?"])
    d = {}
    for l in r:
        if l.startswith("MVMAX"):
            d["volume_max_db"] = mv_db(l[6:].strip())
        elif l.startswith("MV"):
            d["volume_db"] = mv_db(l[2:])
            d["volume_display"] = int(l[2:4]) + (0.5 if len(l) == 5 else 0)
        elif l.startswith("PW"):
            d["power"] = l[2:]
        elif l.startswith("ZM"):
            d["main_zone"] = l[2:]
        elif l.startswith("MU"):
            d["mute"] = l[2:]
        elif l.startswith("SI"):
            d["input"] = l[2:]
        elif l.startswith("MS"):
            d["sound_mode"] = l[2:]
        elif l.startswith("SSINFAISSIG"):
            d["input_signal_code"] = l.split()[-1]
        elif l.startswith("SSINFAISFSV"):
            d["input_sample_rate"] = l.split()[-1]
        elif l.startswith("PSMULTEQ"):
            d["audyssey_multeq"] = l.split(":")[-1]
        elif l.startswith("PSDYNEQ"):
            d["dynamic_eq"] = l.split()[-1]
        elif l.startswith("PSDYNVOL"):
            d["dynamic_volume"] = l.split()[-1]
        elif l.startswith("PSSWR"):
            d["subwoofer"] = l.split()[-1]
        elif l.startswith("SSSWM") and "sub_mode" not in d:
            d["sub_mode"] = l[6:]
        elif l.startswith("PSLFE"):
            d["lfe_level_db"] = -int(l.split()[-1])
        elif l.startswith("MNMEN"):
            d["setup_menu_open"] = l.endswith("ON")
    return d


def speakers():
    r = talk(["SSSPC ?", "SSCFR ?", "SSLFL ?", "SSLEV ?", "SSSWM ?"], wait=0.8)
    cfg, xo, lev = {}, {}, {}
    lfl = None
    for l in r:
        if l.startswith("SSSPC"):
            k, v = l[5:8], l[9:]
            cfg[k] = v if k not in cfg else cfg[k] + "/" + v
        elif l.startswith("SSCFR") and len(l) > 9 and l[5:8] in XOVER_SP:
            xo[l[5:8]] = int(l[9:])
        elif l.startswith("SSCFR") and not l.endswith("END"):
            xo["mode"] = {"IDV": "individual"}.get(l[6:], l[6:])
        elif l.startswith("SSLFL"):
            lfl = int(l.split()[-1])
        elif l.startswith("SSLEV") and not l.startswith("SSLEV END"):
            ch, v = l[5:].split()
            lev[ch] = lvl_db(v)
    return {"config": cfg, "crossover_hz": xo, "lfe_lowpass_hz": lfl,
            "levels_db": {k: v for k, v in lev.items() if v != 0 or k in ("FL", "FR", "C", "SL", "SR", "SW", "SW2")},
            "note": "Entfernungen sind über das Netzwerk nicht lesbar."}


def temp_levels():
    r = q(["CV"], ["CV?"])
    return {l[2:].split()[0]: lvl_db(l.split()[-1]) for l in r if l != "CVEND" and len(l.split()) == 2}


def snapshot(label):
    os.makedirs(SNAP, exist_ok=True)
    data = {"time": datetime.datetime.now().isoformat(timespec="seconds"), "status": status(), "speakers": speakers(), "temp_levels": temp_levels()}
    p = os.path.join(SNAP, "%s_%s.json" % (datetime.datetime.now().strftime("%Y%m%d-%H%M%S"), label))
    json.dump(data, open(p, "w"), indent=1, ensure_ascii=False)
    return p


def guard():
    if menu_open():
        raise RuntimeError("Am Marantz ist das Setup-Menü offen – dann ignoriert er Befehle. Bitte Menü schließen.")


# ---------------------------------------------------------------- tools
def t_status(a):
    return status()


def t_speakers(a):
    return speakers()


def t_set_volume(a):
    guard()
    cur = status()
    db = float(a["db"])
    if abs(db * 2 - round(db * 2)) > 1e-6 or not -80 <= db <= 0:
        raise ValueError("db −80 … 0 in 0,5-Schritten (Anzeige 0–80 = db + 80).")
    if db - cur.get("volume_db", -80) > 10 and a.get("confirm") is not True:
        raise ValueError("Mehr als +10 dB lauter auf einmal: nur mit confirm=true.")
    talk(["MV" + db_mv(db)])
    time.sleep(0.4)
    now = status()
    return {"verified": now.get("volume_db") == db, "before_db": cur.get("volume_db"), "now_db": now.get("volume_db")}


def t_power(a):
    cmd = {"on": "PWON", "standby": "PWSTANDBY"}[a["state"]]
    talk([cmd], wait=2.0)
    return {"power": status().get("power")}


def t_mute(a):
    guard()
    talk(["MUON" if a["on"] else "MUOFF"])
    return {"mute": status().get("mute")}


def t_input(a):
    guard()
    src = a["source"].upper()
    if src not in SOURCES:
        raise ValueError("source: " + ", ".join(SOURCES))
    talk(["SI" + src], wait=2.0)
    now = status()
    return {"verified": now.get("input") == src, "input": now.get("input")}


def t_sound_mode(a):
    guard()
    mode = a["mode"].upper()
    if not re.fullmatch(r"[A-Z0-9][A-Z0-9 :+./-]{0,39}", mode):
        raise ValueError("mode: nur Buchstaben, Ziffern, Leerzeichen und : + . / -")
    talk(["MS" + mode], wait=1.5)
    now = status()
    return {"sound_mode": now.get("sound_mode"), "verified": now.get("sound_mode", "").startswith(mode.split()[0])}


def t_set_level(a):
    guard()
    ch = a["channel"].upper()
    if ch not in LEVEL_CH:
        raise ValueError("channel: " + ", ".join(LEVEL_CH))
    v = db_lvl(float(a["db"]))
    if a.get("persistent", True):
        before = speakers()["levels_db"].get(ch)
        talk(["SSLEV%s %s" % (ch, v)])
        time.sleep(0.3)
        r = [l for l in q(["SSLEV" + ch + " "], ["SSLEV ?"]) if l.split()[0] == "SSLEV" + ch]
        now = lvl_db(r[-1].split()[-1]) if r else None
        return {"verified": now == float(a["db"]), "channel": ch, "setup_level_before_db": before, "setup_level_now_db": now}
    before = temp_levels().get(ch)
    talk(["CV%s %s" % (ch, v)])
    time.sleep(0.3)
    now = temp_levels().get(ch)
    return {"verified": now == float(a["db"]), "channel": ch, "temp_level_before_db": before, "temp_level_now_db": now,
            "note": "Vorübergehender Kanalpegel (CV); wird z. B. beim Quellwechsel zurückgesetzt."}


def t_set_crossover(a):
    guard()
    sp = a["speaker"].upper()
    hz = int(a["hz"])
    if sp not in XOVER_SP or hz not in XOVER_HZ:
        raise ValueError("speaker %s, hz %s" % (XOVER_SP, XOVER_HZ))
    talk(["SSCFR%s %03d" % (sp, hz)])
    time.sleep(0.3)
    xo = speakers()["crossover_hz"]
    return {"verified": sp == "ALL" or xo.get(sp) == hz, "crossover_hz": xo}


def t_set_lfe_lowpass(a):
    guard()
    hz = int(a["hz"])
    if hz not in LFL_HZ:
        raise ValueError("hz: %s" % LFL_HZ)
    talk(["SSLFL %03d" % hz])
    time.sleep(0.3)
    now = speakers()["lfe_lowpass_hz"]
    return {"verified": now == hz, "lfe_lowpass_hz": now}


def t_set_processing(a):
    guard()
    cmds = []
    if "multeq" in a:
        cmds.append("PSMULTEQ:" + {"off": "OFF", "reference": "AUDYSSEY", "bypass_lr": "BYP.LR", "flat": "FLAT"}[a["multeq"]])
    if "dynamic_eq" in a:
        cmds.append("PSDYNEQ " + ("ON" if a["dynamic_eq"] else "OFF"))
    if "dynamic_volume" in a:
        cmds.append("PSDYNVOL " + {"off": "OFF", "light": "LIT", "medium": "MED", "heavy": "HEV"}[a["dynamic_volume"]])
    talk(cmds, wait=0.8)
    s = status()
    return {k: s.get(k) for k in ("audyssey_multeq", "dynamic_eq", "dynamic_volume")}


def t_snapshot(a):
    return {"saved": snapshot(re.sub(r"[^\w.-]", "_", a.get("label", "manual"))[:80])}


def t_list_snapshots(a):
    os.makedirs(SNAP, exist_ok=True)
    return sorted(os.listdir(SNAP))


def snapshot_path(name):
    """Resolve a snapshot file; only files inside SNAP are allowed."""
    root = os.path.realpath(SNAP)
    p = os.path.realpath(os.path.join(root, str(name)))
    if os.path.dirname(p) != root or not p.endswith(".json") or not os.path.isfile(p) or os.path.getsize(p) > 1000000:
        raise ValueError("Keine Sicherung mit diesem Namen in snapshots/ (siehe marantz_list_snapshots).")
    return p


def t_restore(a):
    if a.get("confirm") is not True:
        raise ValueError("Stellt Pegel, Trennfrequenzen und LFE-Tiefpass zurück: nur mit confirm=true.")
    guard()
    with open(snapshot_path(a["file"]), encoding="utf-8") as f:
        d = json.load(f)
    if not isinstance(d, dict) or not isinstance(d.get("speakers"), dict):
        raise ValueError("Keine gültige Sicherung.")
    pre = snapshot("before_restore")
    sp = d["speakers"]
    cmds = ["SSLEV%s %s" % (ch, db_lvl(v)) for ch, v in sp["levels_db"].items() if ch in LEVEL_CH]
    cmds += ["SSCFR%s %03d" % (k, v) for k, v in sp["crossover_hz"].items() if k in XOVER_SP and k != "ALL"]
    if sp.get("lfe_lowpass_hz"):
        cmds.append("SSLFL %03d" % sp["lfe_lowpass_hz"])
    talk(cmds, wait=0.4)
    now = speakers()
    diff = {ch: [v, now["levels_db"].get(ch, 0)] for ch, v in sp["levels_db"].items() if now["levels_db"].get(ch, 0) != v}
    diff.update({"xover_" + k: [v, now["crossover_hz"].get(k)] for k, v in sp["crossover_hz"].items() if k in XOVER_SP and now["crossover_hz"].get(k) != v})
    return {"verified": not diff, "mismatches": diff, "backup_before_restore": pre,
            "note": "Lautstärke, Eingang und Entfernungen werden nicht zurückgestellt."}


def t_raw(a):
    if a.get("confirm") is not True:
        raise ValueError("Rohbefehl nur mit confirm=true.")
    return {"reply": talk([a["command"]], wait=float(a.get("wait", 0.8)))}


TOOLS = [
    ("marantz_status", "Zustand: Ein/Aus, Lautstärke (dB, 0 dB = Anzeige 80), Stumm, Eingang, Klangmodus, Eingangssignal, Audyssey/Dynamic EQ/Dynamic Volume, Sub-Modus, ob das Setup-Menü offen ist.", {}, [], t_status),
    ("marantz_speakers", "Lautsprecher-Setup lesen: Konfiguration (Small/Large/2 Subs), Trennfrequenzen, LFE-Tiefpass, Kanalpegel. Entfernungen sind nicht lesbar.", {}, [], t_speakers),
    ("marantz_set_volume", "Hauptlautstärke in dB setzen (−80 … 0; Anzeige = dB + 80). Mehr als +10 dB auf einmal nur mit confirm=true.",
     {"db": {"type": "number"}, "confirm": {"type": "boolean"}}, ["db"], t_set_volume),
    ("marantz_power", "Einschalten oder Standby.", {"state": {"type": "string", "enum": ["on", "standby"]}}, ["state"], t_power),
    ("marantz_mute", "Stummschalten an/aus.", {"on": {"type": "boolean"}}, ["on"], t_mute),
    ("marantz_set_input", "Eingang wählen (z. B. DVD, BD, TV, MPLAY, CD, AUX1, NET).", {"source": {"type": "string", "enum": SOURCES}}, ["source"], t_input),
    ("marantz_set_sound_mode", "Klangmodus (z. B. STEREO, DIRECT, PURE DIRECT, MCH STEREO, AUTO, MOVIE, MUSIC, DOLBY DIGITAL, DTS SURROUND).", {"mode": {"type": "string"}}, ["mode"], t_sound_mode),
    ("marantz_set_level", "Kanalpegel −12 … +12 dB (0,5-dB-Schritte). persistent=true (Standard) ändert den Setup-Pegel, false nur vorübergehend (CV).",
     {"channel": {"type": "string", "enum": LEVEL_CH}, "db": {"type": "number"}, "persistent": {"type": "boolean"}}, ["channel", "db"], t_set_level),
    ("marantz_set_crossover", "Trennfrequenz eines Lautsprechers (FRO = Front, CEN, SUA = Surround, SBK = Surround Back, ALL).",
     {"speaker": {"type": "string", "enum": XOVER_SP}, "hz": {"type": "integer", "enum": XOVER_HZ}}, ["speaker", "hz"], t_set_crossover),
    ("marantz_set_lfe_lowpass", "Tiefpass für den LFE-Kanal.", {"hz": {"type": "integer", "enum": LFL_HZ}}, ["hz"], t_set_lfe_lowpass),
    ("marantz_set_processing", "Audyssey MultEQ, Dynamic EQ und Dynamic Volume schalten.",
     {"multeq": {"type": "string", "enum": ["off", "reference", "bypass_lr", "flat"]}, "dynamic_eq": {"type": "boolean"},
      "dynamic_volume": {"type": "string", "enum": ["off", "light", "medium", "heavy"]}}, [], t_set_processing),
    ("marantz_snapshot", "Alle lesbaren Einstellungen als Datei sichern.", {"label": {"type": "string"}}, [], t_snapshot),
    ("marantz_list_snapshots", "Gesicherte Einstellungen auflisten.", {}, [], t_list_snapshots),
    ("marantz_restore_snapshot", "Pegel, Trennfrequenzen und LFE-Tiefpass aus einer Sicherung zurückstellen (confirm=true). Sichert vorher den aktuellen Stand.",
     {"file": {"type": "string"}, "confirm": {"type": "boolean"}}, ["file", "confirm"], t_restore),
    ("marantz_raw", "Experten: beliebigen Denon/Marantz-Telnet-Befehl senden (z. B. 'PSDELAY ?'). confirm=true nötig.",
     {"command": {"type": "string"}, "wait": {"type": "number"}, "confirm": {"type": "boolean"}}, ["command", "confirm"], t_raw),
]

INSTRUCTIONS = ("Steuert den Marantz SR7012 über Telnet (Port 23). Lautstärke vorsichtig ändern, der Nutzer mag es nicht laut. "
                "Bei offenem Setup-Menü am Gerät werden Befehle ignoriert. Entfernungen sind nicht per Netzwerk lesbar oder setzbar. "
                "Vor größeren Änderungen marantz_snapshot aufrufen.")


def handle(req):
    m = req.get("method")
    if m == "initialize":
        pv = req.get("params", {}).get("protocolVersion", "2024-11-05")
        return {"protocolVersion": pv, "capabilities": {"tools": {}}, "serverInfo": {"name": "marantz", "version": "0.1.0"}, "instructions": INSTRUCTIONS}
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
            return {"content": [{"type": "text", "text": json.dumps(fn(p.get("arguments") or {}), ensure_ascii=False, indent=1)}]}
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
            continue
        try:
            out = {"jsonrpc": "2.0", "id": req["id"], "result": handle(req)}
        except Exception as e:
            out = {"jsonrpc": "2.0", "id": req["id"], "error": {"code": -32601 if isinstance(e, KeyError) else -32603, "message": str(e)}}
        sys.stdout.write(json.dumps(out) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
