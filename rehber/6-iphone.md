[English](../guide/6-iphone.md) | **Türkçe**

# 6. iPhone uygulaması

Web sayfası tek başına yeter. Uygulama şunları ekler: kilit ekranında düğmeli kart, güvenlik arayınca gerçek arama ekranı, ekran kapalıyken konuşma.

**Gerekenler:** ücretli Apple Developer hesabı (bildirimler için şart), Mac ve Xcode 26, iOS 18 veya üstü yüklü iPhone, sunucunun **https** adresi ([2. bölüm](2-sunucu.md)).

## 1. Apple hesabında

1. **Identifiers:** iki App ID aç. `com.example.diafon` (Push Notifications ve Time Sensitive Notifications açık) ve `com.example.diafon.widget`.
2. **Keys:** Apple Push Notifications service için bir anahtar oluştur, `.p8` dosyasını indir. **Yalnız bir kez indirilebilir**, yedekle.
3. **Devices:** telefonunu ekle.
4. **Profiles:** iki App ID için ayrı birer Ad Hoc profil, bir de Distribution sertifikası.

## 2. Sunucuda

`.p8` dosyasını `server/data/apns.p8` adıyla koy, `settings.json` içine ekle, sunucuyu yeniden başlat:

```json
"apns": { "keyId": "KEYID12345", "teamId": "TEAM123456", "bundleId": "com.example.diafon" }
```

Günlükte `Apple: ready` yazmalı.

## 3. Uygulamada

`ios/Config/Local.example.xcconfig` dosyasını `Local.xcconfig` adıyla kopyala:

```
DIAFON_BUNDLE_ID = com.example.diafon
DIAFON_WIDGET_BUNDLE_ID = $(DIAFON_BUNDLE_ID).widget
DIAFON_HOST = diafon.example.com
DEVELOPMENT_TEAM = TEAM123456
```

Simülatörde görmek için `ios/Diafon.xcodeproj` dosyasını Xcode ile açıp çalıştırman yeter.

## 4. Telefona kurma

En kolayı komut satırından Ad Hoc yayın. Derler, Mac'te geçici bir anahtarlıkla imzalar, kendi https adresine koyar; telefondan Safari ile açıp **Yükle**'ye basarsın.

1. `ios/scripts/local.example.sh` dosyasını `local.sh` adıyla kopyala ve doldur: Mac'in ssh adresi, imza dosyalarının yeri, yayın adresi.
2. İmza klasöründe şu dört dosya olmalı: `distribution.key`, `distribution.cer`, `app.mobileprovision`, `widget.mobileprovision`.
3. ```sh
   sh ios/scripts/publish.sh
   ```

Xcode'dan doğrudan telefona kurmak istersen: proje imzasız derlenecek şekilde ayarlı, Signing & Capabilities bölümünden iki hedef için de otomatik imzayı aç.

## 5. İlk açılış

1. Yerel ağ iznini ver, `npm run pair` ile aldığın kodla eşleştir, bildirim ve mikrofon izinlerini ver.
2. **Uygulamayı bir kez tamamen kapatıp yeniden aç.** Kilit ekranı kartının adresi ilk açılışta gelmeyebiliyor.
3. Ayarlar'dan **Zili dene** ve **Güvenlik aramasını dene**. 5 saniye sonra gelir, telefonu kilitle ve bekle. Kapıya ve diafona dokunmaz, konuşunca **kendi sesini** duyarsın.

## 6. Tek dokunuşla kapı

Dokununca kapı açılır, sonucu bildirim olarak gelir ("Kapı açıldı" ya da neden açılmadığı). Telefon kilitliyse önce Face ID ister.

| Nereye | Nasıl eklenir |
|---|---|
| Denetim Merkezi | Aç, sol üstteki **+**, **Denetim Ekle**, "Diafon" ara, **Kapıyı aç** |
| Kilit ekranı | Kilit ekranına basılı tut, **Özelleştir**, alttaki iki düğmeden birini kaldır, yerine **Kapıyı aç** |
| Eylem düğmesi | Ayarlar, **Eylem Düğmesi**, Denetimler, **Kapıyı aç** |
| Siri | Aşağıda |

- Yanlışlıkla dokunma da kapıyı açar, onay sormaz. Cebinde basılabilecek bir yere koyma.
- Zil çalmıyorken kapının açılması yaklaşık 4 saniye sürer.
- Telefon sunucuya ulaşmalı. Sokak kapısında ev Wi-Fi'si çekmiyorsa Tailscale açık olsun.

### Siri

Siri yalnız kapıyı açar, zil çalsa da çalmasa da. Güvenlik aramasını elle cevaplarsın.

- **"Diafon ile kapıyı aç"** uygulamayı bir kez açtıktan sonra hazırdır. Apple, hazır cümlelerde uygulamanın adını şart koşuyor.
- Yalnız **"Kapıyı aç"** demek için kendi kestirmeni yap: **Kestirmeler** uygulaması (İngilizcesi Shortcuts), **+**, "Kapıyı" ara, Diafon'un **Kapıyı aç** eylemine dokun, geri çık. Adı kendiliğinden "Kapıyı aç" olur, Siri kestirmeleri adıyla çalıştırır.
- Telefon kilitliyse Siri önce kilidi açtırır. Yoksa telefonu eline alan herkes kapıyı açabilirdi.

## Bilmen gerekenler

- iOS, kilit ekranı kartını kısa sürede yaklaşık 10 kez başlatmaya izin veriyor. Hak bitince kart çıkmaz ama düğmeli bildirim yine gelir. Art arda denerken buna takılabilirsin.
- Güvenlik araması sessizde açılır. Kilit ekranındaki arama görünümünde **Sessiz**'i kapatınca sen konuşursun, açınca karşıyı duyarsın. Uygulamaya geçince sessiz kendiliğinden kalkar, orada büyük mikrofon düğmesini basılı tutarsın.
- Uygulamayı silersen o telefon kendiliğinden Home Assistant bildirimine döner (kuruluysa).

## Uygulamanın denemeleri

`ios/scripts/test-server.sh start` sahte diafonlu bir sunucu açar, `ios/scripts/end-to-end.sh` simülatörde uygulamayı gerçekten kullanır (on üç deneme). Mac'te adı **Diafon Test** olan bir simülatör ister (`local.sh` içindeki `SIMULATOR`). İki kurulum denemesi uygulamanın yeni silinmiş olmasını bekler, ayrı çalıştır:

```sh
sh ios/scripts/test-server.sh start
sh ios/scripts/end-to-end.sh clean test1Setup test2HoldToOpen test3BellScreen test4SecurityScreen test5LockScreen test6HomeScreen test7SettingsAndTest test8TestDuration test9WholeButtonReacts test91OpenWhenTheBellRings test92Control test93Shortcut
sh ios/scripts/end-to-end.sh clean testACodeFromSafari
sh ios/scripts/test-server.sh stop
```

Sıradaki: [Home Assistant, bilgisayar, duvar tableti](7-ekler.md)
