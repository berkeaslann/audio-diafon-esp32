"""Solder and resistor check: asks the running board and prints a result per pin. Presses no key. Usage: python tools/check.py"""
import json, sys, urllib.request
from common import IP, config

sys.stdout.reconfigure(encoding="utf-8")


def get(path, post=False):
    r = urllib.request.Request(f"http://{IP}{path}", b"" if post else None, {"X-Diafon-Key": config("DIAFON_KEY")} if post else {})
    return json.loads(urllib.request.urlopen(r, timeout=5).read())


def show(name, value, good, hint): print(f"{'TAMAM' if good else 'BAK  '}  {name:<22} {value:<28} {'' if good else hint}")


s = get("/state")
powered = s["talk"] and s["key"]
show("diafonun elektriği", "var" if powered else "yok", powered, "Soketi duvara tak. Takılıysa 5 ve 6 numaralı uçların kablosuna bak.")
k = get("/check?p=5", True)   # measured at boot: the board must have started while the intercom had power
for name, v in (("5 konuşma tuşu", k["talk"]), ("6 anahtar tuşu", k["key"])):
    show(name, f"{v[0]} mV", v[0] > 2500, "Boşta ~3000 mV olmalı. Kart diafondan önce açıldıysa kartı yeniden başlat; olmazsa lehime bak.")
for p, name in ((7, "7 gri hat"), (8, "8 hoparlör")):
    c = get(f"/check?p={p}", True)
    show(name, f"pull-up ile {c['pullup']} mV", 200 < c["pullup"] < 400, "~300 mV olmalı. ~3000 ise 4.7K direncin GND ucu kopuk." + (" ~590 ise hoparlörün fişi takılı değil." if p == 8 else ""))
show("sunucuya giden mesaj", f"{s['sent']} gitti, {s['failed']} gitmedi", s["failed"] == 0, "config.h içindeki SERVER_URL adresine ve anahtara bak.")
print(f"Wi-Fi {s['rssi']} dBm, çalışma süresi {s['up'] // 60} dk")
