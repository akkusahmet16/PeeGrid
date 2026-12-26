# PeeGrid · Ürün ve geliştirme raporu

26 Aralık 2026 · v1.0

## 1. PeeGrid · Tek tablo, iki hedef

Arkadaşlarınla haftanın her dakikasını sarıya boya. Son hücreyi doldurduğunuzda kazanacağınız şey, yıllar sonra bile anlatacağınız bir saçmalık.

### Kullanıcıya verilen söz

Uygulamayı aç, “İşedim”e dokun ve çık. Kayıt kişisel tablona ve paylaşımın açık olduğu bütün özel tablolara aynı anda yansır. Her tablonun iki ayrı tamamlama başarımı vardır. Tablo oluştururken oyun modu seçilmez.

| Hedef|Tamamlanma koşulu |
|---|---|
| Günün tamamı|Saat ve dakika bazında 1.440 farklı dakika. Hangi gün olduğu önemli değildir. |
| Haftanın tamamı|Pazartesi 00.00’dan pazar 23.59’a kadar 10.080 farklı gün ve dakika birleşimi. |

### Neden arkadaş grubu?

Tek başına yüzlerce hücre doldurmak zaman alır. Arkadaş grubunda sabah erken kalkan biriyle gece çalışan biri aynı tabloya farklı saatlerde katkı verir. İlk hafta ölçmek istediğimiz davranış, arkadaşının doldurduğu bir hücreyi görüp tekrar tabloya dönmendir.

### Kapsamı nasıl okuyacağız?

Kesin ürün kararları tek dokunuş, manuel giriş, özel arkadaş tabloları, ortak kayıt, sarı yoğunluk, kalıcı ilerleme ve iki başarımdır. PeeGrid çalışma adıdır. Diğer uygulama ayrıntıları, ilk denemede kullanılacak varsayılanlardır.

> İlk testin sorusu şu. İlk günün şakası geçtikten sonra arkadaşlar birbirlerine hatırlatmadan kayıt girmeye devam edecek mi?

## 2. Bir dakika nasıl sayılır?

Örnekte iki kişi aynı özel tabloya farklı günlerde saat 14.37’de kayıt giriyor. Haftalık görünümde iki hücre, günlük görünümde tek hücre boyanıyor.

### Örnek tablonun adım adım durumu

| İşlem|Günlük ve haftalık sonuç |
|---|---|
| Pzt 14.37 · Ahmet|İlk kayıt. Günlük 1 / 1.440, haftalık 1 / 10.080. |
| Sal 14.37 · Ece|Günlük 1’de kalır, yoğunluk 2 olur. Haftalık 2’ye çıkar. |
| Sonraki pzt · 14.37|Günlük yoğunluk 3, pazartesi yoğunluğu 2 olur. İki hedefin dolu hücre sayısı da değişmez. |
| Ece kaydı siler|Salı boşalır. Günlük 1, haftalık 1 olur. Pazartesi iki kayıtla dolu kalır. |

### İki ana başarım

Her tablo için “Günün Tamamı” ve “Haftanın Tamamı” ayrı tutulur. Pazartesi veya gece yarısı sıfırlama yoktur. Bir hedef ilk kez tamamlandığında o tabloda kutlama gösterilir. Silme sonrası oran düşerse rozet pasifleşir. Yeniden dolunca aktifleşir, kutlama tekrarlanmaz.

> Haftalık %100 ise günlük de %100’dür. Tersi gerekmez. Sadece pazartesinin tüm dakikaları doluysa günlük %100, haftalık %14,29 olur.

## 3. Sayacın tek doğrusu

Tablonun küçük bir yüzdesi doluyken tek bir yeni hücre bile görünür olmalı. Her göstergede dolu hücre sayısı, toplam ve yüzde birlikte yazılır.

### Zaman ve hücre adresi

Kayıt anındaki yerel saat esas alınır. Gün dizisi pazartesi 0, pazar 6 olacak şekilde sabittir. Saniye aşağı yuvarlanır. 14.37.59 hâlâ 14.37 hücresidir.

