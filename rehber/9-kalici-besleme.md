[English](../guide/9-permanent-power.md) | **Türkçe**

# 9. Kalıcı besleme

Önce her şeyi powerbank ya da USB adaptörle çalıştır ([4](4-kablolar.md) ve [5. bölüm](5-ilk-deneme.md)). Çalıştığını gördükten sonra buradaki iki yoldan **birini** seç.

| | A. Prizden | B. Diafonun 24 V hattından |
|---|---|---|
| Ne ister | Yakında bir priz | Lehim ve multimetre |
| Görünen kablo | Prize kadar bir USB kablo | Yok |
| Binanın hattına yük | Yok | Az da olsa var |
| Risk | Yok denecek kadar az | Yanlış lehim ortak hattı kısa devre yapabilir |

**Yakında priz varsa A'yı seç.** B, diafonun çevresinde priz olmayanlar ve kablo görünsün istemeyenler için.

![Kalıcı beslemenin iki yolu](resim/besleme.svg)

## A. Prizden

1. En az 1 A veren, **iki uçlu (topraksız) fişi olan** sıradan bir 5 V USB telefon adaptörü al. Topraklı adaptör ya da bilgisayar kullanma: binanın hattını evin toprağına bağlar.
2. Diafonu duvara tak, sonra ESP32'yi USB kabloyla adaptöre tak.
3. `python tools/check.py --tr` çalıştır, bütün satırlar `TAMAM` olmalı.

Dinlerken uğultu duyarsan başka bir adaptör dene.

## B. Diafonun 24 V hattından

Diafonun soketinde sürekli 24 V var (bizde 23,3 V ölçüldü). Bir voltaj düşürücü bunu 5 V'a çevirir.

> **Bu hat bütün dairelerin ortağıdır.** Sigortayı ve direnci atlama: bir şey ters giderse hat değil sigorta gider. Hattın ne kadar yük kaldırdığını bilmiyoruz. Bizde tek bir ESP32 sorun çıkarmadı; aynı hatta başka cihaz besleme.

### Malzemeler

| Ne | Not |
|---|---|
| 5 V voltaj düşürücü | Girişi en az 9-36 V, çıkışı **sabit 5 V**. Biz USB çıkışlı HW-272 kullandık |
| 500 mA cam sigorta (5x20 mm) ve kablolu yuvası | Hattı korur |
| 10 Ω direnç, 1/4 W | İlk takışta çekilen akımı sınırlar |
| 1N5819 diyot | Ters bağlantıda kartı korur |
| Kablo ve makaron | |

Ayarlı bir düşürücü alırsan ESP32'yi bağlamadan **önce** çıkışını 5 V'a ayarla. HW-272'nin girişinde kondansatör var; seninkinde yoksa girişine 100 µF 50 V bir kondansatör ekle.

### 1. Masada hazırla

Diafon duvardan çıkık, hiçbir yerde elektrik yok.

1. **Kırmızı hat**, uç uca: kablo, sigorta yuvası, 10 Ω, diyot. Diyotun **çizgili ucu düşürücüye** bakar. Lehim yerlerini makaronla kapat. Sigortayı daha takma.
2. Diyottan çıkan ucu düşürücünün `IN+`, ayrı bir siyah kabloyu `IN-` girişine vidala.
3. **5 V çıkışı:** düşürücünün USB yuvasına ESP32'nin USB kablosunu takabilirsin, lehim gerekmez. Yer darsa iki kablo lehimle:

![Düşürücünün 5 V çıkışı](resim/besleme-dusurucu.jpg)

### 2. Diafonun soketine lehimle

![24 V'un alındığı iki bacak](resim/besleme-soket.jpg)

1. Kırmızı hattın boş ucu **1. bacağa**, siyah kablo **4. bacağa**. Az lehim, havya en çok 2-3 saniye.
2. Üçüncü bacak da GND'dir ama **onu kullanma**: yanındaki ikinci bacak +24 V'tur, lehim taşarsa hat kısa devre olur.

### 3. Elektrik vermeden ölç

Multimetre diyot (öten) kademesinde, sigorta takılı, diafon hâlâ duvardan çıkık:

| Nereden nereye | Görmen gereken | Değilse |
|---|---|---|
| 1. bacak, 4. bacak | Ötmez | **Dur.** Lehim köprüsü var, temizlemeden duvara takma |
| 4. bacak, ESP32'nin GND'si | Öter | Siyah kablonun lehimi tutmamış |
| Kırmızı prob kırmızı hattın diafon ucunda, siyah prob `IN+`'da | 150-450 arası bir sayı (bizde 190) | Hiç değişmiyorsa sigorta takılı değil, bir lehim tutmamış ya da diyot ters |
| Düşürücünün 5 V ucu, GND | Sürekli ötmez | Çıkış kısa devre, USB bacaklarındaki lehime bak |

1 ile 2'nin arası öter, bu normal: ikisi de +24 V.

### 4. Sırayla elektrik ver

1. ESP32 düşürücüye **bağlı değilken** diafonu duvara tak.
2. Multimetre DC 20 V kademesinde, düşürücünün çıkışını ölç: **4,9-5,2 V** olmalı (bizde 5,03 V). Artı ile eksinin hangi uçta olduğunu da burada gör.
3. Diafonu duvardan çıkar. Düşürücünün 5 V'unu ESP32'nin `5V` iğnesine (bazı kartlarda `5Vin` yazar), GND'yi yanındaki `GND` iğnesine tak (USB kablo kullanıyorsan yalnız kabloyu tak).
4. Diafonu geri tak. ESP32'nin ışığı yanar, yarım dakika içinde sunucunun günlüğünde `ESP32 connected` yazar.
5. `python tools/check.py --tr` çalıştır.

> **`5V` iğnesinden beslenen ESP32'yi USB ile bilgisayara, adaptöre ya da powerbank'e takma.** İki kaynak birbirine bağlanır. Yazılımı kablosuz yükle (`sh tools/upload.sh`); USB şartsa önce diafonu duvardan çıkar ve `5V` kablosunu ayır.

### Nereye sığar

HW-272 ve sigorta yuvası, ünitenin arkasındaki duvar boşluğuna sığmayacak kadar kalın olabilir. O zaman ünitenin altına, kablo kanalı ya da küçük bir kutunun içine koy. Metal yerleri birbirine değmesin diye her parçayı ayrı ayrı bantla.

## İki yolda da

`settings.json` içinde `"notifyOffline": true` olsun: ESP32 durursa haberin olur.

Takılırsan: [Sorun giderme](sorun-giderme.md)
