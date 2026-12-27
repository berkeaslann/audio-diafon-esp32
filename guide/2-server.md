**English** | [Türkçe](../rehber/2-sunucu.md)

# 2. Server

The server is the brain between the ESP32 and the phones. Node.js 20 or newer is enough.

## Installation

```sh
git clone https://github.com/berkeaslann/audio-diafon-esp32
cd audio-diafon-esp32/server
npm install
npm run setup        # creates the key and the settings files
cp example.env .env  # write your address in it
node --env-file=.env server.js
```

`npm run setup` creates three files. None of them goes into git:

| File | What it is |
|---|---|
| `server/data/key` | The key shared by the ESP32 and the server |
| `server/data/settings.json` | Your flat code and the settings |
| `firmware/diafon/config.h` | The ESP32's settings, with the key already filled in |

If you will upload the firmware from another computer, copy `config.h` there.

## settings.json

| Field | Meaning |
|---|---|
| `flat` | Your flat code as seen on the line, for example `"212"`. If you do not know it, write your flat number for now, we will find it in [chapter 5](5-first-test.md) |
| `panel` | The code of the panel at the street door. The only value we have seen is `1=1` |
| `security` | The code of the security desk. The only value we have seen is `900`, you will find yours in [chapter 5](5-first-test.md) |
| `logAllMessages` | `true` writes every message on the line to the log. Turn it on only while looking for your code: it also shows your neighbours' bells |
| `notifyOffline` | Notify when the ESP32 loses its connection |
| `recipients` | Phones notified through Home Assistant ([chapter 7](7-extras.md)) |
| `kioskIp` | Optional: the address of a wall tablet ([chapter 7](7-extras.md)) |
| `apns` | Notifications for the iPhone app ([chapter 6](6-iphone.md)) |

## Pairing a phone

```sh
npm run pair         # single-use code, valid for 10 minutes
```

Open `http://<server>:3000/diafon/` on the phone, enter a name (*Bu cihazın adı*) and the code (*6 haneli kod*), then tap **Eşleştir** (pair). For further devices the **Cihaz ekle** (add device) button on the page also creates a code.

## https (needed to talk from the phone)

Browsers only give access to the microphone on https addresses, and the iPhone app needs https too. The shortest version with Caddy:

```
diafon.example.com {
    @outside not remote_ip private_ranges 100.64.0.0/10
    abort @outside
    reverse_proxy 127.0.0.1:3000
}
```

- The A record of the domain should point to the server's address **inside your home**. Use DNS validation for the certificate, then you do not have to open any port to the outside.
- `100.64.0.0/10` is Tailscale's address range.
- The ESP32 does not use this address. `SERVER_URL` in `config.h` must always be `http://<server ip>:3000/...` directly: the server learns the ESP32's address from the incoming request.

## Keeping it running (systemd)

```ini
# /etc/systemd/system/diafon.service
[Unit]
Description=Diafon
After=network-online.target

[Service]
WorkingDirectory=/opt/audio-diafon-esp32/server
ExecStart=/usr/bin/node --env-file=.env server.js
Restart=always
User=diafon

[Install]
WantedBy=multi-user.target
```

## If you already have an Express app

You do not need `server.js`. Put `diafon.js`, `apns.js`, `audio-cleaner.js` and the `web/` folder next to your app:

```js
app.use(express.json());
require("./diafon")(app, { dataDir: "/path/data", pageUrl: "https://diafon.example.com/diafon/" });
```

## Tests

```sh
npm test             # with a fake ESP32, a fake Home Assistant and a fake Apple. Touches nothing real
```

The tests check short times. If the machine is very busy at that moment a few may fail by mistake, run them again on their own.

Next: [Firmware](3-firmware.md)
