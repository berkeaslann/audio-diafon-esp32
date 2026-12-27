[English](../guide/troubleshooting.md) | **Türkçe**

# Sorun giderme

Önce `python tools/check.py --tr`. Çoğu sorunu tek başına söyler.

| Belirti | Sebep ve çözüm |
|---|---|
| Sunucu `"flat" is missing` yazıp açılmıyor | `server/data/settings.json` içine daire kodunu tırnak içinde yaz |
| Günlükte `ESP32 connected` yok | `config.h` içindeki `SERVER_URL` doğrudan `http://ip:3000` olmalı, https adresi değil. Anahtarlar aynı mı, bak |
| `diafon.local` açılmıyor | Ağın bu adı taşımıyor olabilir. Modemden ESP32'nin adresini bul, `DIAFON_IP` ile ver |
| Tuşlar 0 mV | Diafon duvarda değil ya da kablo 1 (GND) kopuk |
| `8 hoparlör` satırı 590 mV civarı | Hoparlörün beyaz fişi takılı değil |
| 24 V'tan beslerken ESP32 açılmıyor | Sigorta yerinde mi, diyotun çizgisi düşürücüye bakıyor mu, düşürücünün çıkışında 5 V var mı, sırayla ölç ([9. bölüm](9-kalici-besleme.md)) |
| Zil çalıyor, bildirim yok | `logAllMessages` ile hattaki mesaja bak ([5. bölüm](5-ilk-deneme.md)). Hiç mesaj yoksa gri kablonun lehimi |
| Telefondan konuşurken diafon ötüyor | Kablo 2'deki 100 Ω eksik ya da teması yok |
| Telefonda ses yok, hışırtı var | Hoparlör kablosu kırmızı hizasında kalmış olabilir, mavi hizasına al. Hoparlörün fişi takılı mı, bak |
| Karşı taraf seni duymuyor | Kablo 6 mikrofonun GND noktasında kalmış olabilir. 2,4 V olanı ölç |
| Tarayıcı mikrofon izni vermiyor | Sayfa https değil |
| Kapı "açıldığını göremedim" diyor | Tuşa basıldı ama hattan onay gelmedi. Kapı açıldıysa gri kablo, açılmadıysa kablo 3 |
| iPhone'da bildirim var, kilit ekranı kartı yok | Uygulamayı kapatıp yeniden aç. Art arda çok denediysen iOS sınırına takılmıştır, bekle |
| Aynı telefona iki bildirim geliyor | `recipients` içindeki `name` ile uygulamadaki ad farklı |
| Kablosuz yükleme "auth failed" diyor | Karttaki `OTA_PASS` farklı. Diafonu duvardan çıkar, ESP32'yi söküp USB ile yükle |

Kart hiç açılmıyorsa: diafonu duvardan çıkar, ESP32'yi diafondan (varsa `5V` kablosundan da) ayır, ancak ondan sonra bilgisayara USB ile tak.
