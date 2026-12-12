#!/bin/zsh
# Startet DEQ2496 Remote: kleiner lokaler Webserver (nur 127.0.0.1) und öffnet die App in Chrome.
# Chrome braucht eine http://127.0.0.1-Adresse, damit Web MIDI mit SysEx erlaubt ist.
cd "$(dirname "$0")/bridge" || exit 1
if ! lsof -nP -iTCP:8766 -sTCP:LISTEN >/dev/null 2>&1; then
  python3 server.py &
  sleep 1
fi
open -a "Google Chrome" "http://127.0.0.1:8766/deq2496-remote.html"
echo "DEQ2496 Remote läuft. Dieses Fenster kann offen bleiben; zum Beenden Ctrl+C."
wait
