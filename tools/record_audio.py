"""Records the intercom's speaker audio. Usage: python record_audio.py <seconds> [press]   (press: presses the talk key once after 1 s)
Writes recordings/audio-<time>.wav and prints level and spectrum per 0.5 s. The recording contains voices: do not share it. recordings/ is not in git."""
import os, socket, sys, time, urllib.request, wave
import numpy as np
from common import IP, RECORDINGS, config

KEY = config("DIAFON_KEY"); os.makedirs(RECORDINGS, exist_ok=True)
seconds = float(sys.argv[1]); press = "press" in sys.argv[2:]
s = socket.create_connection((IP, 3334), 4); s.settimeout(4); s.sendall(KEY.encode() + b"\n"); b = b""
while b"\n" not in b: b += s.recv(64)
assert b.startswith(b"OK"), "wrong key"
b = b.split(b"\n", 1)[1]; t0 = time.time()
while time.time() - t0 < seconds:
    b += s.recv(8192)
    if press and time.time() - t0 > 1:
        press = False; r = urllib.request.Request(f"http://{IP}/press?a=talk", b"", {"X-Diafon-Key": KEY})
        print("key:", urllib.request.urlopen(r, timeout=3).read().decode(), "at", round(len(b) / 32000, 2), "s")
s.close(); x = np.frombuffer(b[:len(b) // 2 * 2], "<i2").astype(float); name = os.path.join(RECORDINGS, time.strftime("audio-%Y%m%d-%H%M%S.wav"))
with wave.open(name, "wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(np.array(x, "<i2").tobytes())
print(name, "length", round(len(x) / 16000, 2), "expected", seconds)
for i in range(0, len(x) - 8000 + 1, 8000):
    y = x[i:i + 8000]; f = abs(np.fft.rfft(y * np.hanning(8000))) ** 2; q = np.fft.rfftfreq(8000, 1 / 16000); T = f[q > 20].sum() + 1e-9
    print(f"{i/16000:5.1f} rms {np.sqrt(np.mean(y**2)):7.0f} peak {abs(y).max():6.0f} | <300: {f[(q>20)&(q<300)].sum()/T:.2f} voice 300-3400: {f[(q>=300)&(q<3400)].sum()/T:.2f} above: {f[q>=3400].sum()/T:.2f} strongest {q[f.argmax()]:.0f} Hz")
