# keepsort kullanım kılavuzu

keepsort, Downloads (İndirilenler) gibi birikmiş bir klasörü düzenler. Dosyaları kategori klasörlerine ayırır ve sonunda hiçbir şeyin kaybolmadığını kanıtlar. Ayrıntılar için [nasıl çalışır ve test senaryoları](nasil-calisir-ve-testler.md) belgesine bakılabilir.

## Güvenlik sözü
- keepsort hiçbir dosyayı silmez veya üzerine yazmaz. Yalnızca taşır; taşıma aynı disk içinde yapıldığı için kopyalama değil, anlık yeniden adlandırmadır.
- Taşıma sayısı yazılıp onaylanmadan hiçbir şey taşınmaz.
- Her taşıma bir günlüğe yazılır. Geri al her şeyi eski yerine koyar. Doğrula, her dosyanın olması gereken yerde ve değişmemiş olduğunu denetler.
- Kısayollar (simgesel bağlar) izlenmez; olduğu yerde kalır.
- keepsort çevrimdışı çalışır. Dosya adlarını içeren birkaç dosya yazar ("Çalışma klasörü" bölümüne bakılabilir).

## Kurulum ve ilk açılış
Henüz hazır bir indirme yok. Uygulama kaynaktan derlenir: `App/Keepsort.xcodeproj` Xcode'da açılır ve **Keepsort** şeması çalıştırılır (macOS 13 veya üzeri). Ayrıntılar README'de. Uygulama korumalı alanda (sandbox) çalışır: yalnızca seçilen klasörleri okuyabilir ve içlerinde taşıma yapabilir; seçimler hatırlanır.

İlk açılışta **Hazırlık** ekranı gelir. Uygulama her zaman temiz açılır: önceki planları veya bitmiş taşımaları göstermez, yalnızca yarım kalmış bir çalıştırmayı gösterir ("Yarım kalan çalıştırmalar" bölümüne bakılabilir). Yarım kalan bir çalıştırma yoksa klasör seçimleri de unutulur. Dil ve görünüm, kenar çubuğunun sol altındaki **Ayarlar**'dadır (keepsort menüsü, Ayarlar… veya ⌘, ile de açılır): **Dil** için Sistem, English veya Türkçe; **Görünüm** için Sistem, Açık veya Koyu seçilir. İkisi de hemen uygulanır.

## Adım adım klasör düzenleme
Kenar çubuğunda aşamalar vardır: **Hazırlık**, **İnceleme**, **Uygula**, **Doğrula**. İnceleme ve Uygula bir taramadan sonra, Doğrula bir şey taşındıktan sonra açılır.

### 1. Hazırlık
1. **Düzenlenecek klasör** satırında **Seç…** düğmesine tıklanır (veya klasör alana sürüklenir) ve klasör seçilir.
2. **Düzenleme biçimi** altında **Bu klasörün içinde alt klasörler** (aynı klasörün içinde düzenler) ya da **Başka bir klasör** seçilir. İkincisinde **Ayrılan dosyaların taşınacağı yer** görünür; düzenlenen klasörün dışında, aynı diskte bir klasör seçilmelidir.
3. İsteğe bağlı, yalnızca yerinde düzenlemede: **Dışarıda bırakılacak adlar (virgülle ayrılmış)** adı yazılan öğeleri yerinde bırakır; **Yalnızca şundan eski öğeler (gün)** daha yeni öğelere dokunmaz.
4. **Tara** düğmesine tıklanır. Tarama yalnızca okur; hiçbir şey taşınmaz. **Vazgeç** taramayı durdurur ve hiçbir şeyi değiştirmez.

Alanların altındaki iletiler neyin düzeltileceğini söyler; örneğin hedefin düzenlenen klasörün içinde olamayacağı. Her şey geçerli olana kadar **Tara** devre dışı kalır.

### 2. İnceleme
İnceleme planı gösterir: neyin nereye gideceği ve nedeni. Sütunlar: **Ad**, **Gideceği yer**, **Neden**, **Boyut**. Satırlar gruplanır:
- **Göz atılması gerekenler**: önce bakılması gereken klasörler, kimlik bilgisi gibi dosyalar içeren klasörler, adı kullanımda olduğu için yeniden adlandırılan dosyalar ve atlanan öğeler.
- **Belgeler**, **Medya**, **Arşivler**, **Yükleyiciler**, **Uygulamalar**: dosya türüne göre.
- **Kopyalar**: başka bir dosyanın birebir kopyası; asıl dosya kendi grubunda kalır.
- **Gizli dosyalar**: anahtar, sertifika veya jeton gibi görünen dosyalar; korumalı `_secrets` klasörüne gider.
- **Diğer**: bilinen bir türü olmayan her şey.

Araçlar: **Göster** (süzgeç), **Sırala**, **Grupla**, ada göre arama, ayrıntı bölmesi, dosyayı önizlemek için **Hızlı Bakış** (⌘Y) ve bağlam menüsünde **Finder'da göster**.

Öğeleri başka bir yere göndermek için seçilip **Hedefi değiştir…** kullanılır: bir **Klasör** seçilir; başka bir klasöre düzenlenirken **Yeni alt klasör (isteğe bağlı)** alanı da doldurulabilir. Kimlik bilgisi gibi dosyalar yalnızca `_secrets` klasörüne gidebilir. **Önerilene dön** değişikliği geri alır. Değiştirilen satırlarda kalem simgesi görünür. Üçgen simgeli satırda sorun vardır; alttaki çubuk kaç sorun olduğunu söyler, **Sorunları göster** bunları listeler. Tüm sorunlar giderilene kadar Uygula kullanılamaz.

