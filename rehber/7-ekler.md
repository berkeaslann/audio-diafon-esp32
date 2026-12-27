[English](../guide/7-extras.md) | **Türkçe**

# 7. Home Assistant, bilgisayar, duvar tableti

Hepsi isteğe bağlı, biri öbürünü gerektirmez.

## Home Assistant

iPhone uygulamasının kurulu olmadığı telefonlara, Home Assistant'ın telefon uygulamasıyla düğmeli bildirim gönderir.

1. `.env` içine `HA_URL=http://<ha ip>:8123` ve uzun ömürlü bir erişim anahtarını `HA_TOKEN=` olarak yaz.
2. `settings.json` içine telefonları ekle:

```json
"recipients": [
  { "name": "Ali iPhone", "service": "mobile_app_ali_iphone" }
]
```

`name`, o telefonun sayfada ya da uygulamada verdiği adla **aynı** olsun, yoksa iki bildirim gelir. `"critical": true` eklersen sessizdeyken de çalar.

## Windows bilgisayar

Zil çalınca ekranın köşesinde çalan bir bildirim çıkar, **Aç** düğmesi sayfayı açar.

```sh
cd desktop
set DIAFON_SERVER_IP=192.168.1.10
node notifier.js
```

Sunucunun `.env` dosyasına `WIN_URL=http://<bilgisayar ip>:4000` yaz. Bilgisayar açılınca çalışması için Görev Zamanlayıcı'ya "oturum açılınca" görevi ekle. Windows güvenlik duvarında 4000 numaralı kapıya yalnız sunucunun adresinden izin ver.

## Duvar tableti

Evinde duvara asılı, sürekli açık bir tablet ya da ekran (kiosk) varsa. Yoksa bu bölümü atla.

En kolayı tabletin tarayıcısında sayfayı açık bırakıp onu da telefon gibi eşleştirmek.

Tablette kendi React panelin çalışıyorsa `kiosk/Diafon.tsx` bileşenini ekle: çağrı gelince ekranı kaplar (Tailwind ve `lucide-react` ister). Uygulamanın köküne `<Diafon />` koyman yeter, sunucuyla aynı adresten açılmalı. Bu bileşen eşleşme kodu istemez, **adresinden tanınır**: `settings.json` içine `"kioskIp": "192.168.1.30"` yaz.

> Buraya ters vekilin (Caddy, nginx) adresini yazma. Yazarsan https'ten gelen herkes o tablet sayılır ve kapıyı açabilir.

Sıradaki: [Hat protokolü ve arayüzler](8-hat-protokolu.md)
