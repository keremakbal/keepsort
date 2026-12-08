# keepsort kullanım kılavuzu

keepsort, Downloads (İndirilenler) gibi birikmiş bir klasörü düzenler. Dosyaları kategori klasörlerine ayırır ve sonunda hiçbir şeyin kaybolmadığını kanıtlar. Ayrıntılar için [nasıl çalışır ve test senaryoları](nasil-calisir-ve-testler.md) belgesine bakılabilir.

## Güvenlik sözü
- keepsort hiçbir dosyayı silmez veya üzerine yazmaz. Yalnızca taşır; taşıma aynı disk içinde yapıldığı için kopyalama değil, anlık yeniden adlandırmadır.
- Taşıma sayısı yazılıp onaylanmadan hiçbir şey taşınmaz.
- Her taşıma bir kayda yazılır. Geri al her şeyi eski yerine koyar. Doğrula, her dosyanın olması gereken yerde ve değişmemiş olduğunu denetler.
- Kısayollar (simgesel bağlar) izlenmez; olduğu yerde kalır.
- keepsort çevrimdışı çalışır. Dosya adlarını içeren birkaç dosya yazar ("Çalışma klasörü" bölümüne bakılabilir).

## Kurulum ve ilk açılış
`Keepsort-<sürüm>-macos-universal.zip` GitHub Releases sayfasından (ön sürüm) indirilir, zip açılır ve Keepsort.app çalıştırılır (macOS 13 veya üzeri). Kaynaktan derlemek için `App/Keepsort.xcodeproj` Xcode'da açılır ve **Keepsort** şeması çalıştırılır. Ayrıntılar README'de. Uygulama korumalı alanda (sandbox) çalışır: yalnızca seçilen klasörleri okuyabilir ve içlerinde taşıma yapabilir; seçimler hatırlanır.

İlk açılışta **Hazırlık** ekranı gelir. Uygulama her zaman temiz açılır: önceki planları veya bitmiş taşımaları göstermez, yalnızca yarım kalmış bir işlemi gösterir ("Yarım kalan işlemler" bölümüne bakılabilir). Yarım kalan bir işlem yoksa klasör seçimleri de unutulur. Dil ve görünüm, kenar çubuğunun sol altındaki **Ayarlar**'dadır (⌘,): **Dil** için Sistem, English veya Türkçe; **Görünüm** için Sistem, Açık veya Koyu seçilir. İkisi de hemen uygulanır.

## Adım adım klasör düzenleme
Kenar çubuğunda aşamalar vardır: **Hazırlık**, **İnceleme**, **Uygula**, **Doğrula**. İnceleme ve Uygula bir taramadan sonra, Doğrula bir şey taşındıktan sonra açılır.

### 1. Hazırlık
1. **Düzenlenecek klasör** satırında **Seç…** düğmesine tıklanır (veya klasör alana sürüklenir) ve klasör seçilir.
2. **Ayırma yeri** altında **Bu klasörün içine** (aynı klasörün içinde düzenler) ya da **Başka bir klasöre** seçilir. İkincisinde **Ayrılan dosyaların taşınacağı yer** görünür; düzenlenen klasörün dışında, aynı diskte bir klasör seçilmelidir.
3. İsteğe bağlı, yalnızca **Bu klasörün içine** seçiliyken: **Hariç tutulacak adlar (virgülle ayırın)** adı yazılan öğeleri yerinde bırakır; **Şundan eski öğeler (gün sayısı)** o günden yeni öğelere dokunmaz. **Başka bir klasöre** seçiliyken bu iki alan gizlenir: üst düzeydeki her şey taşınır.
4. **Tara** düğmesine tıklanır. Tarama yalnızca okur; hiçbir şey taşınmaz. **Vazgeç** taramayı durdurur ve hiçbir şeyi değiştirmez.

Alanların altındaki iletiler neyin düzeltileceğini söyler; örneğin hedefin düzenlenen klasörün içinde olamayacağı. Her şey geçerli olana kadar **Tara** devre dışı kalır.

