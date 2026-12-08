<?php
declare(strict_types=1);

// /destek — destek ve sık sorulan sorular (App Store / Google Play "Destek URL'si").
// Yanıtlar uygulamadaki ekran ve düğme adlarıyla birebir aynı olmalı; uygulama değişince güncelleyin.
// İngilizcesi: Pages/en/support.php
// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Core\Config;
use AilemNerede\Site\Layout;

$days = (int) Config::get('retention.history_days', 30);
$mail = Layout::legal('contact_email');
Layout::head('Destek', 'Ailem Nerede? destek: bize ulaşın ve sık sorulan soruların yanıtları.');
?>
<article class="kap belge destek">
  <h1>Destek</h1>
  <p class="tarih">Takıldığınız bir yer mi var? Aşağıdaki yanıtlara göz atın ya da bize yazın.</p>

  <div class="kutu">
    <p><strong>Bize ulaşın</strong><br>
    E-posta: <a href="mailto:<?= $mail ?>?subject=Ailem%20Nerede%3F%20destek"><?= $mail ?></a><br>
    E-postaları en geç 2 iş günü içinde yanıtlarız.</p>
    <p class="not">Daha hızlı yardımcı olabilmemiz için telefonunuzun modelini, uygulama sürümünü (Ben sekmesinin en altında yazar) ve sorunun ne zaman ortaya çıktığını yazın. Şifrenizi hiçbir zaman göndermeyin.</p>
  </div>

  <h2>Sık sorulan sorular</h2>
  <ul class="icindekiler">
    <li><a href="#katil">Davet koduyla bir çembere nasıl katılırım?</a></li>
    <li><a href="#durdur">Konum paylaşımını nasıl durdururum?</a></li>
    <li><a href="#her-zaman">"Her zaman" konum izni neden gerekli, nasıl açarım?</a></li>
    <li><a href="#pil">Android'de konumum güncellenmiyor (pil optimizasyonu)</a></li>
    <li><a href="#sos">SOS nasıl çalışır?</a></li>
    <li><a href="#sifre">Şifremi unuttum</a></li>
    <li><a href="#veri">Verilerimi nasıl indiririm?</a></li>
    <li><a href="#sil">Hesabımı nasıl silerim?</a></li>
    <li><a href="#kim-gorur">Konumumu kimler görebilir?</a></li>
  </ul>

  <h3 id="katil">Davet koduyla bir çembere nasıl katılırım?</h3>
  <p>Çemberdeki bir aile üyeniz size 6 karakterlik bir davet kodu (ör. <span class="kod-ornegi">K7M2QP</span>) veya davet bağlantısı gönderir.</p>
  <ul>
    <li><strong>Yeni hesap açtıysanız:</strong> kayıttan sonra açılan ekranda <strong>Davet kodun var mı?</strong> alanına kodu yazıp <strong>Çembere katıl</strong>'a dokunun.</li>
    <li><strong>Zaten bir çemberiniz varsa:</strong> <strong>Ben</strong> sekmesi &gt; <strong>Çemberlerim</strong> &gt; <strong>Çember kur veya koda katıl</strong>.</li>
  </ul>
  <p>Kod 7 gün geçerlidir. Süresi dolduysa çember yöneticisinden yeni bir kod isteyin. Siz davet edecekseniz: <strong>Ben</strong> &gt; <strong>Çemberlerim</strong> &gt; çemberiniz &gt; <strong>Üye davet et</strong> &gt; <strong>Daveti paylaş</strong>. Herkes uygulamayı kendi telefonuna kurar ve kendi hesabıyla katılır; kimse habersizce eklenemez.</p>

  <h3 id="durdur">Konum paylaşımını nasıl durdururum?</h3>
  <p><strong>Harita</strong> sekmesinin üstündeki <strong>Paylaşıyorsun</strong> etiketine ya da <strong>Ben</strong> sekmesi &gt; <strong>Konum paylaşımı</strong> satırına dokunun. Açılan listede her çember için ayrı bir anahtar vardır; istediğiniz çemberin anahtarını kapatın. Yeniden açmak için aynı anahtarı açın.</p>
  <p>Paylaşımı kapattığınız çemberin üyeleri son konumunuzu ve geçmişinizi göremez; paylaşımı kapattığınızı görürler. Bir çemberden tamamen çıkmak için: <strong>Ben</strong> &gt; <strong>Çemberlerim</strong> &gt; çember &gt; <strong>Çemberden ayrıl</strong>.</p>

  <h3 id="her-zaman">"Her zaman" konum izni neden gerekli, nasıl açarım?</h3>
  <p>"Okula vardı", "Evden çıktı" bildirimleri ve canlı harita, uygulama kapalıyken de konumunuzun çemberinize iletilmesine bağlıdır. İzin "Uygulamayı Kullanırken" olarak kalırsa konumunuz yalnızca uygulama açıkken paylaşılır ve varış/ayrılış bildirimleri gecikir ya da hiç gitmez. İznin durumunu <strong>Ben</strong> sekmesindeki <strong>Konum izni</strong> satırında görürsünüz; yanındaki <strong>Düzenle</strong> sizi telefonun ayarlarına götürür.</p>
  <ul>
    <li><strong>iPhone:</strong> Ayarlar &gt; Gizlilik ve Güvenlik &gt; Konum Servisleri &gt; Ailem Nerede? &gt; <strong>Her Zaman</strong>. Aynı ekranda <strong>Tam Konum</strong> açık olsun.</li>
    <li><strong>Android:</strong> Ayarlar &gt; Uygulamalar &gt; Ailem Nerede? &gt; İzinler &gt; Konum &gt; <strong>Her zaman izin ver</strong>. <strong>Kesin konumu kullan</strong> açık olsun.</li>
  </ul>
  <p>Menü adları telefonun markasına ve sürümüne göre biraz değişebilir. Paylaşım açıkken Android'de bildirim alanında "Konumun çemberinle paylaşılıyor" bildirimi sürekli durur; paylaşım durumunuz uygulamada da her zaman yazar.</p>

  <h3 id="pil">Android'de konumum güncellenmiyor (pil optimizasyonu)</h3>
  <p>Bazı Android telefonlar pil tasarrufu için arka planda çalışan uygulamaları durdurur. Uygulama, konum izni adımında pil optimizasyonundan muaf tutulmayı ister; o sırada reddettiyseniz ya da konumunuz telefon bir süre kullanılmayınca güncellenmiyorsa:</p>
  <ul>
    <li>Ayarlar &gt; Uygulamalar &gt; Ailem Nerede? &gt; Pil &gt; <strong>Kısıtlanmamış</strong> (bazı telefonlarda "Optimize etme") seçin.</li>
    <li>Telefonun genel <strong>Pil tasarrufu</strong> modu açıksa kapatın; bu mod konum güncellemelerini geciktirir.</li>
    <li>Samsung, Xiaomi, Huawei, Oppo gibi markalarda ayrıca "uyuyan uygulamalar", "otomatik başlatma" veya "arka planda çalışma" ayarı bulunabilir; Ailem Nerede?'ye izin verin.</li>
    <li>Telefonun konum servisinin (GPS) ve internet bağlantısının açık olduğunu kontrol edin.</li>
  </ul>

  <h3 id="sos">SOS nasıl çalışır?</h3>
  <p><strong>Harita</strong> sekmesindeki kırmızı <strong>SOS</strong> düğmesini 2 saniye basılı tutun. 5 saniyelik bir geri sayım başlar: <strong>Hemen gönder</strong> ile beklemeden gönderebilir, <strong>İptal</strong> ile vazgeçebilirsiniz. Gönderildiğinde bütün çemberlerinizdeki herkese acil bildirim ve o anki konumunuz gider; konum paylaşımınız kapalı olsa bile. Güvende olduğunuzda haritanın üstündeki uyarıdan <strong>Güvendeyim</strong>'e dokunarak SOS'u kapatın.</p>
  <p class="konum-sozu"><strong>SOS, acil durum servislerinin yerini tutmaz.</strong> Polise, ambulansa veya itfaiyeye haber vermez; yalnızca çember üyelerinizi bilgilendirir. Hayati tehlikede önce 112'yi (Türkiye dışındaysanız bulunduğunuz ülkenin acil durum numarasını) arayın. Bildirimin ulaşması internet bağlantısına bağlıdır; uygulama kapalıyken bildirim almayı açmamış üyeler uyarıyı uygulamayı açtıklarında görür.</p>

  <h3 id="sifre">Şifremi unuttum</h3>
  <p>Giriş ekranında <strong>Şifremi unuttum</strong>'a dokunun, e-posta adresinizi yazıp <strong>Kod gönder</strong>'e basın. E-postanıza gelen 6 haneli kodu (30 dakika geçerlidir) ve yeni şifrenizi (en az 8 karakter) girip <strong>Şifreyi değiştir</strong>'e dokunun. E-posta birkaç dakika içinde gelmezse gereksiz (spam) klasörüne bakın; yine yoksa hesabınıza kayıtlı adresten bize yazın.</p>

  <h3 id="veri">Verilerimi nasıl indiririm?</h3>
  <p><strong>Ben</strong> sekmesi &gt; <strong>Gizlilik</strong> &gt; <strong>Verilerimi indir</strong>. Hesap bilgileriniz, rızalarınız ve konum geçmişiniz tek bir JSON dosyası olarak hazırlanır; dosyayı kaydedebilir veya kendinize gönderebilirsiniz.</p>

  <h3 id="sil">Hesabımı nasıl silerim?</h3>
  <p><strong>Ben</strong> sekmesi &gt; <strong>Gizlilik</strong> &gt; <strong>Hesabımı sil</strong>; şifrenizi girerek onaylayın. Hesabınız ve bütün verileriniz derhal ve kalıcı olarak silinir, geri alınamaz. Neyin silindiği ve giriş yapamıyorsanız ne yapacağınız <a href="/hesap-silme">hesap silme</a> sayfasında yazar.</p>

  <h3 id="kim-gorur">Konumumu kimler görebilir?</h3>
  <p>Yalnızca üyesi olduğunuz ve paylaşımı açık tuttuğunuz çemberlerin üyeleri. Onlar son konumunuzu, pil durumunuzu, bulunduğunuz yeri ve son <?= $days ?> günün günlük geçmişini görür. Çemberde olmayan hiç kimse konumunuzu göremez; ekibimiz de göremez, yönetim panelimizde konum görüntüleme yoktur. Konum geçmişi <?= $days ?> gün sonra kendiliğinden silinir; reklam için kullanılmaz, satılmaz. Ayrıntılar: <a href="/gizlilik">gizlilik politikası</a>.</p>
</article>
<?php Layout::foot();
