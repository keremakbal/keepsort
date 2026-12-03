# keepsort nasıl çalışır ve elle nasıl test edilir

## Nasıl çalışır
Komut satırı aracı ve uygulama aynı çekirdek kitaplığı kullanır; ikisi de aynı davranır.

**Akış.** Envanter (salt okunur tarama) → Plan (deneme) → İnceleme (hedefler değiştirilebilir) → Uygula (taşıma) → Doğrula (salt okunur) → Geri al (isteğe bağlı). Uygulamada bunlar Tara, İnceleme, Uygula, Doğrula ve Geri al'dır.

**Güvenlik sözleşmesi.**
- Hiçbir şey silinmez, hiçbir şeyin üzerine yazılmaz: taşıma, üzerine yazmayan atomik bir yeniden adlandırmadır. Adı kullanımda olan öğe plan aşamasında sonek alır (`bundle (1).zip`).
- Uygula önce her satırı taramayla karşılaştırır (kaynak değişmemiş, hedef boş, iki satırın hedefi aynı değil, aynı disk, hedef kaynağın dışında). Tek bir sorun, ilk taşımadan önce her şeyi durdurur.
- Her taşıma `moves.log` dosyasına eklenir ve hemen diske yazılır. Bir çökme en fazla yazılmakta olan satırı kaybettirir; Sürdür, gerçekleşmiş ama kayda yazılmamış taşımayı kurtarır.
- Geri al, bir öğeyi yalnızca hedefi varsa ve kaynağı yoksa geri taşır; hiçbir zaman üzerine yazmaz.
- Çalışma klasörü başına aynı anda tek işlem vardır (bir adım sürerken tutulan `.lock` dosyası).

**Aşamalara göre diskte olanlar** (aksi belirtilmedikçe çalışma klasöründe):
| Aşama | Okur | Yazar |
|---|---|---|
| Tara | klasör, her dosyanın içeriği (SHA-256) | `manifest.csv`, sonra `plan.csv`. Klasörde hiçbir şey değişmez. |
| İnceleme | `plan.csv`, `manifest.csv` | her hedef değişikliğinden sonra `plan.csv` |
| Uygula | plan, tarama listesi, klasörler | hedefte kategori klasörlerini oluşturur; `moves.log` (taşıma başına bir satır) |
| Doğrula | tarama listesi, kayıt, iki klasör | `verify-report.csv` |
| Geri al | `moves.log` | öğeleri geri taşır; tamamen geri alınan kaydı `moves.undone-<zaman>.log` yapar |

Tarama `manifest.csv` ve `plan.csv` dosyalarını değiştirir. `moves.log` taşıma içerdiği sürece reddedilir; böylece geri alınabilir, doğrulanabilir veya sürdürülebilir bir işlem kaybolmaz. Uygulama açılırken, planlanan her taşıması yapılmış bir kayıt `moves.completed-<zaman>.log` olarak yeniden adlandırılır (silinmez); böylece uygulama temiz açılır. Yarım kalmış işleme dokunulmaz ve sürdürme veya geri alma için sunulur. Komut satırı aracı, yeniden adlandırılmış kaydı `--log` ile yine geri alabilir. Varsayılan çalışma klasörü uygulamanın korumalı alan kapsayıcısındadır; komut satırı aracı `~/Library/Application Support/keepsort/` kullanır.

## Test senaryoları
Kaynaktan derlenmiş uygulama gerekir. Önce sentetik veri üretilir (gerçek hiçbir şeye dokunulmaz):
`docs/guide/make-test-folder.sh ~/keepsort-lab` (20. senaryo için `--large` eklenir). `~/keepsort-lab` içinde `Downloads-test`, `Sorted` ve `work` oluşur. İş bitince klasör silinir. Aşağıdaki sayılar varsayılan veri içindir: 22 satır, 21 taşıma. `--large` ile: 25 satır, 24 taşıma ve **Diğer** grubuna üç `big-*.bin` dosyası eklenir.

