**English** | [Türkçe](README.tr.md)

# Smart Audio Bus Plus intercom with an ESP32

Connects the intercom in your flat to your phone without replacing it: you know when the bell rings, you open the door from your phone, and you talk to the person at the door or to the security desk. No online account and no monthly fee, everything runs on a computer in your home.

*Audio Elektronik* is a Turkish brand and its **Bus Plus** intercoms are common in apartment blocks in Türkiye ("diafon" is Turkish for intercom).

![Lock screen card, door bell, security call, conversation and home screen](rehber/resim/uygulama.jpg)

> The app, the web page and the notifications are in Turkish for now. This guide gives the English meaning next to every button it mentions.

## What it does

- **Tells your phone when the bell rings.** You open the door from the lock screen.
- **Rings like a real phone call when the security desk calls.** Hold to talk, let go to listen.
- **Open when the bell rings:** press once when you expect a guest or a courier. The door opens by itself at the first ring within 10 minutes.
- **One-tap door:** from Control Center, the lock screen, the Action button, or by asking Siri.
- **Knows the door bell from the security desk,** because it reads the message on the line instead of listening for a melody.
- **Really sees the door open:** "opened" appears only after the intercom's own message has passed on the line.
- **The intercom keeps working as before.** If the ESP32 dies, the buttons, the bell and the screen are not affected.

## Will it fit mine

**Your intercom:** Audio **Bus Plus**, labelled **001180** or GD-18, with **A513_R8** printed on the board. The guide was written and tested on this unit. If your board says something else, the solder points may be different: see [Other models](#other-models).

**You need:** an ESP32-S3 board, about a dozen resistors, a soldering iron, a multimeter, and a computer that is always on (Raspberry Pi, mini PC, NAS). The full list is in [chapter 1](guide/1-parts-and-safety.md).

**Your phone:**

| | What it does | What it needs |
|---|---|---|
| Web page | Opens the door, listens, talks. Works on a computer too | Just a browser |
| Home Assistant app | Notification with buttons while the page is closed | A running Home Assistant |
| The iPhone app in this repository | Lock screen card, call screen, Siri, talking with the screen off | iOS 18, a Mac and a paid Apple Developer account |

## How it is wired

![All wires](guide/images/wiring.svg)

```mermaid
flowchart LR
  D[Intercom board] <-->|6 wires| E[ESP32-S3]
  E -->|line messages, HTTP| S[Server, Node.js]
  S -->|press a button| E
  E <-->|audio, TCP 3334| S
  S <-->|https| W[Web page]
  S <-->|https, APNs| I[iPhone app]
  S -.->|optional| K[Home Assistant, PC notification]
```

The ESP32 is powered **from a wall socket** (USB phone charger) or **from the intercom's own 24 V line** (step-down converter). Both are in [chapter 9](guide/9-permanent-power.md).

## The guide, in order

| | Chapter | What you have when it is done |
|---|---|---|
| 1 | [Parts and safety](guide/1-parts-and-safety.md) | Everything is on the table |
| 2 | [Server](guide/2-server.md) | The page opens, the keys are ready |
| 3 | [Firmware](guide/3-firmware.md) | The ESP32 is on Wi-Fi, not connected to the intercom yet |
| 4 | [**Wiring, step by step**](guide/4-wiring.md) | Six wires soldered and measured |
| 5 | [First test](guide/5-first-test.md) | The bell notifies you, the door opens, sound passes |
| 6 | [iPhone app](guide/6-iphone.md) | Optional: lock screen card and call screen |
| 7 | [Home Assistant, computer, wall tablet](guide/7-extras.md) | Optional: notifications on other screens |
| 8 | [Line protocol and interfaces](guide/8-line-protocol.md) | For the curious, and for connecting your own software |
| 9 | [Permanent power](guide/9-permanent-power.md) | The ESP32 runs from a wall socket or from the intercom's line |
| | [Troubleshooting](guide/troubleshooting.md) | |

## Folders

| Folder | What is in it |
|---|---|
| `firmware/diafon` | ESP32-S3 firmware. `firmware/test` runs the same code on a computer against real recordings of the line |
| `server` | Node.js server, web page, tests |
| `ios` | iPhone app (SwiftUI) and publishing scripts |
| `tools` | Solder check, wireless upload, sound recording |
| `desktop`, `kiosk` | Optional: Windows notification, wall tablet screen (React) |
| `research` | For another model or board: raw line capture, finding the microphone point, first button test |
| `guide`, `rehber` | The guide in English and in Turkish |

## Other models

If you have another Audio unit, the tools in the [`research`](research/README.md) folder follow the same path we took: try the two buttons first, then record the line and look at the messages. Share the text on your board and the points you found under **Issues** and they can be added to the guide. Cover the barcode, the flat code and the DIP switches in your photos.

## Good to know

- Wires 1 to 8 in the socket are **shared by the whole building**. A short circuit can affect other flats. This project sends nothing on the data line, it only listens.
- Work only on the unit in your own flat. If the unit is rented or belongs to the building management, ask first.
- The DIP switches on the board are your flat code, leave them alone.
- Do not expose the server to the internet. It opens a door: your home network or a VPN such as Tailscale is enough.
- Sound is not recorded anywhere. The only exception is running `tools/record_audio.py` yourself.
- This project has no connection with the manufacturer. Product names are only used to say which device it is.

## Licence

[MIT](LICENSE): use it, change it, share it. No warranty, you build it at your own risk.
