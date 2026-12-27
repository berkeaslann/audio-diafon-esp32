# Audio Bus Plus diafonu ESP32 ile akıllandırma

> **English summary:** Makes an *Audio Elektronik Bus Plus* apartment intercom (indoor unit 001180 / GD-18, board `AUDIO A513_R8`, common in Türkiye) smart with an ESP32-S3 and about a dozen resistors. The ESP32 reads the intercom's 1200 baud data line, so it knows the difference between the street door bell and a call from the site's security desk. You get notifications, open the door, listen and talk from a web page or from an iPhone app (Live Activity on the lock screen, CallKit call screen). It runs on a USB adapter or on the intercom's own 24 V line. The guide is in Turkish; the wiring pictures in [`rehber/resim`](rehber/resim) are readable without it. The line protocol is in [`rehber/8-hat-protokolu.md`](rehber/8-hat-protokolu.md).

Apartmandaki diafonu değiştirmeden telefona bağlar: zil çalınca haberin olur, kapıyı telefondan açarsın, kapıdakiyle ve güvenlikle konuşursun. İnternette bir hesap ya da aylık ücret yok, her şey evindeki bir bilgisayarda çalışır.

![Kilit ekranı kartı, zil, güvenlik araması, görüşme ve ana ekran](rehber/resim/uygulama.jpg)

## Ne yapıyor

- **Zil çalınca** telefonuna haber verir. Kapıyı kilit ekranından açarsın.
- **Site güvenliği arayınca** telefon gerçek arama gibi çalar. Basılı tutup konuşursun, bırakınca karşıyı duyarsın.
- **Zil çalınca aç:** misafir ya da kurye beklerken bir kez bas, 10 dakika içinde çalan ilk zilde kapı kendiliğinden açılır.
- **Tek dokunuşla kapı:** Denetim Merkezi'nden, kilit ekranından, Eylem düğmesinden ya da Siri'ye söyleyerek.
- **Zille güvenliği birbirinden ayırır**, çünkü melodiye değil hattaki mesaja bakar.
- **Kapının açıldığını gerçekten görür:** "açıldı" yazısı, diafonun kendi mesajı hattan geçince çıkar.
- **Diafon eskisi gibi çalışmaya devam eder.** ESP32 ölse de tuşlar, zil ve ekran etkilenmez.

## Bana uyar mı

