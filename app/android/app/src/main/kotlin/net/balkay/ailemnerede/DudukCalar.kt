package net.balkay.ailemnerede

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Deprem düdüğü (lib/services/deprem_dudugu.dart): Dart'ın ürettiği düdük sesini (16 bit tek kanal
 * PCM) alarm akışında, alarm ses düzeyi en yükseğe çıkarılarak döngüyle çalar. Sessiz ve titreşim
 * modunda da duyulur. Durdurulunca ses düzeyi eski hâline döner. [SURE] sonra kendiliğinden susar
 * (pil bitmesin); ekran açıkken Dart "uzat" ile süreyi yeniler.
 *
 * "ekran": düdük ekranı açıkken ekran kapanmaz ve parlaklık en yüksek olur (ışıkla yer belli etmek için).
 */
class DudukCalar private constructor(private val baglam: Context) {
    companion object {
        const val KANAL = "ailemnerede/duduk"
        private const val SURE = 10 * 60 * 1000L
        private const val AYAR = "deprem_dudugu"
        private const val ESKI_SES = "eski_alarm_sesi"

        /**
         * Süreç başına tek çalar: etkinlik sistemce yeniden kurulsa da (arka planda bellek için
         * kapatılma, yapılandırma değişikliği) yeni Flutter motoru çalan düdüğe ulaşıp durdurabilir.
         */
        @Volatile
        var tek: DudukCalar? = null
            private set

        fun al(baglam: Context): DudukCalar =
            tek ?: synchronized(this) { tek ?: DudukCalar(baglam.applicationContext).also { tek = it } }
    }

    /** Ekran ayarları için o anki etkinlik (MainActivity her kuruluşta günceller, kapanınca bırakır). */
    var etkinlik: WeakReference<Activity>? = null

    /** Düdüğü başlatan etkinlik (onun Flutter motoru düdüğün çaldığını bilir) */
    private var sahip: WeakReference<Activity>? = null

    /**
     * Etkinlik kapandı: düdüğü o başlattıysa susar (alarm ses düzeyi eski hâline döner). Sistem
     * etkinliği yeniden kursa da susar: yeni Flutter motoru düdüğün çaldığını bilmez, düdük ekranı
     * da olmaz; sesi durdurmanın yolu kalmazdı. Ekran kilitlenince etkinlik kapanmaz.
     */
    fun etkinlikKapandi(kapanan: Activity) {
        val s = sahip?.get()
        if (parca != null && (s == null || s === kapanan)) durdur()
        if (etkinlik?.get() === kapanan) etkinlik = null
    }

    private val ses = baglam.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val isleyici = Handler(Looper.getMainLooper())
    private val bitir = Runnable { durdur() }
    private var parca: AudioTrack? = null
    private var eskiSes: Int? = null
    private var kilit: PowerManager.WakeLock? = null
    private val ayar = baglam.getSharedPreferences(AYAR, Context.MODE_PRIVATE)

    init {
        // Süreç düdük çalarken öldüyse (zorla durdurma, bellek) alarm ses düzeyi en yüksekte kalmasın
        val kalan = ayar.getInt(ESKI_SES, -1)
        if (kalan >= 0) {
            try {
                ses.setStreamVolume(AudioManager.STREAM_ALARM, kalan, 0)
            } catch (_: SecurityException) {
            }
            ayar.edit().remove(ESKI_SES).apply()
        }
    }

    fun kanalKur(messenger: BinaryMessenger) {
        MethodChannel(messenger, KANAL).setMethodCallHandler { call, result ->
            when (call.method) {
                "cal" -> {
                    val pcm = call.argument<ByteArray>("pcm")
                    val hiz = call.argument<Int>("hiz")
                    result.success(pcm != null && hiz != null && cal(pcm, hiz))
                }
                "uzat" -> {
                    if (parca != null) sureyiKur()
                    result.success(parca != null)
                }
                "durdur" -> {
                    durdur()
                    result.success(null)
                }
                "ekran" -> {
                    ekran(call.argument<Boolean>("acik") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun cal(pcm: ByteArray, hiz: Int): Boolean {
        durdur()
        if (pcm.size < 4) return false
        try {
            val eski = ses.getStreamVolume(AudioManager.STREAM_ALARM)
            eskiSes = eski
            ayar.edit().putInt(ESKI_SES, eski).commit()
            ses.setStreamVolume(AudioManager.STREAM_ALARM, ses.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        } catch (e: SecurityException) {
            // Rahatsız Etmeyin açıkken ses düzeyi değiştirilemeyebilir: olduğu gibi çalar
            eskiSes = null
            ayar.edit().remove(ESKI_SES).apply()
        }
        return try {
            val p = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(hiz)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(pcm.size)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            if (p.write(pcm, 0, pcm.size) != pcm.size) {
                p.release()
                sesiGeriAl()
                return false
            }
            p.setLoopPoints(0, pcm.size / 2, -1)
            p.setVolume(AudioTrack.getMaxVolume())
            p.play()
            parca = p
            sahip = etkinlik?.get()?.let { WeakReference(it) }
            kilit = (baglam.getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ailemnerede:duduk")
                .apply { acquire(SURE + 60_000L) }
            sureyiKur()
            true
        } catch (e: Exception) {
            durdur()
            false
        }
    }

    private fun sureyiKur() {
        isleyici.removeCallbacks(bitir)
        isleyici.postDelayed(bitir, SURE)
    }

    fun durdur() {
        isleyici.removeCallbacks(bitir)
        parca?.let {
            try {
                it.stop()
            } catch (_: IllegalStateException) {
            }
            it.release()
        }
        parca = null
        sahip = null
        kilit?.let { if (it.isHeld) it.release() }
        kilit = null
        sesiGeriAl()
    }

    private fun sesiGeriAl() {
        val eski = eskiSes ?: return
        eskiSes = null
        try {
            ses.setStreamVolume(AudioManager.STREAM_ALARM, eski, 0)
        } catch (_: SecurityException) {
        }
        ayar.edit().remove(ESKI_SES).apply()
    }

    private fun ekran(acik: Boolean) {
        val pencere = etkinlik?.get()?.window ?: return
        val ozellik = pencere.attributes
        if (acik) {
            pencere.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            ozellik.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_FULL
        } else {
            pencere.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            ozellik.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        }
        pencere.attributes = ozellik
    }
}