| Alan|Formül ve örnek |
|---|---|
| Günlük indis|60 × saat + dakika. 14.37 için 877, aralık 0–1.439. |
| Haftalık indis|1.440 × gün + günlük indis. Salı 14.37 için 2.317, aralık 0–10.079. |
| Yoğunluk|O hücrede görünen geçerli kayıt sayısı. Günlük yoğunluk yedi günün aynı dakikadaki toplamıdır. |
| İlerleme|100 × sıfırdan büyük hücre sayısı / hedef. İki ondalığa yuvarla. Tamamlanmayı tamsayı eşitliğiyle belirle. |

### Yerel zaman korunur

Bursa’da salı 14.37’de girilen kayıt, Berlin’de açılınca da salı 14.37 hücresinde kalır. Farklı ülkelerde aynı anda basan iki kişi farklı yerel hücreleri boyayabilir. UTC anı, zaman dilimi kimliği ve o andaki UTC farkı saklanır.

Manuel girişte tarih, saat ve zaman dilimi seçilir. Yaz saati geçişinde var olmayan saat reddedilir. İki kez yaşanan bir saat için UTC farkı seçtirilir. İki gerçek kayıt aynı yerel hücreye denk gelirse yoğunluk artar.

> Her tablo için günlük dolu sayısı ≤ haftalık dolu sayısı ≤ 7 × günlük dolu sayısı. İki görünümdeki yoğunluk toplamları daima eşit olmalı.

## 4. Uygulamayı aç, dokun, çık

İlk sürüm iOS ve TestFlight için hazırlanır. Üç sekme yeterli. Konum izni, harita sekmesi ve konum verisi bu sürümde yer almaz.

### 01   Ana ekran

Üstte gün ve yerel saat, ortada büyük sarı “İşedim” butonu, altında “Geçmiş kayıt ekle” bulunur. Butondan önce “Kişisel + 2 tablo” satırı görünür. Dokununca hedef tablolar ve paylaşım anahtarları açılır. En altta kişisel ilerleme ve son kayıt vardır.

İlk açılışta hesap açmadan kişisel kayıt girilebilir. İlk kayıt öncesi boş durum “İlk dakikanı boya” der. Zorunlu tanıtım turu yoktur. Arkadaş eklerken Apple ile giriş ve takma ad istenir. Yerel kayıtlar açık onayla kişisel hesaba taşınır.

### 02   Tablolar

Kişisel tablo sabit ilk sıradadır. Her ortak tablo kartında ad, üye sayısı ve iki sayaç yer alır. Sağ üstteki artı düğmesi ad ve arkadaş seçimi ekranını açar. Mod seçimi yoktur. Son bakılan tablo hatırlanır, kayıt hedefleri bundan etkilenmez.

### 03   Profil

Arkadaşlar, bekleyen istekler, kayıt geçmişi, iki başarım, paylaşım ayarları, engellenenler, çıkış ve hesap silme burada bulunur. Bir arkadaşın kişisel geçmişi veya başka grup üyelikleri gösterilmez.

### Kayıt geri bildirimi

Başarılı yerel yazımda kısa titreşim ve 8 saniye boyunca “14.37 kaydedildi · Geri al” gösterilir. Sunucu onayından sonra sonuç tablo bazında güncellenir. “2 tabloda yeni dakika” ifadesi yalnızca yeni haftalık hücre açılan tablo sayısını verir.

> Örnek hata metni “Telefona kaydedildi. 2 tablo bağlantı bekliyor.” Kullanıcıdan tekrar basması istenmez.

## 5. 10.080 hücreyi okumak

Haftalık tablo ana görünüm. Üstte iki kalıcı ilerleme satırı var. Günlük satırına dokunmak aynı kayıtların günlere göre birleştirilmiş görünümünü açar.

### Haftalık tablo

İlk açılışta 7 gün sütunu ve 24 saat satırı görünür. Her saat kutusunda o saatin 60 dakikasından kaçının dolduğu yazılır. Renk doluluk oranını gösterir. Bir saate dokununca 7 sütunlu, 60 dakikalık ayrıntı açılır. Komşu saatlere kesintisiz kaydırılır.

Gün başlıkları ve sol saat sütunu sabit kalır. “Şimdi” düğmesi cihazın gününe ve dakikasına döner. Boş bir hücreye dokunmak yalnızca ayrıntı açar. Tabloda gezinirken kayıt oluşturulmaz.

### Günlük görünüm

