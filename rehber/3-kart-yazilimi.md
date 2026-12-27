[English](../guide/3-firmware.md) | **Türkçe**

# 3. Kart yazılımı

**Bunu lehimden önce yap.** ESP32 şu an diafona bağlı değil, bilgisayara USB ile takman güvenli.

## Ayarlar

`firmware/diafon/config.h` dosyasını aç (2. bölümde oluştu, yoksa `config.example.h` dosyasını bu adla kopyala):

| Satır | Ne yazılacak |
|---|---|
| `WIFI_SSID`, `WIFI_PASS` | Evin Wi-Fi'si. ESP32 yalnız 2,4 GHz görür |
| `OTA_PASS` | Kablosuz yükleme parolası. `npm run setup` doldurdu |
| `DIAFON_KEY` | Sunucudaki `server/data/key` ile aynı. `npm run setup` doldurdu |
| `SERVER_URL` | `http://<sunucu ip>:3000/api/diafon/esp` |
| `FLAT`, `PANEL` | `settings.json` içindeki `flat` ve `panel` ile aynı |

## İlk yükleme, USB ile

**Arduino IDE:** Boards Manager'dan *esp32 by Espressif Systems* **3.3.5** kur. Kart olarak **ESP32S3 Dev Module** seç, `firmware/diafon/diafon.ino` dosyasını aç, Yükle'ye bas. Ek kütüphane gerekmez. Kartta iki USB girişi varsa üstünde **COM** ya da **UART** yazanı kullan.

**Komut satırı:**

```sh
arduino-cli core install esp32:esp32@3.3.5
arduino-cli compile --fqbn esp32:esp32:esp32s3 firmware/diafon
arduino-cli upload --fqbn esp32:esp32:esp32s3 -p <port> firmware/diafon
```

## Kontrol

`http://diafon.local/state` bir satır yazı göstermeli. Açılmıyorsa modeminin sayfasından ESP32'nin adresini bul ve `DIAFON_IP` olarak kullan.

Sunucunun günlüğünde de `ESP32 connected` yazmalı. Yazmıyorsa `SERVER_URL` adresine ve anahtara bak.

## Sonraki yüklemeler, kablosuz

ESP32 diafona bağlandıktan sonra bir daha USB gerekmez:

```sh
sh tools/upload.sh             # derler, yükler, durumu gösterir
sh tools/upload.sh compile     # yalnız derler
```

`ARDUINO_CLI` ile arduino-cli'nin yolunu, `DIAFON_IP` ile kartın adresini verebilirsin. Windows'ta Git Bash ile çalışır.

## Yazılımın güvenlik önlemleri

- Tuşa basmak, bacağı kısa süre GND'ye çekmektir. Kalan zamanda bacak boştadır: ESP32 kapanırsa tuş basılı kalmaz.
- Ayrı bir bekçi, program takılsa bile tuşu 3,5 saniyede bırakır.
- `/press` yalnız ortak anahtarla çalışır.
- Gri hatta hiçbir şey gönderilmez, GPIO 7 yalnız okunur.

Aynı kodu diafonsuz denemek için: `python firmware/test/test_firmware.py` (g++ ve numpy ister). Gerçek hat kayıtlarıyla 13.511 kontrol yapar (kayıtlardaki daire kodu `212` ile değiştirildi).

Sıradaki: [Kablolar](4-kablolar.md)