### Hazırlık ve seçiciler
1. Uygulama açılır. Beklenen: **Hazırlık** açık ve kenar çubuğunun sol altında **Ayarlar** düğmesi var; **İnceleme**/**Uygula**/**Doğrula** soluk (ipuçları nedenini söyler); alt çubukta "Henüz hiçbir şey taşınmadı. keepsort hiçbir dosyayı silmez veya üzerine yazmaz."
2. **Düzenlenecek klasör** → **Seç…** → `Downloads-test`. Beklenen: yol alanda görünür; **Ayırma yeri** varsayılanı **Bu klasörün içine**; **Tara** etkin.
3. **Başka bir klasöre** seçilir. Beklenen: **Ayrılan dosyaların taşınacağı yer** görünür ve **Tara** devre dışıdır. `Downloads-test` içinden bir klasör seçilirse alanın altındaki ileti hedefin düzenlenen klasörün içinde olamayacağını söyler, **Tara** devre dışı kalır. `Sorted` seçilince ileti kaybolur.
4. **Çalışma klasörü** → **Değiştir…** → `work`. Beklenen: satır bu yolu gösterir. **Varsayılanı kullan** varsayılana döner. Yeniden `work` seçilir.
5. Finder'dan bir klasör **Düzenlenecek klasör** alanına sürüklenir. Beklenen: alan onu gösterir.

### Tarama ve İnceleme (`Sorted` ile **Başka bir klasöre**)
6. **Tara**. Beklenen: İnceleme 22 satırla açılır; durum çubuğu uygulamaya hazır olunduğunu söyler.
7. Gruplar (her biri sayı ve boyut gösterir): **İncelenmesi gerekenler**: `keys-folder`, `project-notes`, `bundle.zip`, `shortcut-to-report`. **Belgeler**: `report-01.pdf`, `notes.txt`, `budget.xlsx`, `old-report.pdf`. **Medya**: `photo-01.png`, `clip.mp4`. **Arşivler**: `data.tar.gz`. **Yükleyiciler**: `setup.dmg`, `tool.pkg`. **Uygulamalar**: `Sample.app`. **Kopyalar**: `report-01 copy.pdf`, `empty-b.dat`. **Hassas dosyalar**: `id_rsa`, `service-account.json`. **Diğer**: `.hidden-note`, `empty-a.dat`, `readme-noext`, `video.mp4.crdownload`.
8. **Neden** sütunu. Beklenen: `bundle.zip` için dosya türü ve yeniden adlandırma (`bundle (1).zip`, ad kullanımda); `shortcut-to-report` atlanmış (kısayol izlenmez), hedef sütununda yerinde kaldığı yazar; `keys-folder` için klasör olduğu ve kimlik bilgisi gibi dosyalar içerdiği; `id_rsa` ve `service-account.json` için kimlik bilgisi gibi göründüğü; `report-01 copy.pdf` için `report-01.pdf` ile aynı içerik.
9. Araç çubuğundaki ilk menü açılır (**Tümü** yazar; ipucu "Göster") ve **Kopyalar** seçilir (içeriği başka bir dosyayla aynı olan satırlar): 2 satır. Arama alanına `report` yazılır: 3 satır. Eşleşmeyen bir süzgeçte eşleşen öğe olmadığı söylenir ve süzgeçleri temizleme düğmesi hepsini geri getirir. **Sırala** → **Boyut**; **Grupla** düğmesi gruplamayı kapatıp açar.
10. `report-01.pdf` seçilip ⌘Y'ye (veya **Hızlı Bakış** düğmesine) basılır. Beklenen: metin önizlemesi. Ayrıntı bölmesi yolu, boyutu, özeti, nedeni ve hedefi gösterir.

### Hedef değişiklikleri
11. `notes.txt` seçilir (dosya satırı; grup başlığı seçiliyken araç çubuğundaki düğme ve **Hızlı Bakış** devre dışı kalır) → **Hedefi değiştir…** → **Klasör** `other`, **Yeni alt klasör (isteğe bağlı)** `Taxes` → onaylanır. Beklenen: **Hedef** `other/Taxes/notes.txt`, kalem simgesi ve **Göster** → **Değiştirilenler** listesinde görünür. Bağlam menüsünde **Önerilen hedefe dön** `doc/notes.txt` değerini geri getirir.
12. Reddedilen değişiklikler. `id_rsa` seçilince **Klasör** listesi yalnızca `_secrets` sunar. `id_rsa` ve `notes.txt` birlikte seçilince seçimin farklı klasörlere gidebilecek öğeler karıştırdığı, ayrı ayrı seçilmeleri gerektiği söylenir. Alt klasör olarak `.x`, `a/b` veya `doc` girilirse ilgili ileti görünür (nokta ile başlayamaz, `/` veya `:` içeremez, ad ayrılmıştır) ve onay düğmesi devre dışı kalır.
13. Dışarıdan gelen sorunlar. Terminalde `Sorted/media/photo-01.png` oluşturulur. İncelemede `clip.mp4` hedefi `media` yapılır. Beklenen: `photo-01.png` satırında üçgen; alt çubuk 1 satırda sorun olduğunu söyler ve **Sorunları göster** düğmesi çıkar; ayrıntı bölmesi hedefin zaten var olduğunu söyler; **Uygula** ekranı aynı nedeni gösterir ve **Uygula…** düğmesi yoktur. Dosya silinip alt çubuktaki veya Uygula ekranındaki **Tekrar kontrol et** düğmesine tıklanırsa hiçbir şey taşınmadan sorun kalkar. Dosya hâlâ oradaysa sorun kalır.

