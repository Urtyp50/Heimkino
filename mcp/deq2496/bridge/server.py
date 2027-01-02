#!/usr/bin/env python3
"""Local MIDI bridge for the DEQ2496 analysis.

Chrome page (bridge.html) holds the Web MIDI connection. This server queues
outgoing SysEx and collects incoming MIDI so command-line tools can talk to the
device through Chrome. Listens on 127.0.0.1 only. Requests from other web sites
(foreign Host, Origin or Sec-Fetch-Site) are rejected, so no page can send SysEx.

  POST /send   body: hex bytes, query ?wait=seconds -> returns received hex lines
  GET  /next   (page) -> next hex message to send, or empty
  POST /reply  (page) body: hex bytes received from MIDI input
  GET  /status -> page heartbeat and port names
"""
import http.server, threading, time, os, json, math, re, urllib.parse

ROOT = os.path.dirname(os.path.abspath(__file__))
lock = threading.Condition()
outq, inq = [], []
status = {"last_seen": 0, "ports": ""}
PORT = 8766
MAX_BODY = 65536    # a preset is 378 bytes (about 1.1 kB as hex)
MAX_QUEUE = 256
MAX_WAIT = 30.0
HEX = re.compile(r"[0-9A-Fa-f]{2}(\s+[0-9A-Fa-f]{2})*")


class Refused(Exception):
    def __init__(self, code, text):
        super().__init__(text)
        self.code = code


class H(http.server.SimpleHTTPRequestHandler):
    timeout = 60  # drop clients that connect and send nothing

    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="text/plain"):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(b)

    def _body(self):
        try:
            n = int(self.headers.get("Content-Length", 0))
        except ValueError:
            n = -1
        if n < 0:
            raise Refused(400, "bad Content-Length")
        if n > MAX_BODY:
            raise Refused(413, "too large")
        try:
            return self.rfile.read(n).decode().strip()
        except UnicodeDecodeError:
            raise Refused(400, "not text")

    def _check_origin(self):
        """Only the bridge page itself and local tools, never another web site (CSRF, DNS rebinding)."""
        port = self.server.server_address[1]
        hosts = ("127.0.0.1:%d" % port, "localhost:%d" % port)
        origin = self.headers.get("Origin")
        if (self.headers.get("Host") or "").lower() not in hosts:
            raise Refused(403, "foreign host")
        if origin is not None and origin.lower() not in ["http://" + h for h in hosts]:
            raise Refused(403, "foreign origin")
        if self.headers.get("Sec-Fetch-Site", "none") not in ("none", "same-origin"):
            raise Refused(403, "foreign site")

    def _guarded(self, fn):
        try:
            self._check_origin()
            fn()
        except Refused as e:
            self.close_connection = True
            self._send(e.code, str(e))

    def do_GET(self):
        self._guarded(self._get)

    def do_HEAD(self):
        self._guarded(super().do_HEAD)

    def do_POST(self):
        self._guarded(self._post)

    def _get(self):
        u = urllib.parse.urlparse(self.path)
        if u.path == "/next":
            # long poll: wait up to 20 s for an outgoing message (not throttled in background tabs)
            end = time.time() + 20
            with lock:
                status["last_seen"] = time.time()
                while not outq and time.time() < end:
                    lock.wait(max(0.0, min(1.0, end - time.time())))
                    status["last_seen"] = time.time()
                msg = outq.pop(0) if outq else ""
            return self._send(200, msg)
        if u.path == "/status":
            with lock:
                return self._send(200, json.dumps({"page_age_s": round(time.time() - status["last_seen"], 1) if status["last_seen"] else None, "ports": status["ports"]}), "application/json")
        return super().do_GET()

    def _post(self):
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == "/reply":
            body = self._body()
            with lock:
                inq.append(body)
                del inq[:-MAX_QUEUE]
                lock.notify_all()
            return self._send(200, "ok")
        if u.path == "/ports":
            body = self._body()[:1000]
            with lock:
                status["ports"] = body
            return self._send(200, "ok")
        if u.path == "/send":
            body = self._body()
            if body and not HEX.fullmatch(body):
                raise Refused(400, "hex bytes expected")
            try:
                wait = float(q.get("wait", ["2"])[0])
            except ValueError:
                wait = math.nan
            if not 0 <= wait <= MAX_WAIT:
                raise Refused(400, "wait must be 0-%d" % MAX_WAIT)
            with lock:
                if len(outq) >= MAX_QUEUE:
                    raise Refused(503, "queue full, is the bridge page open?")
                inq.clear()
                if body:
                    outq.append(body)
                    lock.notify_all()
                end = time.time() + wait
                early = q.get("early", ["0"])[0] == "1"
                while time.time() < end:
                    if early and any(m.rstrip().endswith("F7") for m in inq):
                        break
                    lock.wait(max(0.0, end - time.time()))
                got = list(inq)
                inq.clear()
            return self._send(200, "\n".join(got))
        return self._send(404, "")


if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