### 2. İnceleme
İnceleme planı gösterir: neyin nereye gideceği ve nedeni. Sütunlar: **Ad**, **Hedef**, **Neden**, **Boyut**. Satırlar gruplanır:
- **İncelenmesi gerekenler**: önce bakılması gereken klasörler, kimlik bilgisi gibi dosyalar içeren klasörler, adı kullanımda olduğu için yeniden adlandırılan dosyalar ve atlanan öğeler.
- **Belgeler**, **Medya**, **Arşivler**, **Yükleyiciler**, **Uygulamalar**: dosya türüne göre.
- **Kopyalar**: başka bir dosyanın birebir kopyası; asıl dosya kendi grubunda kalır.
- **Hassas dosyalar**: anahtar, sertifika veya jeton gibi görünen dosyalar; korumalı `_secrets` klasörüne gider.
- **Diğer**: bilinen bir türü olmayan her şey.

Araçlar: **Göster** (süzgeç), **Sırala**, **Grupla**, ada göre arama, ayrıntı bölmesi, dosyayı önizlemek için **Hızlı Bakış** (⌘Y) ve bağlam menüsünde **Finder'da göster**. Araç çubuğundaki ilk menü (başlangıçta **Tümü** yazar) listeyi süzer; örneğin yalnızca kopyaları gösterir. **Hızlı Bakış** ve **Hedefi değiştir…**, grup başlığında değil, seçili dosyalarda çalışır.

Öğeleri başka bir yere göndermek için seçilip **Hedefi değiştir…** kullanılır: bir **Klasör** seçilir; başka bir klasöre düzenlenirken **Yeni alt klasör (isteğe bağlı)** alanı da doldurulabilir. Kimlik bilgisi gibi dosyalar yalnızca `_secrets` klasörüne gidebilir. Öğeleri olduğu yerde bırakmak için seçilip **Yerinde bırak** (araç çubuğu veya bağlam menüsü) kullanılır; bunlar atlanan satır olur ve onlar için hiçbir şey taşınmaz. **Önerilen hedefe dön** bu değişikliklerin hepsini geri alır. Değiştirilen satırlarda kalem simgesi görünür. Üçgen simgeli satırda sorun vardır; alttaki çubuk kaç sorun olduğunu söyler, **Sorunları göster** bunları listeler. Tüm sorunlar giderilene kadar Uygula kullanılamaz. Bir sorun uygulama dışında giderildiyse (örneğin hedefi engelleyen dosya silindiyse) alt çubuktaki veya Uygula ekranındaki **Tekrar kontrol et** düğmesine tıklanır; yeniden kontrol için taşıma yapmak gerekmez.

### 3. Uygula
**Uygula** aşamasına geçilip **Uygula…** düğmesine tıklanır. Bir özet taşıma sayısını, toplam boyutu ve türlere göre sayıları gösterir. Gösterilen sayı **Taşıma sayısı** alanına yazılır ve **Taşı** düğmesine tıklanır. İlerleme gösterilir; **Durdur** taşımalar arasında etkili olur, bu yüzden yarım kalmış bir taşıma olmaz.

### 4. Doğrula
**Doğrula** aşamasına geçilip **Doğrula** düğmesine tıklanır. keepsort her dosyanın hedefte veya hâlâ kaynakta olduğunu ve içeriğin değişmediğini denetler. "Doğrulama başarılı." her şeyin yolunda olduğu anlamına gelir. Aksi halde sorunlar listelenir; tam liste `verify-report.csv` dosyasındadır.

### 5. Geri al
**Doğrula** aşamasında **Geri al…** düğmesine tıklanır, gösterilen sayı yazılır ve **Geri al** düğmesine tıklanır. Her şey eski yerine döner. Geri dönemeyen bir öğe (örneğin aynı adlı bir şey yeniden oluşmuşsa) olduğu gibi bırakılır, kayıt korunur ve hangi öğelerin kaldığı gösterilir. Kullanıcının sildiği veya taşıdığı bir dosya geri gelemez; rapor onu taşındığı yerde bulunamadı diye listeler, geri kalanlar geri alınır. Listelenen önceki işlemler, geçerli **Çalışma klasörü**ne aittir. Neden giderilip Geri al yeniden çalıştırılabilir.

