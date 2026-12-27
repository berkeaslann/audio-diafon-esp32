"""Records the intercom's grey line. Usage: python record_line.py <seconds>
../recordings/<time>.bin: raw frames (DFN1, u32 sequence, u32 ms, 1024 samples; 40 kHz, 8 bit), <time>.csv: list of activity."""
import os, socket, struct, sys, time
HOST = (os.environ.get("DIAFON_IP", "diafon.local"), 3333); seconds = float(sys.argv[1]); FRAME = 1036; LSB = 3.1 / 256 * (22 + 22 + 4.7) / 4.7
folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "recordings"); os.makedirs(folder, exist_ok=True)
name = os.path.join(folder, time.strftime("%Y%m%d-%H%M%S"))
end = time.time() + seconds; total = lost = quiet = 0; base = previous_mean = None; active = False
with open(name + ".bin", "wb") as f, open(name + ".csv", "w", encoding="utf-8") as c:
    def say(*a):
        s = time.strftime("%H:%M:%S ") + " ".join(str(x) for x in a); print(s, flush=True); c.write(s + "\n"); c.flush()
    say("started", name)
    while time.time() < end:
        try:
            k = socket.create_connection(HOST, 4); k.settimeout(4); b = b""; previous = None; say("connected")
            while time.time() < end:
                d = k.recv(65536)
                if not d: raise OSError("closed")
                b += d
                while len(b) >= FRAME:
                    if b[:4] != b"DFN1":
                        i = b.find(b"DFN1", 1); b = b[i:] if i > 0 else b""; say("out of step"); continue
                    r, b = b[:FRAME], b[FRAME:]; f.write(r); q = struct.unpack("<I", r[4:8])[0]; s = r[12:]
                    if previous is not None and q != previous + 1: lost += q - previous - 1; say("lost frames", q - previous - 1)
                    previous = q; total += 1; low, high = min(s), max(s); mean = sum(s) / len(s)
                    if base is None: base = mean; say("base V", round(mean * LSB, 2))
                    moving = high - low > 8 or (previous_mean is not None and abs(mean - previous_mean) > 3); previous_mean = mean
                    if not active:
                        if moving or abs(mean - base) > 6: active = True; quiet = 0; say("ACTIVE frame", total, "min V", round(low * LSB, 1), "max V", round(high * LSB, 1))
                        else: base = base * 0.995 + mean * 0.005
                    elif moving: quiet = 0
                    else:
                        quiet += 1
                        if quiet > 40: active = False; base = mean; say("quiet frame", total, "base V", round(mean * LSB, 1))
            k.close()
        except OSError as e: say("connection lost:", e); time.sleep(1)
    say("done, frames", total, "lost", lost, "expected", round(seconds * 40000 / 1024))
