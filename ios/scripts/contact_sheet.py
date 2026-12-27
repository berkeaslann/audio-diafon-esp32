"""Joins screenshots into one sheet: python contact_sheet.py output.jpg a.jpg b.jpg ..."""
import sys
from PIL import Image

HEIGHT, GAP = 720, 12
images = [Image.open(p).convert("RGB") for p in sys.argv[2:]]
images = [i.resize((round(i.width * HEIGHT / i.height), HEIGHT), Image.LANCZOS) for i in images]
sheet = Image.new("RGB", (sum(i.width + GAP for i in images) - GAP, HEIGHT), (128, 128, 128))
x = 0
for i in images:
    sheet.paste(i, (x, 0)); x += i.width + GAP
sheet.save(sys.argv[1], quality=88)
