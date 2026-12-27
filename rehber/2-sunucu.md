[English](../guide/2-server.md) | **Türkçe**

# 2. Sunucu

Sunucu, ESP32 ile telefonlar arasındaki beyindir. Node.js 20 ya da üstü yeter.

## Kurulum

```sh
git clone https://github.com/berkeaslann/audio-diafon-esp32
cd audio-diafon-esp32/server
npm install
npm run setup        # anahtarı üretir, ayar dosyalarını hazırlar
cp example.env .env  # adresini yaz
node --env-file=.env server.js
```

`npm run setup` üç dosya oluşturur. Üçü de git'e girmez:

| Dosya | Ne |
|---|---|
| `server/data/key` | ESP32 ile sunucunun ortak anahtarı |
| `server/data/settings.json` | Daire kodun ve ayarlar |
| `firmware/diafon/config.h` | ESP32'nin ayarları. Anahtar içine yazılmıştır |

ESP32'yi başka bir bilgisayardan yükleyeceksen `config.h` dosyasını oraya kopyala.

## settings.json

| Alan | Anlamı |
|---|---|
| `flat` | Hatta görünen daire kodun, örneğin `"212"`. Bilmiyorsan şimdilik daire numaranı yaz, [5. bölümde](5-ilk-deneme.md) bulacağız |
| `panel` | Sokak kapısındaki panelin kodu. Gördüğümüz tek değer `1=1` |
| `security` | Güvenlik masasının kodu. Gördüğümüz tek değer `900`, seninkini [5. bölümde](5-ilk-deneme.md) bulursun |
| `logAllMessages` | `true` yapınca hattaki bütün mesajları günlüğe yazar. Yalnız kodunu bulurken aç: komşularının zilleri de görünür |
| `notifyOffline` | ESP32'nin bağlantısı kopunca haber ver |
| `recipients` | Home Assistant ile bildirim alan telefonlar ([7. bölüm](7-ekler.md)) |
| `kioskIp` | İsteğe bağlı: duvara asılı tabletin adresi ([7. bölüm](7-ekler.md)) |
| `apns` | iPhone uygulamasının bildirimleri ([6. bölüm](6-iphone.md)) |

## Telefonu eşleştirme

```sh
npm run pair         # 10 dakikalık, tek kullanımlık kod
```

Telefonda `http://<sunucu>:3000/diafon/` aç, bir ad ver, kodu yaz. Sonraki cihazlar için sayfadaki **Cihaz ekle** düğmesi de kod üretir.

## https (telefondan konuşmak için)

Tarayıcılar mikrofonu yalnız https adreslerde verir, iPhone uygulaması da https ister. Caddy ile en kısa hali:

```
diafon.example.com {
    @outside not remote_ip private_ranges 100.64.0.0/10
    abort @outside
    reverse_proxy 127.0.0.1:3000
}
```

- Alan adının A kaydı sunucunun **ev içi** adresini göstersin. Sertifika için DNS doğrulaması kullan, böylece dışarıya kapı açman gerekmez.
- `100.64.0.0/10` Tailscale'in adresleridir.
- ESP32 bu adresi kullanmaz. `config.h` içindeki `SERVER_URL` her zaman doğrudan `http://<sunucu ip>:3000/...` olmalı: sunucu, ESP32'nin adresini gelen istekten öğrenir.

## Sürekli çalışsın (systemd)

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

## Zaten bir Express uygulaman varsa

`server.js` gerekmez. `diafon.js`, `apns.js`, `audio-cleaner.js` ve `web/` klasörünü yanına koy:

```js
app.use(express.json());
require("./diafon")(app, { dataDir: "/yol/data", pageUrl: "https://diafon.example.com/diafon/" });
```

## Denemeler

```sh
npm test             # sahte ESP32, sahte Home Assistant ve sahte Apple ile. Gerçek hiçbir şeye dokunmaz
```

Denemeler kısa sürelere bakar. Makine o sırada çok yüklüyse birkaçı yanlışlıkla kalabilir, tek başına yeniden çalıştır.

Sıradaki: [Kart yazılımı](3-kart-yazilimi.md)
