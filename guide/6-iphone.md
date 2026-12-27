**English** | [Türkçe](../rehber/6-iphone.md)

# 6. iPhone app

The web page is enough on its own. The app adds: a card with buttons on the lock screen, a real call screen when the security desk calls, and talking with the screen off.

**You need:** a paid Apple Developer account (required for the notifications), a Mac with Xcode 26, an iPhone with iOS 18 or newer, and the server's **https** address ([chapter 2](2-server.md)).

## 1. In your Apple account

1. **Identifiers:** create two App IDs. `com.example.diafon` (with Push Notifications and Time Sensitive Notifications on) and `com.example.diafon.widget`.
2. **Keys:** create a key for the Apple Push Notifications service and download the `.p8` file. **It can be downloaded only once**, back it up.
3. **Devices:** add your phone.
4. **Profiles:** one Ad Hoc profile for each of the two App IDs, and a Distribution certificate.

## 2. On the server

Save the `.p8` file as `server/data/apns.p8`, add this to `settings.json` and restart the server:

```json
"apns": { "keyId": "KEYID12345", "teamId": "TEAM123456", "bundleId": "com.example.diafon" }
```

The log should say `Apple: ready`.

## 3. In the app

Copy `ios/Config/Local.example.xcconfig` to `Local.xcconfig`:

```
DIAFON_BUNDLE_ID = com.example.diafon
DIAFON_WIDGET_BUNDLE_ID = $(DIAFON_BUNDLE_ID).widget
DIAFON_HOST = diafon.example.com
DEVELOPMENT_TEAM = TEAM123456
```

To see it in the simulator, open `ios/Diafon.xcodeproj` in Xcode and run it.

## 4. Installing it on the phone

The easiest way is an Ad Hoc release from the command line. It compiles, signs on the Mac with a temporary keychain and puts the result on your own https address; on the phone you open that address in Safari and tap **Yükle** (install).

1. Copy `ios/scripts/local.example.sh` to `local.sh` and fill it in: the Mac's ssh address, where the signing files are, the address to publish to.
2. The signing folder must hold these four files: `distribution.key`, `distribution.cer`, `app.mobileprovision`, `widget.mobileprovision`.
3. ```sh
   sh ios/scripts/publish.sh
   ```

If you would rather install straight from Xcode: the project is set to build unsigned, so turn on automatic signing for both targets under Signing & Capabilities.

## 5. First launch

1. Allow local network access, pair with the code from `npm run pair`, then allow notifications and the microphone.
2. **Close the app completely once and open it again.** The address of the lock screen card may not arrive on the first launch.
3. In the app's settings try **Zili dene** (test the bell) and **Güvenlik aramasını dene** (test the security call). They arrive after 5 seconds: lock the phone and wait. They do not touch the door or the intercom, and when you talk you hear **your own voice**.

## 6. One-tap door

One tap opens the door and the result arrives as a notification ("Kapı açıldı", door opened, or why it did not open). If the phone is locked it asks for Face ID first.

| Where | How to add it |
|---|---|
| Control Center | Open it, **+** at the top left, **Add a Control**, search for "Diafon", **Kapıyı aç** (open the door) |
| Lock screen | Touch and hold the lock screen, **Customize**, remove one of the two buttons at the bottom and put **Kapıyı aç** in its place |
| Action button | Settings, **Action Button**, Controls, **Kapıyı aç** |
| Siri | Below |

- An accidental tap opens the door too, it does not ask for confirmation. Do not put it where it can be pressed in your pocket.
- When the bell is not ringing the door takes about 4 seconds to open.
- The phone must reach the server. If your home Wi-Fi does not reach the street door, keep Tailscale on.

### Siri

Siri only opens the door, whether the bell is ringing or not. You answer the security desk by hand.

- To use words of your own, make a shortcut: the **Shortcuts** app, **+**, search for "Kapıyı", tap Diafon's **Kapıyı aç** action and rename the shortcut, for example "Open the door". Siri runs shortcuts by their name.
- The ready-made phrase is in Turkish: **"Diafon ile kapıyı aç"**. It works once the app has been opened. Apple requires the app's name in ready-made phrases.
- If the phone is locked, Siri asks you to unlock it first. Otherwise anyone holding your phone could open the door.

## Good to know

- iOS lets an app start the lock screen card about 10 times in a short period. When that runs out the card does not appear, but the notification with buttons still arrives. You can run into this while testing again and again.
- A security call starts muted. In the call view on the lock screen, turning **Mute** off lets you talk and turning it on lets you hear the other side. When you switch to the app, mute goes away by itself and you hold the big microphone button instead.
- If you delete the app, that phone falls back to Home Assistant notifications by itself (if it is set up).

## The app's tests

`ios/scripts/test-server.sh start` starts a server with a fake intercom, `ios/scripts/end-to-end.sh` really uses the app in the simulator (thirteen tests). It needs a simulator named **Diafon Test** on the Mac (`SIMULATOR` in `local.sh`). Two setup tests expect the app to be freshly deleted, run them separately:

```sh
sh ios/scripts/test-server.sh start
sh ios/scripts/end-to-end.sh clean test1Setup test2HoldToOpen test3BellScreen test4SecurityScreen test5LockScreen test6HomeScreen test7SettingsAndTest test8TestDuration test9WholeButtonReacts test91OpenWhenTheBellRings test92Control test93Shortcut
sh ios/scripts/end-to-end.sh clean testACodeFromSafari
sh ios/scripts/test-server.sh stop
```

Next: [Home Assistant, computer, wall tablet](7-extras.md)
