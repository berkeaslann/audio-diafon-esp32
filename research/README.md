**English** | [Türkçe](README.tr.md)

# Research tools

Not needed for everyday use. They help with another Audio model, or when you work without a multimeter. Each sketch folder needs a copy of `firmware/diafon/config.h`. When you are done, upload the `firmware/diafon` firmware again.

> `key-test` and `line-capture` **do not ask for a key** before pressing a button: anyone on your network can open the door. Run them only while testing.

| Firmware | What for | Tool that goes with it |
|---|---|---|
| `key-test` | First test: are the two button wires right, press from your phone and see | `http://diafon-test.local` |
| `line-capture` | Recording the grey line raw (40 kHz), to work out a protocol you do not know | `record_line.py`, `decode_line.py` |
| `probe` | Finding the microphone and speaker points, reading all three lines at once | `find_mic.py` |

`tools/find_speaker.py` (finds the speaker point that carries sound) works with the main firmware too.

## Finding the microphone point without a multimeter

1. Upload the `probe` firmware. Wires 1, 2 and 3 are soldered, wire 6 is plugged into the ESP32 only, with its other end free. Tape the end of wire 5.
2. Connect the ESP32 to a power bank and put the intercom on the wall.
3. Run `python research/find_mic.py 600`.
4. Touch the two points with the bare end of wire 6, 10 seconds each. Do not slide the end while there is power.
5. The point where the `idle` column is about **2400** is the signal, the other one shows 0. To be sure, blow into the intercom's microphone hole while you are on the 2400 point: the last column grows.
6. Take the intercom off the wall and solder to the point that showed 2400.

## Recording the line raw

```sh
python research/record_line.py 600                       # 10 minutes, into the recordings/ folder
python research/decode_line.py recordings/<file>.bin     # prints 1200 baud messages
```
