[English](../guide/1-parts-and-safety.md) | **Türkçe**

# 1. Malzemeler ve güvenlik

## Malzemeler

| Ne | Kaç tane | Not |
|---|---|---|
| ESP32-S3 geliştirme kartı | 1 | DevKitC-1 düzeninde, iğneleri lehimli gelen. Klasik ESP32 olmaz: GPIO 6-11 kullanılamıyor |
| 1K direnç | 2 | 1/4 W, hepsi |
| 100 Ω direnç | 1 | |
| 22K direnç | 4 | |
| 4.7K direnç | 2 | |
| 100K direnç | 1 | |
| Dişi-dişi jumper kablo | 8 | Bir ucu kesilip lehimlenir, dişi ucu ESP32'ye takılır |
| Isıyla daralan makaron ya da bant | biraz | |
| USB kablo ve powerbank ya da 5 V telefon adaptörü | 1 | İlk kurulum için. Adaptörün fişi iki uçlu (topraksız) olsun |

ESP32 sonradan prizden de beslenebilir, diafonun kendi 24 V hattından da. İkincisi için birkaç parça daha gerekir, listesi [9. bölümde](9-kalici-besleme.md). Tek seferde sipariş vereceksen şimdi bak.

Aletler: ince uçlu havya, ince lehim teli, multimetre. Lehim yaparken kartı sabitleyen bir tutucu işi çok kolaylaştırır.

Bunların dışında evde sürekli açık bir bilgisayar (Raspberry Pi, mini PC, NAS) gerekir: sunucu orada çalışır.

Renk kodları (dört bantlı):

| Değer | Bantlar |
|---|---|
| 100 Ω | kahverengi, siyah, kahverengi |
| 1K | kahverengi, siyah, kırmızı |
| 4.7K | sarı, mor, kırmızı |
| 22K | kırmızı, kırmızı, turuncu |
| 100K | kahverengi, siyah, sarı |

Beş bantlı dirençlerde sıra farklıdır, multimetreyle ölçmek en kolayı.

## Üç kural

1. **Lehim yaparken diafon duvar soketinden, ESP32 beslemeden çıkık olsun.** İkisi de.
2. **ESP32 diafona bağlıyken ve diafon duvardayken ESP32'yi bilgisayara takma.** Powerbank ya da fişi iki uçlu bir telefon adaptörü kullan. Bilgisayar, evin toprağı ile binanın hattını birbirine bağlar.
3. **Soketteki 1-8 numaraları birbirine değdirme.** Binanın ortak hattı. Temel kurulumda dokunduğumuz tek bacak 7 numara (gri), o da iki tane 22K üzerinden. Diafonun hattından besleyeceksen 1 ve 4 de eklenir, sigorta ve dirençle.

Gerilimler düşük (en fazla 24 V), çarpmaz. Havya ise yakar: ucunu standına koy, yanarsan 20 dakika serin suya tut.

## Diafonu açma

1. Üniteyi duvardaki askısından çıkar, arkadaki 10'lu soketi çek.
2. Arka kapağın vidalarını sök, kapağı yavaşça kaldır. Hoparlör kapağa bağlıdır, mavi ve kırmızı kablosu karta gider: kopartma.
3. Kartı **tuşlar yukarı gelecek** şekilde çevir. Rehberdeki bütün resimler bu duruştadır.
4. Kartın üstünde **A513_R8** yazıyor mu, bak. Başka bir şey yazıyorsa resimlerdeki noktalara güvenme, önce ölç.

Sıradaki: [Sunucu](2-sunucu.md)