24 satır × 60 sütunluk küçük haritada satır saati, sütun dakikayı gösterir. Bir saate dokununca 6 satır × 10 sütunluk okunabilir dakika seçicisi açılır. Bir dakikanın ayrıntısında yedi günün katkıları ayrı listelenir.

| Dakika yoğunluğu|Açık tema renkleri |
|---|---|
| 0 ve 1 kayıt|Boş gri #E5E5EA ve açık sarı #FFF4B8. |
| 2–3 ve 4–6 kayıt|Sarı #FFE55C ve ana vurgu #FFD60A. |
| 7–10 ve 11+ kayıt|Koyu sarı #FFB800 ve kehribar #D98B00. |

### Okunabilirlik

Renk skalası her tabloda sabittir. Ayrıntıda sayı görünür. VoiceOver örneği “Salı, 14.37, iki kayıt”. Büyük yazıda tablo yerine saat listesi sunulur. Koyu temada boş alan koyu gri olur. Hareket azaltma açıkken sıvı animasyonu kaldırılır.

> İlk tasarım kontrolü küçük ekranlı bir iPhone’da yapılır. Kullanıcı yakınlaştırmadan iki ilerlemeyi okuyabilmeli ve tek elle kayıt girebilmelidir.

## 6. Kim neyi görebilir?

Tablolar yalnızca davetle açılır. Arkadaşlık ve tablo üyeliği ayrı izinlerdir. Birini arkadaş olarak eklemek kayıtlarını paylaşmaz.

### Davet akışı

Tam kullanıcı adıyla arkadaş isteği gönderilir. Karşı taraf kabul edince tablo sahibi arkadaşını davet edebilir. Davette tablo adı, mevcut üyeler, katılım sonrası otomatik paylaşım ve ayrılırken isimsiz sayıların kalacağı açıklanır.

Kabul eden üye mevcut tablonun geçmişini görür. Kendi eski kayıtları aktarılmaz. Sonradan girdiği manuel kaydın olay zamanı katılımdan önceyse o gruba gitmez. Yeni üyelerin geçmişi görebileceği, tablo oluştururken açıkça belirtilir.

| İşlem|Uygulanacak kural |
|---|---|
| Paylaşımı durdur|Eski paylaşımlar kalır. Kapalı dönemdeki olaylar açınca geri gönderilmez. Diğer tablolar etkilenmez. |
| Kaydı sil|Kişisel kaydı ve hâlen bağlı tüm grup paylaşımlarını kaldır. Diğer üyelerin kayıtlarına dokunma. |
| Ayrıl veya çıkarıl|Erişim kapanır. Geçmiş katkıların sadece haftalık hücre başına sayıları kalır. Kişisel geçmiş korunur. |
| Tekrar katıl|Yeni üyelik başlar. Eski sayılar isme bağlanmaz. Eski kayıtlar tekrar içeri alınmaz. |
| Sahip ayrılırsa|Önce sahipliği kabul eden bir üyeye devret. Son üyeyse tabloyu ayrıca onayla sil. |

### Arkadaşlıktan çıkarma ve engelleme

Arkadaşlıktan çıkarmak ortak üyelikleri değiştirmez. İşlem öncesi ortak tablolar listelenir. Engelleme yeni istekleri durdurur. Mevcut ortak tablolarda kullanıcıya ayrılma veya sahipse karşı tarafı çıkarma seçeneği sunulur.

> Ayrılma metni “Adın ve kayıt tarihlerin silinecek. Doldurduğun dakikalar tabloda kalacak. Bu işlem geri alınamaz.”

## 7. İsim silinir, hücre kalır

Ayrılan üyenin eski kayıtlarına “Anonim” etiketi yapıştırmak yeterli olmaz. Grupta yalnızca hücre başına toplam katkı sayısı tutulur.

### Örnek · Salı 14.37

Ece’nin iki, Ahmet’in bir kaydı olsun. Ece ayrılınca hücrede “Ahmet · 1 kayıt” ve “Eski üyeler · 2 kayıt” görünür. Yoğunluk 3 kalır. Ahmet kendi kaydını silerse yoğunluk 2 olur. Ece’nin kişisel tablosunda iki kaydı da durur.

### Sunucuda tek işlem

1. Üyeliği kilitle ve yeni paylaşımları durdur. O üyeliğin görünür kayıtlarını haftalık hücreye göre grupla. İptal edilmiş kayıtları dahil etme.

