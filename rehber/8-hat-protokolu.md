[English](../guide/8-line-protocol.md) | **Türkçe**

# 8. Hat protokolü ve arayüzler

## Soket

| No | Renk | İş |
|---|---|---|
| 1, 2 | kırmızı, mavi | +24 V |
| 3, 4 | beyaz, yeşil | GND |
| 5, 6 | sarı, pembe | ses |
| **7** | **gri** | **veri** |
| 8 | siyah | görüntü |
| 9, 10 | kahverengi, turuncu | daire kapısındaki zil düğmesi |

Tablo [audio-diafon-hack](https://github.com/safaorhan/audio-diafon-hack) projesinden. 1, 2, 4 ve 7 numarayı biz de ölçtük (1 numarada 23,3 V), ötekileri ölçmedik.

## Gri hat

- **1200 baud, seviyesi ters, 8 bit, düz ASCII.** Boşta 0 V (= 1), veri sırasında 9-14 V (= 0). Bir başlangıç biti, önce düşük bit, baytlar arasında yaklaşık iki bit boşluk.
- Mesaj `0A` ile başlar, `0D` ile biter.
- **Dairedeki ünitenin** gönderdikleri `0D`'den sonra bir bayt daha taşır (`00` ya da `01`). Panelin ve güvenliğin gönderdiklerinde yoktur. Mesajı kimin yolladığı buradan kesin anlaşılır.
- Diafona elektrik gelince hat yaklaşık 0,2 saniye 20 V'ta kalır, veri değildir.

### Mesajlar (daire 212)

| Mesaj | Anlamı | Kimden |
|---|---|---|
| `2121=11AUDIOAS21` | sokak panelinden zil | panel |
| `2129002AUDIOAS16` | güvenlik arıyor | güvenlik |
| `RS212` | aramayı aldım | daire |
| `1=12123AUDIOAS23` | konuşma tuşu (görüntü ve ses açıldı) | daire |
| `1=12124AUDIOAS24` | anahtar tuşu (kapıyı aç) | daire |
| `C212` | daireden, çalarken: **açtım**. Daireden, açıkken: **kapattım**. Karşıdan: **kapandı** | ikisi de |

Görünen biçim: `kime` + `kimden` + `iş` + `AUDIOAS` + `sağlama`. Panel `1=1`, güvenlik `900`. Bu bölme elimizdeki mesajlara uyuyor, üreticinin belgesine dayanmıyor.

**Sağlama:** `AUDIOAS`'tan önceki her karakterin ASCII değerinden 48 çıkar, topla. `2129002` için 2+1+2+9+0+0+2 = 16. `=` karakteri 13 sayılır.

**Zamanlar (ölçülen):** konuşma tuşunun mesajı basınca 0,14 saniyede gelir. Anahtar tuşununki tuş **bırakıldıktan** 0,5 saniye sonra gelir.

## Kartın arayüzü

`X-Diafon-Key` başlığı `DIAFON_KEY` ile aynı olmalı. `/state` hariç her şey anahtar ister.

| İstek | Ne yapar |
|---|---|
| `POST /press?a=answer` | Çalan aramayı aç: diafon "açtım" diyene kadar basılı tutar |
| `POST /press?a=talk` | Konuşma tuşuna bir kez bas |
| `POST /press?a=key` | Anahtar tuşu (zil çalarken kapıyı açar) |
| `POST /press?a=both` | Konuşma, 2,5 saniye, anahtar (zil yokken kapıyı açar) |
| `GET /state` | Gerilimler, son basışın sonucu, Wi-Fi gücü |
| `POST /check?p=5\|7\|8` | Lehim ve direnç ölçümü. `tools/check.py` bunu okur |

Kart sunucuya her hat mesajını ve 20 saniyede bir kalp atışını `POST /api/diafon/esp` ile yollar.

**Ses, TCP 3334:** bağlan, anahtarı ve satır sonunu yolla, `OK` satırını al. Sonrası hoparlörün sesi: 16 kHz, 16 bit, tek kanal. Karta giden çerçeve: 1 bayt tür, 2 bayt uzunluk (düşük bayt önce), veri. Tür 1 konuşmaya başla, 2 ses, 3 bırak.

## Sunucunun arayüzü

Eşleşmiş cihazlar içindir: cihaz anahtarı `X-Diafon-Device` başlığında gider.

| İstek | Ne yapar |
|---|---|
| `GET /api/diafon/stream` | Durum akışı (SSE): çağrı, bağlantı, bekleme, son olaylar |
| `POST /api/diafon/door` | Kapıyı açar, hat onaylayınca cevap döner |
| `POST /api/diafon/auto-open` | `{"minutes": 10}` "Zil çalınca aç" beklemesini başlatır ya da uzatır, `0` iptal eder |
| `POST /api/diafon/answer` | Hattı açar (cevapla ya da dışarıyı dinle) |

Akıştaki `autoOpen` alanı bekleme yokken `null`, varken `{"who": "Ali iPhone", "until": <ms>}`. Kendiliğinden açılan kapı geçmişte `"auto": true` taşır.

## Öğrendiklerimiz

- ESP32-S3'ün sürekli ADC okuması iki kanala farklı zayıflatma vermiyor (`0x102` hatası). İkisi de 12 dB olmalı.
- Ağ soketleri Wi-Fi başlatıldıktan sonra açılmalı. Önce açılırsa kart açılış döngüsüne giriyor, kablosuz yükleme de kurtarmıyor.
- Sesteki cızırtı kartın kendi Wi-Fi yayınıydı: 8 ms'de bir paket, 125 Hz ve katlarında darbe yapıyordu. Paketler 40 ms'e çıkarıldı, yayın gücü kısıldı, kalanını sunucudaki `audio-cleaner.js` temizliyor.
- Sokaktan gelen ses telefonda duyulmayacak kadar kısıktı. `audio-cleaner.js` konuşmayı kendiliğinden yükseltir, aralardaki hışırtıyı yükseltmez. Her görüşmeden sonra sunucu günlüğüne `heard:` satırı yazar: konuşma süresi, seviye, hışırtı ve kazanç.
- Mikrofona ses, 125 kHz PWM ile ve 100K üzerinden gider. Konuşulmazken GPIO 9 boştadır.

Sıradaki: [Kalıcı besleme](9-kalici-besleme.md)
