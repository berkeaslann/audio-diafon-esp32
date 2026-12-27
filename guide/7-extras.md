**English** | [Türkçe](../rehber/7-ekler.md)

# 7. Home Assistant, computer, wall tablet

All of these are optional and none of them needs the others.

## Home Assistant

Sends a notification with buttons, through Home Assistant's phone app, to phones that do not have our iPhone app.

1. Write `HA_URL=http://<ha ip>:8123` and a long-lived access token as `HA_TOKEN=` in `.env`.
2. Add the phones to `settings.json`:

```json
"recipients": [
  { "name": "Ali iPhone", "service": "mobile_app_ali_iphone" }
]
```

`name` must be **the same** as the name that phone gave itself on the page or in the app, otherwise it gets two notifications. With `"critical": true` it also sounds in silent mode.

## Windows computer

When the bell rings, a notification with sound appears in the corner of the screen, its **Aç** (open) button opens the page.

```sh
cd desktop
set DIAFON_SERVER_IP=192.168.1.10
node notifier.js
```

Write `WIN_URL=http://<computer ip>:4000` in the server's `.env`. To start it with the computer, add an "at log on" task in Task Scheduler. In Windows Firewall allow port 4000 only from the server's address.

## Wall tablet

For a tablet or screen on the wall that is always on (a kiosk). Skip this section if you do not have one.

The easiest way is to leave the page open in the tablet's browser and pair it like a phone.

If the tablet runs your own React panel, add the `kiosk/Diafon.tsx` component: it covers the screen when a call arrives (needs Tailwind and `lucide-react`). Put `<Diafon />` at the root of your app, it must be opened from the same address as the server. This component asks for no pairing code, **it is recognised by its address**: write `"kioskIp": "192.168.1.30"` in `settings.json`.

> Do not write the address of a reverse proxy (Caddy, nginx) here. If you do, everyone who comes in over https counts as that tablet and can open the door.

Next: [Line protocol and interfaces](8-line-protocol.md)
