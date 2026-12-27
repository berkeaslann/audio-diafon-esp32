[English](../guide/5-first-test.md) | **Türkçe**

# 5. İlk deneme

## Daire kodunu bul

Zil bildirimi, hattaki mesajın başında **senin kodun** olduğu için gelir. Kod çoğu yerde daire numarasıdır ama farklı olabilir.

1. `server/data/settings.json` içinde `"logAllMessages": true` yap, sunucuyu yeniden başlat.
2. Diafonda **konuşma tuşuna** bas (ekran açılır). Günlükte şuna benzer bir satır çıkar:

   ```
   [Diafon] line (not ours): 1=12123AUDIOAS23
   ```

   `(not ours)` yerine satırın sonunda `(ours)` yazıyorsa kodun zaten doğru, 5. maddeye geç.

3. Mesajı şöyle böl: `1=1` panel, `212` **senin daire kodun**, `3` konuşma tuşu, `AUDIOAS23` son ek.
4. `settings.json` içindeki `flat` ve `panel` ile `firmware/diafon/config.h` içindeki `FLAT` ve `PANEL` satırlarına yaz.
5. `"logAllMessages": false` yap. Açık kalırsa komşularının zilleri de günlüğüne düşer.
6. Sunucuyu yeniden başlat, kartı `sh tools/upload.sh` ile yeniden yükle.

Hiç satır çıkmıyorsa gri kablonun lehimine bak ([4. bölüm, adım 3](4-kablolar.md)).

## Sırayla dene

| Deneme | Olması gereken |
|---|---|
| Sayfada **Dışarıyı dinle** | Diafonun ekranı açılır, sokağın sesi telefona gelir |
| Sayfada **Basılı tut, kapıyı aç** (zil yokken) | Yaklaşık 4 saniye sonra kapı açılır, "Kapı açıldı" yazar |
| Aşağıdan zile basmak | Bildirim gelir, sayfa "Kapı çalıyor" olur |
| Zil çalarken **Kapıyı aç** | Kapı açılır, ötekilere "Ali kapıyı açtı" gider |
| **Zil çalınca aç**, sonra aşağıdan zile basmak | Telefon çalmadan kapı açılır, "Zil çaldı, kapı açıldı" bildirimi gelir |
| Diafondan güvenliği arayıp "beni geri ara" demek | Bildirim "Güvenlik arıyor" olur |
| **Cevapla**, sonra basılı tutup konuşmak | Tutarken sesin gider, bırakınca karşıyı duyarsın |

Güvenlik için günlükte `...9002AUDIO...` yerine başka bir sayı görürsen `security` alanını ona göre değiştir: daire kodundan sonraki, son rakamdan önceki kısımdır (`212` + `900` + `2`).

## Zil çalınca aç

Misafir ya da kurye beklerken bir kez basarsın, zil çalınca kapı kendiliğinden açılır.

- 10 dakika bekler, **yalnız ilk zilde ve bir kez** açar, sonra kapanır. İkinci zil her zamanki gibi çalar.
- **+10 dk** uzatır (en çok 60 dakika), **İptal** kapatır. Beklerken kapıyı elle açarsan da kapanır.
- Kapının açıldığı 5 saniye içinde hatta görülmezse telefonlar normal zil gibi çalar. Zili kaçırdıysan sesli "Zil çaldı, kapı açılamadı" bildirimi gelir.
- Duvardaki diafonun kendisi yine çalar, onu susturmaz.
- Sunucu yeniden başlarsa bekleme silinir.

> Zile **kim basarsa** kapı ona açılır. Beklediğin kişi yakındayken başlat.

## Nasıl davranıyor

- **Aynı anda tek kişi konuşur.** Tutarken karşıyı duymazsın, diafonun kendi tuşu da öyle çalışır.
- Çalmanın ilk 2-3 saniyesinde diafon kısa basışı yok sayabiliyor. O yüzden kart, diafon hatta "açtım" diyene kadar tuşu basılı tutar.
- Cevap veren olmazsa bildirim en çok üç kez çalar, sonunda "Cevaplanmadı" yazar.
- Sokağı dinlerken hat yaklaşık 20 saniye sonra kendiliğinden kapanır. Bu diafonun kendi davranışı.

Buraya kadar her şey çalışıyorsa ESP32'nin elektriğini kalıcı yap: [prizden ya da diafonun hattından](9-kalici-besleme.md).

Sıradaki: [iPhone uygulaması](6-iphone.md)
