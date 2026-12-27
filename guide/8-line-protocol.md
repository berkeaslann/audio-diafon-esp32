**English** | [Türkçe](../rehber/8-hat-protokolu.md)

# 8. Line protocol and interfaces

## Socket

| No | Colour | Purpose |
|---|---|---|
| 1, 2 | red, blue | +24 V |
| 3, 4 | white, green | GND |
| 5, 6 | yellow, pink | audio |
| **7** | **grey** | **data** |
| 8 | black | video |
| 9, 10 | brown, orange | bell button at the flat's own door |

The table comes from the [audio-diafon-hack](https://github.com/safaorhan/audio-diafon-hack) project. We measured pins 1, 2, 4 and 7 ourselves (23.3 V on pin 1), not the others.

## Grey line

- **1200 baud, inverted, 8 bits, plain ASCII.** 0 V when idle (= 1), 9-14 V during data (= 0). One start bit, low bit first, a gap of about two bits between bytes.
- A message starts with `0A` and ends with `0D`.
- Messages sent by **the unit in the flat** carry one more byte after `0D` (`00` or `01`). Those sent by the panel and the security desk do not. This tells for certain who sent a message.
- When the intercom gets power the line stays at 20 V for about 0.2 seconds, that is not data.

### Messages (flat 212)

| Message | Meaning | Sent by |
|---|---|---|
| `2121=11AUDIOAS21` | bell from the street panel | panel |
| `2129002AUDIOAS16` | the security desk is calling | security desk |
| `RS212` | call received | flat |
| `1=12123AUDIOAS23` | talk button (picture and sound turned on) | flat |
| `1=12124AUDIOAS24` | key button (open the door) | flat |
| `C212` | from the flat, while ringing: **answered**. From the flat, while open: **hung up**. From the other side: **closed** | both |

The format as we see it: `to` + `from` + `action` + `AUDIOAS` + `checksum`. The panel is `1=1`, the security desk `900`. This split fits the messages we have, it is not based on the manufacturer's documents.

**Checksum:** subtract 48 from the ASCII value of every character before `AUDIOAS` and add them up. For `2129002`: 2+1+2+9+0+0+2 = 16. The character `=` counts as 13.

**Timing (measured):** the talk button's message comes 0.14 seconds after the press. The key button's comes 0.5 seconds after the button is **released**.

## The board's interface

The `X-Diafon-Key` header must match `DIAFON_KEY`. Everything except `/state` needs the key.

| Request | What it does |
|---|---|
| `POST /press?a=answer` | Answer a ringing call: holds the button until the intercom says "answered" |
| `POST /press?a=talk` | Press the talk button once |
| `POST /press?a=key` | Key button (opens the door while the bell rings) |
| `POST /press?a=both` | Talk, 2.5 seconds, key (opens the door when nothing is ringing) |
| `GET /state` | Voltages, result of the last press, Wi-Fi strength |
| `POST /check?p=5\|7\|8` | Solder and resistor measurement. `tools/check.py` reads this |

The board sends every line message, and a heartbeat every 20 seconds, to the server with `POST /api/diafon/esp`.

**Audio, TCP 3334:** connect, send the key and a line break, receive the line `OK`. What follows is the speaker's sound: 16 kHz, 16 bit, mono. Frames sent to the board: 1 byte type, 2 bytes length (low byte first), data. Type 1 starts talking, 2 is audio, 3 lets go.

## The server's interface

For paired devices: the device key goes in the `X-Diafon-Device` header.

| Request | What it does |
|---|---|
| `GET /api/diafon/stream` | State stream (SSE): call, connection, waiting, recent events |
| `POST /api/diafon/door` | Opens the door, answers when the line has confirmed it |
| `POST /api/diafon/auto-open` | `{"minutes": 10}` starts or extends the "open when the bell rings" waiting, `0` cancels it |
| `POST /api/diafon/answer` | Opens the line (answer, or listen outside) |

The `autoOpen` field in the stream is `null` when nothing is waiting, otherwise `{"who": "Ali iPhone", "until": <ms>}`. A door that opened by itself carries `"auto": true` in the history.

## What we learned

- The ESP32-S3's continuous ADC does not accept a different attenuation for two channels (error `0x102`). Both must be 12 dB.
- Network sockets must be opened after Wi-Fi has started. If they are opened earlier the board goes into a boot loop, and a wireless upload cannot rescue it.
- The crackle in the sound was the board's own Wi-Fi transmission: one packet every 8 ms made pulses at 125 Hz and its multiples. Packets were lengthened to 40 ms, the transmit power was lowered, and `audio-cleaner.js` on the server removes the rest.
- The sound from the street was too quiet to hear on the phone. `audio-cleaner.js` raises speech by itself without raising the hiss in between. After every conversation it writes a `heard:` line to the server's log: duration of speech, level, hiss and gain.
- Sound goes to the microphone point as 125 kHz PWM through 100K. GPIO 9 floats while nobody is talking.

Next: [Permanent power](9-permanent-power.md)
