"""Finds the microphone pin. The board must run research/probe. Usage: python find_mic.py <max seconds>
When the wire on GPIO9 (100K) touches a point: 'idle' = voltage of that point, 'pullup' = how close it is to GND (3134 in the air),
'swing' = peak to peak mV in 51 ms pieces. Ends by itself once both the live point and the GND point were seen and the wire
has been in the air for 12 s. Raw samples: recordings/mic-*.npy (20 kHz, 8 bit)."""
import json, os, socket, sys, threading, time, urllib.request
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from common import IP, RECORDINGS, config

sys.stdout.reconfigure(encoding="utf-8")
KEY = config("DIAFON_KEY"); os.makedirs(RECORDINGS, exist_ok=True); limit = float(sys.argv[1]); FRAME = 1036; LSB = 3134 / 255
raw = []; frames = []; lock = threading.Lock(); stopped = False


def read_stream():
    while not stopped:
        try:
            k = socket.create_connection((IP, 3333), 4); k.settimeout(4); b = b""
            while not stopped:
                d = k.recv(65536)
                if not d: break
                b += d
                while len(b) >= FRAME:
                    if b[:3] != b"DFN": i = b.find(b"DFN", 1); b = b[i:] if i > 0 else b""; continue
                    if b[3:4] == b"9":
                        with lock: frames.append((time.time(), np.frombuffer(b[12:FRAME], np.uint8).astype(float)))
                    b = b[FRAME:]
        except OSError: time.sleep(0.5)


def check():
    r = urllib.request.Request(f"http://{IP}/check?p=9", b"", {"X-Diafon-Key": KEY}); return json.loads(urllib.request.urlopen(r, timeout=3).read())


threading.Thread(target=read_stream, daemon=True).start(); t0 = in_air_since = time.time(); touches = []; touching = ready = False; seen = set()
print("time idle pullup swing(mean mV, peak mV)", flush=True)
while time.time() - t0 < limit:
    try: c = check()
    except Exception as e: print(time.strftime("%H:%M:%S"), "no board", type(e).__name__, flush=True); time.sleep(1); continue
    after = time.time() + 0.25; time.sleep(1.1)
    with lock: s = [x for t, x in frames if t > after]; frames.clear()
    raw.extend(s); s = [x * LSB for x in s if abs(x.mean() * LSB - c["idle"]) < 120]          # pieces where contact was lost do not count
    swing = [round(float(np.percentile([x.max() - x.min() for x in s], y))) for y in (50, 95)] if s else [-1, -1]
    contact = c["pullup"] < 3050 or c["idle"] > 300
    try: powered = json.loads(urllib.request.urlopen(f"http://{IP}/state", timeout=3).read())["talk"] == 1   # does the intercom have power
    except Exception: powered = False
    if not contact: ready = True
    print(time.strftime("%H:%M:%S"), c["idle"], c["pullup"], swing, "CONTACT" if contact else "", "" if powered else "(intercom off)", flush=True)
    if contact and ready and powered:
        if not touching: touches.append(0); touching = True
        touches[-1] += 1; in_air_since = time.time(); seen.add("live" if c["idle"] > 300 else "gnd")
    else:
        touching = False
        if sum(touches) >= 10 and len(seen) == 2 and time.time() - in_air_since > 12: break
stopped = True
if raw: np.save(os.path.join(RECORDINGS, time.strftime("mic-%Y%m%d-%H%M%S.npy")), np.concatenate(raw).astype(np.uint8))
print("contacts (number of readings):", touches, flush=True)
