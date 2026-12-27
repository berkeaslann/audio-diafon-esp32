**English** | [Türkçe](../rehber/3-kart-yazilimi.md)

# 3. Firmware

**Do this before soldering.** The ESP32 is not connected to the intercom yet, so plugging it into a computer over USB is safe.

## Settings

Open `firmware/diafon/config.h` (created in chapter 2, otherwise copy `config.example.h` to this name):

| Line | What to write |
|---|---|
| `WIFI_SSID`, `WIFI_PASS` | Your home Wi-Fi. The ESP32 only sees 2.4 GHz |
| `OTA_PASS` | Password for wireless uploads. Filled in by `npm run setup` |
| `DIAFON_KEY` | Same as `server/data/key` on the server. Filled in by `npm run setup` |
| `SERVER_URL` | `http://<server ip>:3000/api/diafon/esp` |
| `FLAT`, `PANEL` | Same as `flat` and `panel` in `settings.json` |

## First upload, over USB

**Arduino IDE:** install *esp32 by Espressif Systems* **3.3.5** from the Boards Manager. Choose **ESP32S3 Dev Module** as the board, open `firmware/diafon/diafon.ino` and press Upload. No extra library is needed. If your board has two USB ports, use the one marked **COM** or **UART**.

**Command line:**

```sh
arduino-cli core install esp32:esp32@3.3.5
arduino-cli compile --fqbn esp32:esp32:esp32s3 firmware/diafon
arduino-cli upload --fqbn esp32:esp32:esp32s3 -p <port> firmware/diafon
```

## Check

`http://diafon.local/state` should show one line of text. If it does not open, find the ESP32's address on your router's page and use it as `DIAFON_IP`.

The server's log should also say `ESP32 connected`. If it does not, check the `SERVER_URL` address and the key.

## Later uploads, over Wi-Fi

Once the ESP32 is wired to the intercom you never need USB again:

```sh
sh tools/upload.sh             # compiles, uploads, shows the state
sh tools/upload.sh compile     # only compiles
```

Set the path of arduino-cli with `ARDUINO_CLI` and the board's address with `DIAFON_IP`. On Windows it runs in Git Bash.

## Safety measures in the firmware

- Pressing a button means pulling the pin to GND for a short time. The rest of the time the pin floats: if the ESP32 loses power, no button stays pressed.
- A separate watchdog releases the button after 3.5 seconds even if the program hangs.
- `/press` only works with the shared key.
- Nothing is ever sent on the grey line, GPIO 7 is only read.

To try the same code without an intercom: `python firmware/test/test_firmware.py` (needs g++ and numpy). It makes 13,511 checks against real recordings of the line (the flat code in the recordings was replaced with `212`).

Next: [Wiring](4-wiring.md)