**Diafonun:** Audio **Bus Plus**, etiketi **001180** ya da GD-18, kartının üstünde **A513_R8** yazıyor. Rehber bu üniteyle yazıldı ve denendi. Kartında başka bir yazı varsa lehim noktaları değişebilir: [Başka model](#başka-model) bölümüne bak.

**Gerekenler:** bir ESP32-S3 kartı, birkaç direnç, havya, multimetre ve evde sürekli açık bir bilgisayar (Raspberry Pi, mini PC, NAS). Tam liste [1. bölümde](rehber/1-malzemeler-ve-guvenlik.md).

**Telefonun:**

| | Ne yapar | Ne ister |
|---|---|---|
| Web sayfası | Kapıyı açar, dinler, konuşur. Bilgisayarda da açılır | Yalnız tarayıcı |
| Home Assistant uygulaması | Sayfa kapalıyken düğmeli bildirim | Kurulu bir Home Assistant |
| Bu depodaki iPhone uygulaması | Kilit ekranı kartı, arama ekranı, Siri, ekran kapalıyken konuşma | iOS 18, Mac ve ücretli Apple Developer hesabı |

## Nasıl bağlı

![Bütün kablolar](rehber/resim/baglanti.svg)

```mermaid
flowchart LR
  D[Diafon kartı] <-->|6 kablo| E[ESP32-S3]
  E -->|hat mesajları, HTTP| S[Sunucu, Node.js]
  S -->|tuşa bas| E
  E <-->|ses, TCP 3334| S
  S <-->|https| W[Web sayfası]
  S <-->|https, APNs| I[iPhone uygulaması]
  S -.->|isteğe bağlı| K[Home Assistant, bilgisayar bildirimi]
```

ESP32'nin elektriği **prizden** (USB telefon adaptörü) ya da **diafonun kendi 24 V hattından** (voltaj düşürücü) gelir. İkisi de [9. bölümde](rehber/9-kalici-besleme.md).

## Rehber, sırayla

| | Bölüm | Bitince ne olur |
|---|---|---|
| 1 | [Malzemeler ve güvenlik](rehber/1-malzemeler-ve-guvenlik.md) | Her şey masada |
| 2 | [Sunucu](rehber/2-sunucu.md) | Sayfa açılıyor, anahtarlar hazır |
| 3 | [Kart yazılımı](rehber/3-kart-yazilimi.md) | ESP32 Wi-Fi'de, daha diafona bağlı değil |
| 4 | [**Kablolar, adım adım**](rehber/4-kablolar.md) | Altı kablo lehimli ve ölçülmüş |
| 5 | [İlk deneme](rehber/5-ilk-deneme.md) | Zil bildirimi geliyor, kapı açılıyor, ses geçiyor |
| 6 | [iPhone uygulaması](rehber/6-iphone.md) | İsteğe bağlı: kilit ekranı kartı ve arama ekranı |
| 7 | [Home Assistant, bilgisayar, duvar tableti](rehber/7-ekler.md) | İsteğe bağlı: başka ekranlara bildirim |
| 8 | [Hat protokolü ve arayüzler](rehber/8-hat-protokolu.md) | Merak edene ve kendi yazılımını bağlayacak olana |
| 9 | [Kalıcı besleme](rehber/9-kalici-besleme.md) | ESP32 prizden ya da diafonun hattından besleniyor |
| | [Sorun giderme](rehber/sorun-giderme.md) | |

## Klasörler

| Klasör | İçinde |
|---|---|
| `firmware/diafon` | ESP32-S3 yazılımı. `firmware/test`: aynı kodu bilgisayarda gerçek hat kayıtlarıyla dener |
| `server` | Node.js sunucusu, web sayfası, denemeler |
| `ios` | iPhone uygulaması (SwiftUI) ve yayınlama betikleri |
| `tools` | Lehim kontrolü, kablosuz yükleme, ses kaydı |
| `desktop`, `kiosk` | İsteğe bağlı: Windows bildirimi, duvar tableti ekranı (React) |
| `research` | Başka model ya da kart için: hattı ham dinleme, mikrofon ucunu bulma, ilk tuş denemesi |

## Başka model

Elinde başka bir Audio ünitesi varsa `research` klasöründeki araçlar bu projede kullandığımız yolun aynısı: önce iki tuşu dene, sonra hattı kaydedip mesajlara bak. Kartının üstündeki yazıyı ve bulduğun noktaları **Issues** bölümünde paylaşırsan rehbere eklenebilir. Fotoğraf koyarken barkodu, daire kodunu ve DIP anahtarlarını kapat.

## Bilmen gerekenler

- Soketteki 1-8 numaralı kablolar **bütün binanın ortak hattıdır**. Kısa devre başka daireleri de etkileyebilir. Bu proje veri hattına hiçbir şey göndermez, yalnız dinler.
- Yalnız kendi dairenin ünitesinde yap. Ünite kiralıksa ya da yönetimin malıysa önce sor.
- Karttaki DIP anahtarları daire kodundur, dokunma.
- Sunucuyu internete açma. Kapıyı açan bir şeydir: ev ağı ya da Tailscale gibi bir VPN yeter.
- Ses hiçbir yere kaydedilmez. Tek istisna `tools/record_audio.py` betiğini kendin çalıştırmandır.
- Üreticiyle bir ilgisi yoktur. Ürün adları yalnız hangi cihaz olduğunu anlatmak için geçer.

## Lisans

[MIT](LICENSE): kullan, değiştir, paylaş. Garanti verilmez, sorumluluk yapandadır.
