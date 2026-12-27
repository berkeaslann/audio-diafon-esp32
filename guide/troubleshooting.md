**English** | [Türkçe](../rehber/sorun-giderme.md)

# Troubleshooting

Start with `python tools/check.py`. It names most problems by itself.

| Symptom | Cause and fix |
|---|---|
| The server says `"flat" is missing` and does not start | Write your flat code in quotes in `server/data/settings.json` |
| No `ESP32 connected` in the log | `SERVER_URL` in `config.h` must be `http://ip:3000` directly, not the https address. Check that the keys match |
| `diafon.local` does not open | Your network may not carry this name. Find the ESP32's address on your router and pass it as `DIAFON_IP` |
| The buttons read 0 mV | The intercom is not on the wall, or wire 1 (GND) is broken |
| The `8 speaker` line reads around 590 mV | The speaker's white plug is not in |
| The ESP32 does not start on the 24 V supply | Measure in order: is the fuse in, does the diode's stripe face the converter, is there 5 V at the converter's output ([chapter 9](9-permanent-power.md)) |
| The bell rings but there is no notification | Look at the message on the line with `logAllMessages` ([chapter 5](5-first-test.md)). If there is no message at all, it is the grey wire's solder |
| The intercom howls while you talk from the phone | The 100 Ω in wire 2 is missing or has no contact |
| No sound on the phone, only hiss | The speaker wire may be in line with red, move it in line with blue. Check that the speaker plug is in |
| The other side does not hear you | Wire 6 may be on the microphone's GND point. Measure for the one with 2.4 V |
| The browser does not offer the microphone | The page is not https |
| The door button says "açıldığını göremedim" (I did not see it open) | The button was pressed but no confirmation came from the line. If the door did open it is the grey wire, if it did not it is wire 3 |
| The iPhone gets the notification but no lock screen card | Close the app and open it again. If you tested many times in a row you have hit the iOS limit, wait |
| The same phone gets two notifications | `name` in `recipients` differs from the name in the app |
| The wireless upload says "auth failed" | The `OTA_PASS` on the board is different. Take the intercom off the wall, unplug the ESP32 and upload over USB |

If the board does not start at all: take the intercom off the wall, disconnect the ESP32 from the intercom (and from the `5V` wire if there is one), and only then plug it into a computer over USB.