### Uygula, Doğrula, Geri al
14. **Uygula** → **Uygula…**. Beklenen: taşıma sayısını (21), boyutu, türlere göre sayıları ve sayı isteğini gösteren bir sayfa. `5` yazılınca **Taşı** devre dışı kalır. **Vazgeç**: hiçbir şey taşınmaz. Yeniden açılıp `21` yazılır ve **Taşı** seçilir. Beklenen: ilerleme, sonra 21 öğenin taşındığı bildirilir. Alt çubuk "21 öğe taşındı." der ve Geri al'ın kullanılabildiğini belirtir. Finder'da dosyalar `Sorted` içindeki kategori klasörlerindedir.
15. **Hazırlık**'a geçilir. Beklenen: **Tara** devre dışı; bir ileti önceki işlemin 21 öğe taşıdığını söyler, önce doğrulanması veya geri alınması gerekir.
16. **Doğrula** → **Doğrula**. Beklenen: "Doğrulama başarılı." ve sayılar; `verify-report.csv` çalışma klasöründedir.
17. `Sorted` içinde taşınmış bir dosyanın sonuna bir satır eklenir, sonra **Doğrula**. Beklenen: sorunların bulunduğu bildirilir ve bu dosya, içeriğin taramadan farklı olduğu nedeniyle listelenir.
18. **Geri al…**. Beklenen: 21 taşımanın ters sırayla geri alınacağı yazar. Yanlış sayıda **Geri al** devre dışıdır. Doğru sayıda **Geri al**. Beklenen: 21 öğenin geri geldiği bildirilir, her şeyin yerinde olduğu ve yeniden taranabileceği yazar; **Tara** etkindir; kayıt `moves.undone-…log` olarak yeniden adlandırılmıştır.
19. Geri alma çakışması. Yeniden taranıp uygulanır, sonra elle `Downloads-test/notes.txt` oluşturulur ve **Geri al…** kullanılır. Beklenen: 20 öğe geri gelir, 1 öğe olduğu gibi bırakılır, nedeni listelenir (kaynak yeniden var), `moves.log` korunur. Dosya silinip **Geri al…** yeniden çalıştırılırsa son öğe de geri gelir.

### Yarım kalan işlem, vazgeçme, oturum
20. Taramadan vazgeçme (`--large` ile). Büyük test klasörü seçilir, **Tara** ve çalışırken **Vazgeç**. Beklenen: hata yok, çalışma klasöründe `manifest.csv` değişmez, **Tara** yeniden kullanılabilir.
21. Yarım kalan işlem. Taranır ve **Uygula…** sayfası açılır. Terminalde `mkdir Sorted/media && chmod 555 Sorted/media` çalıştırılır. Sayı yazılıp **Taşı**. Beklenen: bir taşıma hatası ve kısmi sonuç. Uygulama kapatılıp açılır. Beklenen: Hazırlık, önceki işlemin 21 taşımanın bir kısmından sonra durduğunu söyler. `chmod 755 Sorted/media` çalıştırılıp **Sürdür veya geri al…** seçilir: ekran **Sürdür** başlığını taşır. **Sürdür…**, kalan sayı yazılır, **Taşı**: iş biter. **Durdur** elle denenemez (taşımalar milisaniye sürer); otomatik testler bunu kapsar.
22. Temiz açılış. Taranır, uygulama kapatılıp açılır. Beklenen: Hazırlık'ta ileti ve önceki plan yok; **İnceleme**, **Uygula** ve **Doğrula** soluk; **Düzenlenecek klasör** alanı yeniden boştur (seçimler unutulur; **Çalışma klasörü**, önceki işlemler içerdiği sürece kalır). Sonra bir plan **Uygula**'lanır, **Doğrula**'nır, uygulama kapatılıp açılır. Beklenen: ileti yok, **Tara** etkin, alt çubukta "Henüz hiçbir şey taşınmadı…" yazar ve çalışma klasöründe `moves.log` yerine `moves.completed-…log` bulunur; **Doğrula** soluk kalır, kenar çubuğunda aşamaların altında ayrı bir **Önceki işlemler** bölümü işlemi listeler. 21. senaryo yeniden başlatmaya kadar tekrarlanır: yarım kalan işlem hâlâ sunulur ve klasörleri dolu kalır (temizlenmez).

