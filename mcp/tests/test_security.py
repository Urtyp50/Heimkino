"""Security tests without any device:  python3 mcp/tests/test_security.py"""
import glob, http.client, importlib.util, os, socket, threading, unittest
from http.server import ThreadingHTTPServer

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(REPO, path))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


BRIDGES = ["Einmessung/bridge/server.py", "mcp/deq2496/bridge/server.py"]
deq = load("mcp/deq2496/deq2496_mcp.py", "deq")
marantz = load("mcp/marantz/marantz_mcp.py", "marantz")


class Bridge(unittest.TestCase):
    def each(self):
        for i, path in enumerate(BRIDGES):
            b = load(path, "bridge%d" % i)
            srv = ThreadingHTTPServer(("127.0.0.1", 0), b.H)
            threading.Thread(target=srv.serve_forever, daemon=True).start()
            port = srv.server_address[1]

            def req(method, p, body=None, **headers):
                c = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
                c.request(method, p, body, {k.replace("_", "-"): v for k, v in headers.items()})
                r = c.getresponse()
                return r.status, r.read().decode()
            with self.subTest(path):
                yield b, port, req
            srv.shutdown()
            srv.server_close()

    def test_foreign_sites_are_rejected(self):
        for b, port, req in self.each():
            for h in ({"Origin": "https://evil.example"}, {"Origin": "null"}, {"Host": "evil.example:%d" % port},
                      {"Sec_Fetch_Site": "cross-site"}, {"Sec_Fetch_Site": "same-site"}):
                self.assertEqual(req("POST", "/send?wait=0", "F0 7D F7", **h)[0], 403, h)
                self.assertEqual(req("GET", "/next", **h)[0], 403, h)
                self.assertEqual(req("HEAD", "/bridge.html", **h)[0], 403, h)
            self.assertEqual(b.outq, [])

    def test_page_and_tools_still_work(self):
        for b, port, req in self.each():
            page = {"Origin": "http://127.0.0.1:%d" % port, "Sec_Fetch_Site": "same-origin"}
            self.assertEqual(req("GET", "/bridge.html", Sec_Fetch_Site="none")[0], 200)
            self.assertEqual(req("POST", "/ports", "Ausgang: mioXC", **page)[0], 200)
            answer = []
            t = threading.Thread(target=lambda: answer.append(req("POST", "/send?wait=3&early=1", "F0 7D 01 F7")))
            t.start()
            self.assertEqual(req("GET", "/next", Sec_Fetch_Site="same-origin"), (200, "F0 7D 01 F7"))
            self.assertEqual(req("POST", "/reply", "F0 7D 02 F7", **page)[0], 200)
            t.join()
            self.assertEqual(answer, [(200, "F0 7D 02 F7")])
            self.assertIn("mioXC", req("GET", "/status")[1])

    def test_limits(self):
        for b, port, req in self.each():
            self.assertEqual(req("POST", "/send?wait=0", "<script>")[0], 400)
            for w in ("nan", "inf", "-1", "9999", "x"):
                self.assertEqual(req("POST", "/send?wait=" + w, "F0 F7")[0], 400, w)
            for n, code in (("-1", b"400"), ("x", b"400"), ("99999999", b"413")):
                s = socket.create_connection(("127.0.0.1", port), timeout=5)
                s.sendall(("POST /send HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nContent-Length: %s\r\n\r\n" % (port, n)).encode())
                self.assertIn(code, s.recv(100), n)
                s.close()
            b.outq[:] = ["F0 F7"] * b.MAX_QUEUE
            self.assertEqual(req("POST", "/send?wait=0", "F0 F7")[0], 503)

    def test_both_copies_are_identical(self):
        a, b = (open(os.path.join(REPO, p), encoding="utf-8").read() for p in BRIDGES)
        self.assertEqual(a, b)


class Files(unittest.TestCase):
    def test_existing_backups_are_accepted(self):
        files = glob.glob(os.path.join(deq.BACKUPS, "*.hex"))
        self.assertTrue(files)
        for f in files:
            with open(deq.backup_path(os.path.basename(f))) as h:
                self.assertEqual(len(deq.parse_backup(h.read())), 378, f)
            self.assertTrue(deq.backup_path(f))  # absolute path inside backups/, as returned by deq_backup
        for f in glob.glob(os.path.join(marantz.SNAP, "*.json")):
            self.assertTrue(marantz.snapshot_path(os.path.basename(f)))

    def test_other_files_are_rejected(self):
        for bad in ("/etc/passwd", "../deq2496_mcp.py", "../../README.md", "", ".", "x.hex"):
            with self.assertRaises(ValueError, msg=bad):
                deq.backup_path(bad)
            with self.assertRaises(ValueError, msg=bad):
                marantz.snapshot_path(bad)
        for text in ("", "zz", "F0 " * 378):
            with self.assertRaises(ValueError):
                deq.parse_backup(text)


class MarantzCommands(unittest.TestCase):
    def setUp(self):
        self.sent = []
        outer = self

        class Fake:
            def settimeout(self, t): pass
            def sendall(self, d): outer.sent.append(d)
            def recv(self, n): return b""
            def close(self): pass
        self.orig = marantz.socket.create_connection, marantz.guard
        marantz.socket.create_connection = lambda *a, **k: Fake()
        marantz.guard = lambda: None

    def tearDown(self):
        marantz.socket.create_connection, marantz.guard = self.orig

    def test_no_second_command(self):
        for fn, a in ((marantz.t_input, {"source": "CD\rMV80"}), (marantz.t_sound_mode, {"mode": "STEREO\rMV80"}),
                      (marantz.t_raw, {"command": "PW?\rMV80", "confirm": True})):
            with self.assertRaises(ValueError):
                fn(a)
        self.assertEqual(self.sent, [])

    def test_normal_commands(self):
        marantz.talk(["SISAT/CBL", "MSDOLBY DIGITAL", "PSMULTEQ: ?"], wait=0)
        self.assertEqual(self.sent, [b"SISAT/CBL\r", b"MSDOLBY DIGITAL\r", b"PSMULTEQ: ?\r"])


if __name__ == "__main__":
    unittest.main()
