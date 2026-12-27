"""Generates the app icon, the call screen icon and the bell sound. python scripts/make_assets.py"""
import json, math, os, struct, wave
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App")
ASSETS = os.path.join(ROOT, "Assets.xcassets")
SIZE, K = 1024, 3                  # output size, supersampling factor


def color(h, a=255): return (h >> 16 & 255, h >> 8 & 255, h & 255, a)


def gradient(size, top, bottom):
    g = Image.new("RGBA", (1, 256)); p = g.load()
    for y in range(256): p[0, y] = tuple(round(top[i] + (bottom[i] - top[i]) * y / 255) for i in range(4))
    return g.resize(size, Image.BICUBIC)


def arch(d, x0, y0, x1, y1, fill):
    r = (x1 - x0) / 2
    d.pieslice([x0, y0, x1, y0 + 2 * r], 180, 360, fill=fill); d.rectangle([x0, y0 + r, x1, y1], fill=fill)


def mask(size, draw):
    m = Image.new("L", size, 0); draw(ImageDraw.Draw(m)); return m


def icon(bg_top, bg_bottom, variant=None):
    """variant: in the dark and tinted looks iOS supplies the background itself, only the door is drawn on transparency."""
    n = SIZE * K; s = lambda v: v * K
    im = gradient((n, n), color(bg_top), color(bg_bottom)) if variant is None else Image.new("RGBA", (n, n), (0, 0, 0, 0))
    x0, x1, y0, y1 = 300, 724, 196, 836                       # doorway
    # light falling out through the door
    if variant != "tinted":
        glow = Image.new("RGBA", (n, n), color(0xFFD58A, 0)); m = Image.new("L", (n, n), 0)
        ImageDraw.Draw(m).polygon([(s(x0 + 30), s(y1)), (s(x1), s(y1)), (s(x1 + 190), s(1024)), (s(x0 - 70), s(1024))], fill=120)
        m = m.filter(ImageFilter.GaussianBlur(s(16))); glow.putalpha(m); im = Image.alpha_composite(im, glow)
    d = ImageDraw.Draw(im)
    if variant != "tinted": arch(d, s(x0 - 34), s(y0 - 34), s(x1 + 34), s(y1), color(0xE6ECE8))
    inside = gradient((n, n), color(0xFFFFFF if variant == "tinted" else 0xFFEFCB), color(0xD8D8D8 if variant == "tinted" else 0xF5BE66))
    im.paste(inside, (0, 0), mask((n, n), lambda q: arch(q, s(x0), s(y0), s(x1), s(y1), 255)))
    # the leaf ajar: hinge on the left, the free edge comes forward and is therefore taller
    r = (x1 - x0) / 2; leaf = 236; edge = x0 + leaf
    points = []
    for i in range(61):                                         # left part of the arch, squeezed by perspective
        a = math.pi - math.pi * i / 60; x, y = x0 + r + r * math.cos(a), y0 + r - r * math.sin(a); t = (x - x0) / (x1 - x0)
        points.append((x0 + leaf * t, y + (y - (y0 + y1) / 2) * 0.13 * t))
    base = [(edge, y1 + 42), (x0, y1)]
    d.polygon([(s(a), s(b)) for a, b in points + base], fill=color(0x5A5A5A if variant == "tinted" else 0x1F6655))
    d.line([(s(a), s(b)) for a, b in points[-1:] + base[:1]], fill=color(0x8A8A8A if variant == "tinted" else 0x3C9A84), width=s(9))
    d.rounded_rectangle([s(edge - 56), s(500), s(edge - 32), s(628)], s(12), fill=color(0xFFFFFF if variant == "tinted" else 0xE9BE6E))
    return im.resize((SIZE, SIZE), Image.LANCZOS)


def write(path, value):
    with open(path, "w", encoding="utf-8", newline="\n") as f: json.dump(value, f, indent=2, ensure_ascii=False)


info = {"author": "xcode", "version": 1}
write(f"{ASSETS}/Contents.json", {"info": info})
icon(0x1B5A4B, 0x0A2F28).convert("RGB").save(f"{ASSETS}/AppIcon.appiconset/icon.png")
icon(0, 0, "dark").save(f"{ASSETS}/AppIcon.appiconset/dark.png")
g = icon(0, 0, "tinted"); black = Image.new("RGBA", g.size, (0, 0, 0, 255)); Image.alpha_composite(black, g).convert("L").save(f"{ASSETS}/AppIcon.appiconset/tinted.png")
common = {"idiom": "universal", "platform": "ios", "size": "1024x1024"}
write(f"{ASSETS}/AppIcon.appiconset/Contents.json", {"images": [
    {**common, "filename": "icon.png"},
    {**common, "filename": "dark.png", "appearances": [{"appearance": "luminosity", "value": "dark"}]},
    {**common, "filename": "tinted.png", "appearances": [{"appearance": "luminosity", "value": "tinted"}]}], "info": info})
srgb = lambda h: {"color-space": "srgb", "components": {"alpha": "1.000", "red": f"0x{h >> 16 & 255:02X}", "green": f"0x{h >> 8 & 255:02X}", "blue": f"0x{h & 255:02X}"}}
write(f"{ASSETS}/AccentColor.colorset/Contents.json", {"colors": [{"idiom": "universal", "color": srgb(0x1F6655)}, {"idiom": "universal", "color": srgb(0x2C8470), "appearances": [{"appearance": "luminosity", "value": "dark"}]}], "info": info})
# Call screen icon: one color, transparent
a = Image.new("RGBA", (360, 360), (0, 0, 0, 0)); q = ImageDraw.Draw(a); arch(q, 96, 40, 264, 320, (255, 255, 255, 255)); arch(q, 118, 62, 242, 320, (0, 0, 0, 0)); q.polygon([(118, 118), (196, 74), (196, 336), (118, 320)], fill=(255, 255, 255, 255)); a.resize((120, 120), Image.LANCZOS).save(f"{ASSETS}/CallIcon.imageset/call.png")
write(f"{ASSETS}/CallIcon.imageset/Contents.json", {"images": [{"idiom": "universal", "filename": "call.png", "scale": "3x"}], "info": info, "properties": {"template-rendering-intent": "template"}})

# Bell: a soft two-tone door chime, played twice. Peak 0.5 so it does not shout like a whistle.
RATE, sound = 44100, [0.0] * int(44100 * 5.2)
for start, f in [(0, 659.26), (0.62, 523.25), (2.4, 659.26), (3.02, 523.25)]:
    for i in range(int(RATE * 2.1)):
        t = i / RATE; j = int(start * RATE) + i
        if j >= len(sound): break
        attack = min(1, t / 0.006)
        sound[j] += attack * sum(g * math.exp(-t * s) * math.sin(2 * math.pi * f * k * t) for k, g, s in [(1, 1, 2.6), (2, 0.32, 4.2), (3.01, 0.16, 7), (5.4, 0.07, 14)])
peak = max(map(abs, sound)); fade = int(0.3 * RATE)
sound = [x / peak * 0.5 * min(1, (len(sound) - i) / fade) for i, x in enumerate(sound)]
with wave.open(os.path.join(ROOT, "bell.wav"), "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(b"".join(struct.pack("<h", int(x * 32767)) for x in sound))
with wave.open(os.path.join(ROOT, "silent.wav"), "wb") as w:      # no second sound while the card opens
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(bytes(RATE))
print("done")