### Yerinde düzenleme, dil, görünüm
23. Temiz bir `Downloads-test` üzerinde **Bu klasörün içine** seçilir. **Hariç tutulacak adlar (virgülle ayırın)** alanına `notes.txt`, **Şundan eski öğeler (gün sayısı)** alanına `30` yazılır. Taranır. Beklenen: yalnızca `old-report.pdf` taşınır; diğerleri 30 günden yeni olduğu için atlanır, `notes.txt` seçenekle dışarıda bırakıldığı için atlanır. Yaş alanı boşaltılıp yeniden taranırsa `.hidden-note` gizli öğe, `video.mp4.crdownload` yarım indirme olarak atlanır. Uygulandıktan sonra kategori klasörleri `Downloads-test` içindedir; **Hedefi değiştir…** sayfasında alt klasör alanı yoktur.
24. Dil. Kenar çubuğunun sol altındaki **Ayarlar**'a (veya ⌘,) tıklanır; menü çubuğunda Ayarlar öğesi yoktur, **Dil** için **Türkçe** seçilir. Beklenen: açık İnceleme ve alt çubuk dahil her etiket hemen değişir. Sonra **English** ve **Sistem** seçilir. Uygulama yeniden açılınca seçim korunur.
25. Koyu görünüm. Aynı **Ayarlar** penceresinde **Görünüm** için **Koyu** seçilir. Hazırlık, İnceleme, **Hedefi değiştir…** sayfası, Uygula sayfası, Doğrula ve Geri al gezilir. Beklenen: okunamayan metin, simge veya kenarlık yok; **Tara** ve **Uygula…** beyaz etiketli turkuaz dolguya sahiptir. **Açık** ve **Sistem** ile tekrarlanır (Sistem için uygulama çalışırken Sistem Ayarları'ndan görünüm değiştirilir).
26. Listeden geri alma. Kenar çubuğundaki **Önceki işlemler** bölümünden bir işleme tıklanır (ekranı tarihi, sayıyı ve klasörleri gösterir), sonra **Geri al…** seçilir. Bu sürümle kenara alınan işlem için soru çıkmaz; eski bir işlem için uygulama kaynak ve hedef klasörlerinin seçilmesini ister (yanlış klasör "Seçilen klasör bu işlemin kullandığı klasör değil…" iletisiyle reddedilir). Beklenen: taşıma sayısıyla birlikte öğelerin geri taşınacağını soran sayfa; yanlış sayıda **Geri al** devre dışı kalır; doğru sayıda öğeler geri gelir, liste girdisi kaybolur ve kayıt `moves.undone-…log` olarak yeniden adlandırılır.
27. Silinmiş dosya. Uygulanır, uygulama kapatılıp açılır (senaryo 22), 26. adımdan önce Finder'da `Sorted` içinden taşınmış bir dosya silinir. Beklenen: öğelerin geri geldiği bildirilir, sonra 1 öğenin taşındığı yerde bulunamadığı yolunu da göstererek söylenir; diğer öğeler geri gelmiştir ve kayıt `moves.undone-…log` olur.
28. İşlemi bitirme. Uygulandıktan sonra **Doğrula** aşaması açılır: **İşlemi bitir** devre dışıdır. **Doğrula**'ya tıklanır; sorunsuz bir rapor gelince düğme etkinleşir (eksik veya değişmiş dosya içeren raporda kapalı kalır; nedeni giderip veya geri alıp yeniden doğrulayın). Etkinleşince tıklanır. Beklenen: **Hazırlık** seçili ve boştur (klasör ve seçenek yok), **İnceleme**, **Uygula** ve **Doğrula** soluktur, işlem **Önceki işlemler** bölümünde tarih ve saatle görünür. Uygulama kapatılıp açılınca aynı durum.
29. Yerinde bırakma. İncelemede `notes.txt` ve `clip.mp4` seçilip **Yerinde bırak** düğmesine (veya bağlam menüsüne) tıklanır. Beklenen: ikisinde **Hedef** "Yerinde kalır", **Neden** "Atlandı: yerinde bırakıldı", kalem simgesi görünür ve ikisi **İncelenmesi gerekenler** grubuna geçer; **Uygula…** iki taşıma daha az gösterir. Biri seçilip **Önerilen hedefe dön** kullanılırsa klasörüne döner. Uygulandıktan sonra bırakılan dosyalar hâlâ `Downloads-test` içindedir.
