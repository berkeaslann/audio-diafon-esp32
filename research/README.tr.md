[English](README.md) | **Türkçe**

# Araştırma araçları

Günlük kullanımda gerekmez. Başka bir Audio modelinde ya da multimetresiz çalışırken işe yarar. Her klasöre `firmware/diafon/config.h` dosyasının bir kopyasını koyman gerekir. İşin bitince `firmware/diafon` yazılımını geri yükle.

> `key-test` ve `line-capture` tuş komutlarında **anahtar sormaz**: ağındaki herkes kapıyı açabilir. Yalnız deneme sırasında çalıştır.

| Yazılım | Ne için | Yanındaki araç |
|---|---|---|
| `key-test` | İlk deneme: iki tuş kablosu doğru mu, telefondan bas ve gör | `http://diafon-test.local` |
| `line-capture` | Gri hattı ham kaydetmek (40 kHz), tanımadığın bir protokolü çözmek | `record_line.py`, `decode_line.py` |
| `probe` | Mikrofon ve hoparlör ucunu bulmak, üç hattı birden okumak | `find_mic.py` |

`tools/find_speaker.py` (hoparlörün sesli ucunu bulur) asıl yazılımla da çalışır.

## Mikrofon ucunu multimetresiz bulmak

1. `probe` yazılımını yükle. Kablo 1, 2, 3 lehimli, kablo 6 yalnız ESP32'ye takılı, öbür ucu boşta olsun. Kablo 5'in ucunu bantla.
2. ESP32'yi powerbank'e, diafonu duvara tak.
3. `python research/find_mic.py 600` çalıştır.
4. Kablo 6'nın çıplak ucunu iki noktaya sırayla 10'ar saniye değdir. Elektrik varken ucu kaydırma.
5. `idle` sütunu yaklaşık **2400** olan nokta sinyal ucudur, öbürü 0 gösterir. Emin olmak için 2400 gösteren noktadayken diafonun mikrofon deliğine üfle: son sütun büyür.
6. Diafonu duvardan çıkar, 2400 gösteren noktaya lehimle.

## Hattı ham kaydetmek

```sh
python research/record_line.py 600                       # 10 dakika, recordings/ klasörüne
python research/decode_line.py recordings/<dosya>.bin    # 1200 baud mesajları yazar
```
