"""Finds which pin of the speaker plug carries the audio. Usage: python find_speaker.py <max seconds> [touches, default 2]
When the wire (GPIO8, 2x22K + 4.7K) touches a pin, the internal pull-up reading drops from 332 mV to ~300 (the speaker is close to GND).
On contact the board presses the talk key and the voltage and swing on that pin are printed for 9 s. Ends after two touches."""
import json, sys, time, urllib.request
from common import IP, config

sys.stdout.reconfigure(encoding="utf-8")
KEY = config("DIAFON_KEY"); RATIO = (22 + 22 + 4.7) / 4.7


def get(path, post=False):
    r = urllib.request.Request(f"http://{IP}{path}", b"" if post else None, {"X-Diafon-Key": KEY} if post else {})
    return urllib.request.urlopen(r, timeout=3).read().decode()


def say(*a): print(time.strftime("%H:%M:%S"), *a, flush=True)


t0 = time.time(); limit = float(sys.argv[1]); target = int(sys.argv[2]) if len(sys.argv) > 2 else 2
idle = []; hits = touches = 0; waiting = False; online = powered = None
while time.time() - t0 < limit and touches < target:
    try: c = json.loads(get("/check?p=8", True)); s = json.loads(get("/state"))
    except Exception:
        if online is not False: say("board off"); online = False
        time.sleep(1); continue
    if online is not True: say("board on, idle reading", c); online = True; idle = []
    if (s["talk"] == 1) != powered: powered = s["talk"] == 1; say("intercom", "on" if powered else "off")
    v = c["pullup"]
    if len(idle) < 4: idle.append(v); continue
    base = sorted(idle)[len(idle) // 2]; contact = v < base - 15 or c["idle"] > 40
    if not contact:
        hits = 0; waiting = False
        if abs(v - base) < 6: idle = (idle + [v])[-9:]
    elif powered and not waiting:
        hits += 1
        if hits >= 2:
            touches += 1; hits = 0; waiting = True; say("CONTACT", touches, "reading", c, "base", base)
            before = [json.loads(get("/state"))["spk"] for _ in range(2) if not time.sleep(0.5)]; say("before the press (last, min, max mV)", before)
            say("pressed:", get("/press?a=talk", True)); start = time.time()
            while time.time() - start < 9:
                time.sleep(0.45); h = json.loads(get("/state"))["spk"]; say("pin", h, "at the speaker ~V", [round(x * RATIO / 1000, 2) for x in h])
    time.sleep(0.3)
say("done, contacts", touches)