## Yarım kalan işlemler
Bir işlem durursa (hata, kapatılan uygulama, elektrik kesintisi) biten her taşıma zaten kayıttadır. Uygulama açıldığında Hazırlık "Önceki bir işlem … taşımadan sonra durdu" der. **Sürdür veya geri al…** düğmesi Uygula'yı açar. **Sürdür…** işi bitirir; **Geri al…** olanları tersine çevirir. Durma `moves.log` kaydının son satırını yarım bıraktıysa sürdürme özeti bunu belirtir (`apply --resume` bir uyarı yazar); o satır yok sayılır ve işlem sürdürülünce silinir. Günlük kaybolmasın diye, işlem bitirilene veya geri alınana kadar tarama engellenir. Tamamen bitmiş bir işlem, uygulama kapatılıp açıldıktan sonra güncel işlem olarak sunulmaz: kaydı bir sonraki açılışta `moves.completed-<zaman>.log` olarak yeniden adlandırılır (silinmez, saklanır) ve kenar çubuğunda aşamaların altındaki ayrı **Önceki işlemler** bölümünde listelenir (en yeni 20; tarih ve saatle, ipucunda kaynak klasör). Birine tıklanınca tarihi, öğe sayısı ve klasörleri görünür ve **Geri al…** seçilebilir (uygulama işlemin klasörlerine erişimi hatırlar; hatırlayamazsa klasörlerin yeniden seçilmesini ister); doğrulama yalnızca güncel işlem için yapılır. Bitmiş bir işlemi uygulamayı kapatmadan kenara almak için **Doğrula** aşamasında **Doğrula**'ya tıklanıp rapor beklenir, sonra **İşlemi bitir** düğmesine tıklanır (rapor gelene kadar devre dışıdır): kayıt hemen yeniden adlandırılır, Hazırlık boş gelir ve yalnızca **Hazırlık** etkin kalır; işlem **Önceki işlemler** bölümüne geçer.

## Yerinde düzenleme veya başka klasör
- **Bu klasörün içine**, kategori klasörlerini (`dmg`, `pkg`, `zip`, `doc`, `media`, `app`, `other`, `_duplicates`, `_secrets`) klasörün içinde oluşturur. Yalnızca üst düzeye bakılır. Gizli öğeler, yarım kalan indirmeler ve kategori klasörlerinin kendisi yerinde kalır. İncelemede alt klasör seçilemez.
- **Başka bir klasöre** seçilirse kategori klasörleri hedefin içine konur. Üst düzeydeki her şey taşınır; gizli öğeler de dahildir.

## Çalışma klasörü
Tarama sonuçları ve kayıtlar **Çalışma klasörü** içinde durur: `manifest.csv` (bulunanlar), `plan.csv` (plan), `moves.log` (her taşıma), `verify-report.csv` ve bir `.lock` dosyası. Biten işlemler `moves.completed-*.log` ve `moves.undone-*.log` dosyalarını bırakır. Varsayılan olarak uygulamanın kendi kapsayıcısındadır; **Değiştir…** başka bir klasör seçer, **Varsayılanı kullan** geri döner. Düzenlenen klasörün dışında olmalıdır. Bu dosyalar dosya adlarınızı içerir; paylaşılmamalıdır.

## Sorular ve sınırlar
- **Kopyaları siler mi?** Hayır. Kopyalar `_duplicates` klasörüne taşınır; ne yapılacağına kullanıcı karar verir.
- **Hedef neden aynı diskte olmalı?** Taşımanın yeniden adlandırma olması için. Başka disk, kopyalayıp silmek demektir; keepsort bunu hiç yapmaz.
- **Yanlış ayar kullanıldı.** Geri al her şeyi eski yerine koyar; sonra yeniden taranır.
- **Kategoriler değiştirilebilir mi?** Henüz değil; yerleşiktir.
- **Kategori adıyla aynı adlı bir klasör** (örneğin `zip`), başka bir klasöre düzenlenirken klasör olarak taşınır.
- Kopyalar yalnızca bu işlemde taşınan dosyalar arasında aranır.
- Uygulama erken aşamada bir yazılımdır. Uygulama ve komut satırı aracı Developer ID ile imzalı ve Apple tarafından noter onaylıdır; uygulamaya onay bileti iliştirilmiştir. Komut satırı aracına Finder'da çift tıklanınca Apple uyarısı çıkar, çünkü tek bir çalıştırılabilir dosya iliştirilmiş onay bileti taşıyamaz; araç Terminal'den çalıştırılır.