### 3. Uygula
**Uygula** aşamasına geçilip **Uygula…** düğmesine tıklanır. Bir özet taşıma sayısını, toplam boyutu ve türlere göre sayıları gösterir. Gösterilen sayı **Taşıma sayısı** alanına yazılır ve **Taşı** düğmesine tıklanır. İlerleme gösterilir; **Durdur** taşımalar arasında etkili olur, bu yüzden yarım kalmış bir taşıma olmaz.

### 4. Doğrula
**Doğrula** aşamasına geçilip **Doğrula** düğmesine tıklanır. keepsort her dosyanın hedefte veya hâlâ kaynakta olduğunu ve içeriğin değişmediğini denetler. "Doğrulama başarılı." her şeyin yolunda olduğu anlamına gelir. Aksi halde sorunlar listelenir; tam liste `verify-report.csv` dosyasındadır.

### 5. Geri al
**Doğrula** aşamasında **Geri al…** düğmesine tıklanır, gösterilen sayı yazılır ve **Geri al** düğmesine tıklanır. Her şey eski yerine döner. Geri dönemeyen bir öğe (örneğin aynı adlı bir şey yeniden oluşmuşsa) olduğu gibi bırakılır, günlük korunur ve hangi öğelerin kaldığı gösterilir. Kullanıcının sildiği veya taşıdığı bir dosya geri gelemez; rapor onu taşındığı yerde bulunamadı diye listeler, geri kalanlar geri alınır. Listelenen önceki çalıştırmalar, geçerli **Çalışma klasörü**ne aittir. Neden giderilip Geri al yeniden çalıştırılabilir.

## Yarım kalan çalıştırmalar
Bir çalıştırma durursa (hata, kapatılan uygulama, elektrik kesintisi) biten her taşıma zaten günlüktedir. Uygulama açıldığında Hazırlık "Önceki bir çalıştırma … taşımadan sonra durdu" der. **Sürdür veya geri al…** düğmesi Uygula'yı açar. **Sürdür…** işi bitirir; **Geri al…** olanları tersine çevirir. Günlük kaybolmasın diye, çalıştırma bitirilene veya geri alınana kadar tarama engellenir. Tamamen bitmiş bir çalıştırma, uygulama kapatılıp açıldıktan sonra güncel çalıştırma olarak sunulmaz: günlüğü bir sonraki açılışta `moves.completed-<zaman>.log` olarak yeniden adlandırılır (silinmez, saklanır) ve **Doğrula** içinde **Önceki çalıştırmalar** altında listelenir (en yeni 20; tarih, öğe sayısı ve kaynak klasörle). Oradan herhangi biri için **Geri al…** seçilebilir; doğrulama yalnızca güncel çalıştırma için yapılır. Doğrulama isteniyorsa önce o yapılmalıdır.

## Yerinde düzenleme veya başka klasör
- **Bu klasörün içinde alt klasörler**, kategori klasörlerini (`dmg`, `pkg`, `zip`, `doc`, `media`, `app`, `other`, `_duplicates`, `_secrets`) klasörün içinde oluşturur. Yalnızca üst düzeye bakılır. Gizli öğeler, yarım kalan indirmeler ve kategori klasörlerinin kendisi yerinde kalır. İncelemede alt klasör seçilemez.
- **Başka bir klasör**, kategori klasörlerini hedefin içine koyar. Üst düzeydeki her şey taşınır; gizli öğeler de dahildir.

## Çalışma klasörü
Tarama sonuçları ve günlükler **Çalışma klasörü** içinde durur: `manifest.csv` (bulunanlar), `plan.csv` (plan), `moves.log` (her taşıma), `verify-report.csv` ve bir `.lock` dosyası. Biten çalıştırmalar `moves.completed-*.log` ve `moves.undone-*.log` dosyalarını bırakır. Varsayılan olarak uygulamanın kendi kapsayıcısındadır; **Değiştir…** başka bir klasör seçer, **Varsayılanı kullan** geri döner. Düzenlenen klasörün dışında olmalıdır. Bu dosyalar dosya adlarınızı içerir; paylaşılmamalıdır.

## Sorular ve sınırlar
- **Kopyaları siler mi?** Hayır. Kopyalar `_duplicates` klasörüne taşınır; ne yapılacağına kullanıcı karar verir.
- **Hedef neden aynı diskte olmalı?** Taşımanın yeniden adlandırma olması için. Başka disk, kopyalayıp silmek demektir; keepsort bunu hiç yapmaz.
- **Yanlış ayar kullanıldı.** Geri al her şeyi eski yerine koyar; sonra yeniden taranır.
- **Kategoriler değiştirilebilir mi?** Henüz değil; yerleşiktir.
- **Kategori adıyla aynı adlı bir klasör** (örneğin `zip`), başka bir klasöre düzenlenirken klasör olarak taşınır.
- Kopyalar yalnızca bu çalıştırmada taşınan dosyalar arasında aranır.
- Uygulama erken aşamada bir yazılımdır; imzalı veya noter onaylı değildir, bu yüzden indirilen bir kopya macOS tarafından engellenir.
