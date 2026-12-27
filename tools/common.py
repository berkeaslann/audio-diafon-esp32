"""Shared settings of the tools: the key comes from firmware/diafon/config.h, the board's address from DIAFON_IP (default diafon.local)."""
import os, re
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IP = os.environ.get("DIAFON_IP", "diafon.local")
RECORDINGS = os.path.join(ROOT, "recordings")


def config(name):
    return re.search(rf'#define {name} "(.*?)"', open(os.path.join(ROOT, "firmware", "diafon", "config.h"), encoding="utf-8").read()).group(1)