2. Sonuçları tablo ve hücre anahtarıyla ortak toplama ekle. Bu toplamda kullanıcı, üyelik, kaynak kayıt, tarih veya ayrı bir ayrılma kimliği saklama.

3. O üyeliğin paylaşım bağlantılarını ve grup içindeki kişisel etkinlik ayrıntılarını kaldır. Üyeliği kapat. İşlem yarıda kalırsa bütün adımları geri al. Tekrar gelen ayrılma isteği sayıları ikinci kez artırmamalı.

4. Tablo sürümünü artır. Diğer cihazlar yenilendiğinde eski isimli satırları kaldır. Çevrimdışı cihazlarda eski grup ayrıntılarını göstermemek için isimli geçmişi kalıcı önbelleğe alma.

### Silme ve sınırlar

Ayrıldıktan sonra kişisel kayıt silinirse artık bir kişiye bağlanamayan grup toplamı değişmez. Hesap silme ekranında da bu sonuç açıklanır. Hesap silmede üyelikler aynı işlemden geçer. Sahip olunan tablolar için devretme veya silme seçimi sunulur.

> İsimsiz toplam mutlak anonimlik garantisi vermez. İki kişilik grupta kalan kişi eski katkının kime ait olduğunu tahmin edebilir. Bu sınır davette açıkça yazılmalı.

## 8. Bir kayıt, birden çok tablo

Önerilen yapı SwiftUI arayüzü, SwiftData yerel deposu ve Supabase üzerinde PostgreSQL. İlk çalışan parça sunucusuz da test edilebilen bir Swift hesaplama modülü.

### Veri sözlüğü

| Varlık|Temel alanlar ve kısıtlar |
|---|---|
| profiles / friendships|Kullanıcı kimliği, benzersiz takma ad. Sıralanmış kullanıcı çifti için tek istek, durum ve gönderen. |
| grids / invites|Özel tablo kimliği, ad, sahip, sürüm. Davet tablo ve alıcıya bağlıdır. Yalnızca alıcı bir kez kabul eder. |
| memberships|Üyelik kimliği, tablo, kullanıcı, rol ve katılım anı. Tablo ve kullanıcı başına en fazla bir aktif üyelik. |
| sharing_windows|Üyelik için paylaşımın açık olduğu çakışmayan zaman aralıkları. Başlangıç dahil, bitiş hariç. |
| pee_logs|İstemci UUID’si, sahip, UTC anı, yerel gün ve dakika, saat dilimi, UTC farkı, manuel veya hızlı giriş bilgisi. |
| log_shares|Kayıt ve üyelik bağlantısı. Aynı kayıt ve tablo çifti tekildir. Üyelik ile tablo eşleşmesi doğrulanır. |
| retained_counts|Tablo ve haftalık indis birleşik anahtardır. Sadece pozitif toplam tutulur. Kişi bağlantısı yoktur. |
| celebrations|Tablo, hedef ve ilk kutlama durumu. Kişisel hedeflerde kapsam kullanıcının kendisidir. |

### Okuma modeli

Kişisel görünüm kullanıcının geçerli kayıtlarından türetilir. Grup görünümü etkin paylaşımların hücre sayıları ile eski üyelerin toplamını birleştirir. Günlük görünüm haftalık indislerin 1.440’a bölümünden kalanlara göre toplanır.

> İlk sürümde boş hücreler için veritabanı satırı oluşturma. İstemci dolu hücreleri alıp kalanını sıfırla gösterir. Grup üyelerine kişisel kayıt tablosunu doğrudan açma.

## 9. Bağlantı koparsa ne olur?

Bir dokunuşun sonucu önce cihazda saklanır. Sunucu, gruplara hangi kayıtların yazıldığını onaylar. Kullanıcı bekleyen kayıtları geçmişten izler.

### Yazma sırası

1. Dokunulduğu anda zamanı, kayıt kimliğini ve cihazda paylaşımı açık üyelik kimliklerini sabitle. Kayıt ile gönderim işini tek yerel işlemde oluştur. Yerel yazım başarısızsa başarı titreşimi verme.

2. Aynı kullanıcıya ait aynı gerçek UTC dakikasındaki ikinci kaydı reddet ve var olanı göster. Farklı kullanıcıların aynı dakikadaki kayıtları geçerlidir. Tekrar gönderimde aynı UUID kullanılır.

