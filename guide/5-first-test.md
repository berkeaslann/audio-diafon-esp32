**English** | [Türkçe](../rehber/5-ilk-deneme.md)

# 5. First test

## Find your flat code

You get a notification for the bell because the message on the line starts with **your code**. In most places the code is the flat number, but it can be different.

1. Set `"logAllMessages": true` in `server/data/settings.json` and restart the server.
2. Press the **talk button** on the intercom (the screen turns on). A line like this appears in the log:

   ```
   [Diafon] line (not ours): 1=12123AUDIOAS23
   ```

   If the line ends with `(ours)` instead of saying `(not ours)`, your code is already right, go to step 5.

3. Split the message like this: `1=1` panel, `212` **your flat code**, `3` talk button, `AUDIOAS23` suffix.
4. Write them to `flat` and `panel` in `settings.json` and to `FLAT` and `PANEL` in `firmware/diafon/config.h`.
5. Set `"logAllMessages": false`. If you leave it on, your neighbours' bells end up in your log too.
6. Restart the server and upload the firmware again with `sh tools/upload.sh`.

If no line appears at all, check the solder of the grey wire ([chapter 4, step 3](4-wiring.md)).

## Try these in order

| Test | What should happen |
|---|---|
| **Dışarıyı dinle** (listen outside) on the page | The intercom's screen turns on, the sound of the street reaches the phone |
| **Basılı tut, kapıyı aç** (hold to open the door) on the page, with no bell ringing | The door opens after about 4 seconds and it says "Kapı açıldı" (door opened) |
| Pressing the bell downstairs | A notification arrives, the page says "Kapı çalıyor" (the bell is ringing) |
| **Kapıyı aç** (open the door) while the bell rings | The door opens, the others are told who opened it |
| **Zil çalınca aç** (open when the bell rings), then pressing the bell downstairs | The door opens without the phone ringing, and a notification says "Zil çaldı, kapı açıldı" (the bell rang, the door was opened) |
| Calling the security desk from the intercom and asking them to call you back | The notification says "Güvenlik arıyor" (security is calling) |
| **Cevapla** (answer), then hold and talk | Your voice goes out while you hold, you hear the other side when you let go |

If the log shows another number instead of `...9002AUDIO...` for the security desk, change the `security` field to match: it is the part after your flat code and before the last digit (`212` + `900` + `2`).

## Open when the bell rings

When you expect a guest or a courier, press **Zil çalınca aç** once and the door opens by itself when the bell rings.

- It waits 10 minutes and opens **only at the first ring, once**, then turns itself off. A second ring works as usual.
- **+10 dk** adds 10 minutes (60 at most), **İptal** cancels. Opening the door by hand while it waits also turns it off.
- If the door is not seen opening on the line within 5 seconds, the phones ring like a normal bell. If the ring was missed by then, a notification with sound says "Zil çaldı, kapı açılamadı" (the bell rang, the door could not be opened).
- The intercom on the wall still rings, this does not silence it.
- If the server restarts, the waiting is cleared.

> The door opens to **whoever presses the bell**. Start it when the person you expect is close.

## How it behaves

- **Only one side talks at a time.** While you hold the button you do not hear the other side, the intercom's own button works the same way.
- In the first 2-3 seconds of ringing the intercom may ignore a short press. So the board keeps the button pressed until the intercom says "answered" on the line.
- If nobody answers, the notification sounds three times at most and finally says "Cevaplanmadı" (not answered).
- While you listen to the street, the line closes by itself after about 20 seconds. That is the intercom's own behaviour.

If everything works up to here, make the ESP32's power permanent: [from a wall socket or from the intercom's line](9-permanent-power.md).

Next: [iPhone app](6-iphone.md)
