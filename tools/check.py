"""Solder and resistor check: asks the running board and prints a result per pin. Presses no key. Usage: python tools/check.py [--tr]"""
import json, sys, urllib.request
from common import IP, config

sys.stdout.reconfigure(encoding="utf-8")
TR = "--tr" in sys.argv


def t(english, turkish): return turkish if TR else english


def get(path, post=False):
    r = urllib.request.Request(f"http://{IP}{path}", b"" if post else None, {"X-Diafon-Key": config("DIAFON_KEY")} if post else {})
    return json.loads(urllib.request.urlopen(r, timeout=5).read())


def show(name, value, good, hint): print(f"{t('OK', 'TAMAM') if good else t('CHECK', 'BAK'):<5}  {name:<22} {value:<28} {'' if good else hint}")


s = get("/state")
powered = s["talk"] and s["key"]
show(t("intercom power", "diafonun elektriği"), t("on", "var") if powered else t("off", "yok"), powered,
     t("Plug the intercom into the wall socket. If it is, check the wires on pins 5 and 6.", "Soketi duvara tak. Takılıysa 5 ve 6 numaralı uçların kablosuna bak."))
k = get("/check?p=5", True)   # measured at boot: the board must have started while the intercom had power
for name, v in ((t("5 talk button", "5 konuşma tuşu"), k["talk"]), (t("6 key button", "6 anahtar tuşu"), k["key"])):
    show(name, f"{v[0]} mV", v[0] > 2500,
         t("Should be ~3000 mV when idle. If the board started before the intercom, restart the board; otherwise check the solder.",
           "Boşta ~3000 mV olmalı. Kart diafondan önce açıldıysa kartı yeniden başlat; olmazsa lehime bak."))
for p, name in ((7, t("7 grey line", "7 gri hat")), (8, t("8 speaker", "8 hoparlör"))):
    c = get(f"/check?p={p}", True)
    hint = t("Should be ~300 mV. ~3000 means the GND end of the 4.7K is broken.", "~300 mV olmalı. ~3000 ise 4.7K direncin GND ucu kopuk.")
    if p == 8: hint += t(" ~590 means the speaker plug is not in.", " ~590 ise hoparlörün fişi takılı değil.")
    show(name, t(f"{c['pullup']} mV with pull-up", f"pull-up ile {c['pullup']} mV"), 200 < c["pullup"] < 400, hint)
show(t("messages to the server", "sunucuya giden mesaj"), t(f"{s['sent']} sent, {s['failed']} failed", f"{s['sent']} gitti, {s['failed']} gitmedi"), s["failed"] == 0,
     t("Check the SERVER_URL address and the key in config.h.", "config.h içindeki SERVER_URL adresine ve anahtara bak."))
print(t(f"Wi-Fi {s['rssi']} dBm, up {s['up'] // 60} min", f"Wi-Fi {s['rssi']} dBm, çalışma süresi {s['up'] // 60} dk"))