3. Sunucu kimliği oturumdan alır. Hedefler sadece istemcinin seçtiği üyeliklerdir. Üyelik hâlâ etkin olmalı, olay anı paylaşım aralığında bulunmalı ve eşitleme sırasında paylaşım açık olmalıdır. Uygun olmayan hedef atlanır.

4. Geçerli paylaşımları ve kişisel kaydı tek işlemde yaz. Her hedef için sonuç döndür. Kaybolan yanıt yeniden istendiğinde yeni paylaşım üretme. Üyelik değişmişse eski işlem yeniden erişim vermemeli.

### Geri alma ve düzeltme

Henüz gönderilmemiş kaydı geri almak yerel işi iptal eder. Gönderim başlamışsa aynı kimliğe bağlı silme işi sıraya girer. Sunucu silinen kimliğin tekrar yüklenmesini önler. İlk sürümde yanlış zamanı düzeltmek için silip yeniden girilir.

### Erişim sınırı

Kişisel kayıtlar yalnız sahibine açıktır. Grup ayrıntıları üyeliği sunucuda doğrulayan sınırlı sorguyla döner. Paylaşım silme, üyelik kapatma ve toplam güncelleme sunucuda yapılır. Çıkışta hesaba özel yerel veriler temizlenir.

> Çevrimdışıyken kişisel kayıt çalışır. Davet, üyelik ve paylaşım ayarı değişiklikleri bağlantı ister. Bekleyen kayıt varsa çıkıştan önce eşitleme veya açıkça vazgeçme seçimi sunulur.

## 10. TestFlight öncesi kontrol

Bu liste geliştirmede uygulanacak kabul testleridir. Henüz bir iOS derlemesi üzerinde çalıştırılmadı.

| Senaryo|Beklenen sonuç |
|---|---|
| 01   Sınırlar|Pzt 00.00 → 0 ve 0. Paz 23.59 → 1.439 ve 10.079. Ertesi gün eski kayıtlar korunur. |
| 02   İki görünüm|Pzt ve salı 14.37 → günlük 1, haftalık 2. Sonraki pazartesi 14.37 → sadece yoğunluklar değişir. |
| 03   İki kişi|Aynı dakika iki üye → hücre yoğunluğu 2, dolu hücre 1. Bir kayıt silinince hücre boşalmaz. |
| 04   Çift gönderim|Hızlı çift dokunuş, uygulamayı kapatıp açma ve yanıt kaybı sonrasında tek kişisel kayıt ve hedef başına tek bağlantı. |
| 05   Paylaşım|A ve B açık, C kapalı → kişisel, A ve B artar. C açılınca geçmiş kayıt gelmez. |
| 06   Manuel giriş|Gelecek zaman reddedilir. Üyelik öncesi kayıt o gruba gitmez. |
| 07   Ayrılma|Dolu sayı ve yoğunluk değişmez. İsim ve kesin tarih kaldırılır. Ayrılmayı tekrarlamak toplamı artırmaz. |
| 08   Yetki|Üye olmayan, çıkarılan veya ayrılan hesap bilinen tablo kimliğiyle dahi ayrıntı okuyamaz ve kayıt ekleyemez. |
| 09   Uçuş modu|Kayıt oluştur, geri al, bağlantıyı aç. Hiçbir tabloda iz kalmaz. Beklerken çıkılan gruba yazım yapılmaz. |
| 10   Saat dilimi|Cihazın bölgesini değiştir. Önceki kayıt yerinde kalır. Tekrarlanan yerel saatte farklı UTC dakikaları sayılır. |
| 11   Tamamlama|1.440 günlük ve 10.080 haftalık sınırları yapay verilerle ayrı dene. Silip yeniden doldurmak kutlamayı yinelemez. |
| 12   Kapsam|Temiz kurulumda konum izni istenmez. Mod seçici yoktur. İki ilerleme her tabloda görünür. |

> Yayın engelleri arasında veri kaybı, yetkisiz okuma, mükerrer kayıt ve yanlış ilerleme hesabı var. Bunlardan biri görülürse pilot genişletilmez.

## 11. İlk sürüme giden sıra

İlk çalışan prototipin çıktısı çalışan bir kayıt döngüsü olmalı. Bir düğmeye basıldığında tek kayıt oluşmalı, iki sayaç güncellenmeli ve uygulama kapanıp açılınca durum korunmalı.

