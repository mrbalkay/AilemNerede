package net.balkay.ailemnerede

import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var duduk: DudukCalar? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Deprem düdüğü: alarm akışında en yüksek seste (sessiz modda da duyulur)
        duduk = DudukCalar(applicationContext) { this }.also { it.kanalKur(flutterEngine.dartExecutor.binaryMessenger) }
        // Uzaktan küçük güncelleme (Shorebird): yama ancak süreç yeniden başlayınca yüklenir.
        // Kişi "Şimdi uygula"ya dokununca uygulama kapanıp yeniden açılır (lib/services/ota_guncelleme.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ailemnerede/ota").setMethodCallHandler { call, result ->
            if (call.method == "yenidenBaslat") {
                result.success(null)
                // Yanıt Dart'a ulaşsın diye kısa bir gecikmeyle
                Handler(Looper.getMainLooper()).postDelayed({ yenidenBaslat() }, 200)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        // Etkinlik kapanınca düdük susar ve alarm ses düzeyi eski hâline döner
        if (isFinishing) duduk?.durdur()
        super.onDestroy()
    }

    private fun yenidenBaslat() {
        val acilis = packageManager.getLaunchIntentForPackage(packageName) ?: return
        val bilesen = acilis.component ?: return
        // Yeni görev olarak açılır; ardından bu süreç biter, yeni süreç yamayla başlar.
        // Konum paylaşımı açıksa uygulama açılışta ön plan hizmetini yeniden başlatır.
        startActivity(Intent.makeRestartActivityTask(bilesen))
        Runtime.getRuntime().exit(0)
    }
}
