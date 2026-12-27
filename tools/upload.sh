#!/bin/sh
# Compiles the firmware and uploads it over Wi-Fi. The first upload goes over USB (rehber/3-kart-yazilimi.md).
#   sh tools/upload.sh [compile]     (compile: only compiles, does not touch the board)
# ARDUINO_CLI: path of arduino-cli, DIAFON_IP: the board's address (default diafon.local)
set -e
cd "$(dirname "$0")/.."
A=${ARDUINO_CLI:-arduino-cli}; IP=${DIAFON_IP:-diafon.local}; OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
"$A" compile --fqbn esp32:esp32:esp32s3 --build-path "$OUT" firmware/diafon
[ "$1" = compile ] && exit 0
K="$("$A" config get directories.data | tr '\\' '/')/packages/esp32/hardware/esp32"
case $(uname) in
  MINGW*|MSYS*) set -- "$(find "$K" -name espota.exe | sort | tail -1)";;
  *) set -- python3 "$(find "$K" -name espota.py | sort | tail -1)";;
esac
"$@" -i "$IP" -p 3232 -a "$(sed -n 's/^#define OTA_PASS "\(.*\)".*/\1/p' firmware/diafon/config.h)" -f "$OUT/diafon.ino.bin"
sleep 5; curl -s -m 5 "http://$IP/state"; echo
