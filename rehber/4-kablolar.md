[English](../guide/4-wiring.md) | **Türkçe**

# 4. Kablolar, adım adım

Diafon **duvardan**, ESP32 **beslemeden** çıkık. Karta arkadan bakıyoruz, **tuşlar yukarıda**.

![Bütün kablolar](resim/baglanti.svg)

| Kablo | Diafon kartında | Arada | ESP32'de |
|---|---|---|---|
| **1** | Konuşma tuşu, üst nokta | yok | GND |
| **2** | Konuşma tuşu, alt nokta | 1K ile 100 Ω yan yana | GPIO 5 |
| **3** | Anahtar tuşu, alt nokta | 1K | GPIO 6 |
| **4** | Soketin 7. bacağı (gri) | 22K + 22K, sonra 4.7K ile GND'ye | GPIO 7 |
| **5** | Hoparlör fişi, mavi kablonun hizası | 22K + 22K, sonra 4.7K ile GND'ye | GPIO 8 |
| **6** | Mikrofonun 2,4 V olan noktası | 100K | GPIO 9 |

![Kartın üstünde yerleri](resim/kart.jpg)

## Adım 1: Dirençleri masada birleştir

![Dirençleri birleştirme](resim/direncler.svg)

En çok tel olan parça bölücü. Sırası:

![Bölücüyü adım adım yapma](resim/bolucu.svg)

1. Jumper kabloların bir ucunu kes, 5 mm soy. Dişi uç ESP32 tarafında kalır.
2. **Kablo 2:** 1K ile 100 Ω'u yan yana koy, iki uçtan da birbirine dola, lehimle.
3. **Kablo 3:** araya tek 1K.
4. **Kablo 4 ve 5, iki tane yap:** yukarıdaki dört adım. İki 22K uç uca, sondaki uçta hem ESP32'ye giden kablo hem 4.7K, 4.7K'nın öbür ucunda GND kablosu.
5. **Kablo 6:** araya tek 100K.
6. Bütün çıplak yerleri makaronla kapat.

**Multimetreyle kontrol et** (direnç kademesi, daha hiçbir şeye bağlı değilken):

| Kablo | Nereden nereye | Görmen gereken |
|---|---|---|
| 2 | uçtan uca | yaklaşık 91 Ω |
| 3 | uçtan uca | yaklaşık 1 kΩ |
| 4, 5 | diafon ucundan GPIO ucuna | yaklaşık 44 kΩ |
| 4, 5 | GPIO ucundan GND ucuna | yaklaşık 4,7 kΩ |
| 6 | uçtan uca | yaklaşık 100 kΩ |

## Adım 2: Tuşlar (kablo 1, 2, 3)

Önce hangi tuşun arkada hangi noktalara geldiğini bul:

![Öndeki tuşlar ve arkadaki lehim noktaları](resim/on-arka.jpg)

Sonra kabloları lehimle:

![Tuş kabloları](resim/tuslar.jpg)

1. Üst kenarda tuşların lehim noktaları dörtlü gruplar halinde durur. **En soldaki dörtlü konuşma, en sağdaki dörtlü anahtar** (turuncu parçanın yanı).
2. Üst sıra GND, alt sıra sinyaldir.
3. Kablonun ucuna önce biraz lehim al, noktanın üstüne koy, havyayı 2-3 saniye değdir, çek.
4. Kablo 1 → konuşma **üst**. Kablo 2 → konuşma **alt**. Kablo 3 → anahtar **alt**. Anahtarın üst noktası boş kalır.

> Kablo 2'de yalnız 1K kullanma. Konuşma ucunun arkasında yaklaşık 5K var: 1K ile gerilim 0,49 V'ta kalıyor, tuş "tam basılmış" sayılmıyor ve telefondan konuşurken diafonun hoparlörü yüksek sesle ötüyor. 100 Ω ile düzeldi.

## Adım 3: Gri hat (kablo 4)

![Gri kablo](resim/gri.jpg)

1. Beyaz soketin yan tarafında on küçük bacak var. Tuşlar yukarıdayken **1 numara en altta** (kırmızı kablo). Aşağıdan say: **7 numara gri**.
2. Yalnız o bacağa, çok az lehimle. Komşu bacaklara taşmasın: taşarsa lehim fitiliyle al.
3. 22K dirençler **karta yakın** dursun. Kablo ileride bir yere değse bile hat 44K arkasında kalır.

## Adım 4: Hoparlör (kablo 5)

![Hoparlör kablosu](resim/hoparlor.jpg)

1. Kartın `RING SP` yazılı beyaz fişini bul (mavi ve kırmızı kablo giriyor).
2. Fişin arkasındaki iki lehim noktasından **mavi kabloyla aynı hizada olana** lehimle. Kırmızı hizasındaki GND'dir, orada ses yok.
3. Beyaz plastiğe havya değdirme, erir. Fiş yerinde takılı kalır.

## Adım 5: Mikrofon (kablo 6)

![Mikrofon kablosu](resim/mikrofon.jpg)

İki noktadan biri sinyal, öbürü GND. **Hangisi olduğunu ölçmeden lehimleme:**

1. Diafonu duvar soketine tak (ESP32'yi takma).
2. Multimetre DC 20 V kademesinde, siyah uç kablo 1'in noktasında (GND).
3. Kırmızı ucu sırayla resimdeki 1 ve 2 numaralı noktalara değdir. **2,4 V gösteren** sinyal ucudur, öbürü 0 V gösterir.
4. Diafonu duvardan çıkar, kablo 6'yı 2,4 V gösteren noktaya lehimle. Mikrofon ısıya hassastır, havyayı 3 saniyeden uzun tutma.

Multimetren yoksa ESP32 ile de bulunur: [research/README.tr.md](../research/README.tr.md).

## Adım 6: ESP32'ye tak

![ESP32 iğneleri](resim/esp32.svg)

1. Altı kabloyu ve iki 4.7K'nın GND uçlarını tak. Toplam **üç GND** kullanılır, dördüncüsü [diafonun hattından beslersen](9-kalici-besleme.md) lazım olur.
2. Kartta lehim köprüsü kalmadığına büyüteçle ya da telefon kamerasıyla bak.
3. Kabloları karta bantla, çekilince lehimi koparmasın.
4. Hoparlörün fişi takılı mı, bak.

## Adım 7: Elektrik ver ve kontrol et

1. Diafonu **duvar soketine** tak.
2. ESP32'yi USB kabloyla **powerbank'e ya da iki uçlu fişi olan bir telefon adaptörüne** tak. Bilgisayara değil. Diafonun hattından beslemeyi sonraya bırak, önce böyle çalıştığını gör.
3. Bilgisayardan çalıştır:

```sh
python tools/check.py --tr
```

Hiçbir tuşa basmaz, yalnız ölçer. Sağlam bir kurulumda çıktısı:

```
TAMAM  diafonun elektriği     var
TAMAM  5 konuşma tuşu         3017 mV
TAMAM  6 anahtar tuşu         3134 mV
TAMAM  7 gri hat              pull-up ile 299 mV
TAMAM  8 hoparlör             pull-up ile 287 mV
TAMAM  sunucuya giden mesaj   381 gitti, 0 gitmedi
```

Sayılar sende biraz farklı çıkabilir. Bir satırda `BAK` yazıyorsa yanında ne yapacağın da yazar. 7 ve 8 için "tamam", 4.7K'nın sağlam olduğunu gösterir; karttaki lehimin tuttuğunu ilk zilde ve ilk dinlemede görürsün.

Sıradaki: [İlk deneme](5-ilk-deneme.md)