| Aşama / tahmin|Teslim ve bitiş koşulu |
|---|---|
| 01   2–3 gün|Swift içinde GridEngine ve zaman dönüşümleri. 10.080 hücreyi dolaşan test, silme ve yoğunluk senaryoları. |
| 02   3–5 gün|Ana ekran, yerel depo, manuel giriş, geçmiş ve geri alma. Uçuş modunda kapatıp açma testi. |
| 03   3–5 gün|Hafta, saat ve günlük görünümler. İki başarım ve VoiceOver etiketleri. Küçük ekranda okunabilirlik testi. |
| 04   5–8 gün|Apple ile giriş, hesap taşıma, arkadaşlar, davet ve üyelik. İki ayrı cihazda ilk ortak hücre. |
| 05   5–8 gün|Sunucu eşitlemesi, çevrimdışı kuyruk, paylaşım aralıkları, ayrılma ve hesap silme. Erişim testleri. |
| 06   3–5 gün|Hataları giderme, TestFlight paketi, davet metni, geri bildirim kanalı ve iki arkadaş grubuyla deneme. |

### Emek ve belirsizlik

Toplam 21–34 tam çalışma günü, günde 6 odaklı saat varsayımıyla 126–204 saat. Haftada 20 saat ayrılırsa yaklaşık 7–11 hafta planlanır. Bunlar tek geliştirici için tahmindir. Dış inceleme ve 30 günlük pilot ayrıca planlanır.

### İlk sürümün dışında

Harita ve konum sonraki sürüme kalır. Widget, Apple Watch, Siri, notlar, emoji, sıralama, yıllık özet, ek rozetler, ücretli özellikler ve Android ilk pilotu bekletmez. İlk arayüz Türkçe olur, metinler çeviriye hazır tutulur.

> İlk geliştirme işi için girdi sabit bir kayıt listesi, çıktı iki yoğunluk dizisi ve iki dolu hücre sayısıdır. Bu hesaplama SwiftUI ve sunucudan bağımsız kalır.

## 12. Şaka bir ay sürüyor mu?

20 iPhone kullanıcısıyla 30 günlük kapalı pilot. Dörder kişilik beş mevcut arkadaş grubu seçilir. Birinci haftadan sonra araştırmacı hatırlatma göndermez.

### Ölçüm planı

Aşağıdaki eşikler pilot için önerilen karar ölçütleridir. Pazar ortalaması veya gerçekleşmiş sonuç değildir. Payda ilk gün davet edilen 20 kişidir. Kurulum yapmayanlar ayrıca raporlanır.

| Ölçüt|İlk karar eşiği |
|---|---|
| İlk değer|İlk 48 saatte en az 15 kişi kayıt girip ortak tabloda başka birinin katkısını görür. |
| İkinci hafta|8–14. günlerde en az 10 kişi iki farklı günde kayıt girer. |
| Son hafta|24–30. günlerde en az 8 kişi iki farklı günde kayıt girer. |
| Grup devamlılığı|Son hafta en az 3 grupta en az 2 farklı üye kayıt girer. |
| Kullanım kolaylığı|İlk denemede en az 16 kişi yardım almadan kayıt girer ve iki ilerleme arasındaki farkı açıklayabilir. |

### Sonuç nasıl yorumlanacak?

Son hafta ve grup eşikleri birlikte geçilirse ikinci pilotta widget denenir. Bireysel kullanım sürüp gruplar dağılırsa davet ve ortak tablo görünürlüğü yeniden tasarlanır. İkisi de zayıfsa harita geliştirmeden önce bırakan beş kişiyle görüşülür.

### Veri ve gelir

Pilot ücretsizdir. Katılımcı onayıyla yalnızca kurulum, ilk ortak görüntüleme ve ilgili dönemlerdeki aktif gün sayısı ölçülür. Analitik servisine kesin işeme saati, konum, arkadaş adı veya hücre kimliği gönderilmez. Raporlama sonrası pilot ölçüm verileri silinir.

> 20 kişilik deneme davranışı anlamaya yarar. Talep ve ödeme isteği henüz doğrulanmadı. Önce arkadaş gruplarının geri döndüğünü gör, ardından ücretli kişiselleştirmeyi ayrı bir testle değerlendir.
