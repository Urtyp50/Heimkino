#!/usr/bin/env python3
"""Local MIDI bridge for the DEQ2496 analysis.

Chrome page (bridge.html) holds the Web MIDI connection. This server queues
outgoing SysEx and collects incoming MIDI so command-line tools can talk to the
device through Chrome. Listens on 127.0.0.1 only.

  POST /send   body: hex bytes, query ?wait=seconds -> returns received hex lines
  GET  /next   (page) -> next hex message to send, or empty
  POST /reply  (page) body: hex bytes received from MIDI input
  GET  /status -> page heartbeat and port names
"""
import http.server, threading, time, os, json, urllib.parse

ROOT = os.path.dirname(os.path.abspath(__file__))
lock = threading.Condition()
outq, inq = [], []
status = {"last_seen": 0, "ports": ""}


class H(http.server.SimpleHTTPRequestHandler):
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
        n = int(self.headers.get("Content-Length", 0))
        return self.rfile.read(n).decode().strip()

    def do_GET(self):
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

    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == "/reply":
            body = self._body()
            with lock:
                inq.append(body)
                lock.notify_all()
            return self._send(200, "ok")
        if u.path == "/ports":
            with lock:
                status["ports"] = self._body()
            return self._send(200, "ok")
        if u.path == "/send":
            body = self._body()
            wait = float(q.get("wait", ["2"])[0])
            with lock:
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
    http.server.ThreadingHTTPServer(("127.0.0.1", 8766), H).serve_forever()
