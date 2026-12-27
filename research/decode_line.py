"""Decodes the intercom's grey line: 1200 baud, inverted (idle 0 V = 1, ~14 V = 0), 1 start + 8 data bits (LSB first).
Usage: python decode_line.py <recording.bin> [last_n_seconds]"""
import sys
FRAME = 1036; RATE = 40000; BIT = RATE / 1200; THRESHOLD = 40


def load(path, last=None):
    b = open(path, "rb").read(); n = len(b) // FRAME; first = max(0, n - int(last * RATE / 1024)) if last else 0
    return b"".join(b[i * FRAME + 12:(i + 1) * FRAME] for i in range(first, n)), first * 1024 / RATE


def decode(s):
    out = []; i = 0; n = len(s)
    while i < n:
        while i < n and s[i] <= THRESHOLD: i += 1
        if i + 10 * BIT >= n: break
        v = [1 if s[int(i + (k + 0.5) * BIT)] <= THRESHOLD else 0 for k in range(11)]   # 0: start, 1..8: data, 9, 10: stop
        out.append((i / RATE, sum(v[1 + k] << k for k in range(8)), v[0], v[9], v[10])); i = int(i + 9.5 * BIT)
        while i < n and s[i] > THRESHOLD: i += 1
    packets = []
    for r in out:
        if packets and r[0] - packets[-1][-1][0] < 0.03: packets[-1].append(r)
        else: packets.append([r])
    return packets


if __name__ == "__main__":
    s, t0 = load(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else None)
    for p in decode(s):
        good = all(r[2] == 0 and r[3] == 1 for r in p); text = "".join(chr(r[1]) if 32 <= r[1] < 127 else "." for r in p)
        print("%8.2f s  %2d bytes  %s  %s%s" % (t0 + p[0][0], len(p), " ".join("%02X" % r[1] for r in p), text, "" if good else "  (bit errors: " + " ".join("%d%d%d" % r[2:] for r in p) + ")"))
