package net.balkay.hareket_algilama

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Kaza algılamanın yerel örnekleyicisi. İvmeölçer yalnızca `baslat` ile `durdur` arasında açıktır
 * (Dart yalnızca sürüşte, konum ön plan hizmetinin motorunda başlatır); olaylar ayrı bir iş
 * parçacığında, donanım toplu iletimiyle (~1 sn) gelir. Ön tetikte pencere olay kanalına gider.
 * Ham veri telefondan çıkmaz. 200 Hz'in altında kaldığı için yeni izin gerekmez.
 */
internal class KazaOrnekleyici(baglam: Context, haberci: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, SensorEventListener {

    private val yonetici = baglam.getSystemService(Context.SENSOR_SERVICE) as SensorManager?
    private val sensor: Sensor? = yonetici?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private val kanal = MethodChannel(haberci, KANAL)
    private val olayKanali = EventChannel(haberci, OLAY_KANALI)
    private val ana = Handler(Looper.getMainLooper())

    // Aşağıdakiler yalnızca ana iş parçacığında değişir
    private var akis: EventChannel.EventSink? = null
    private var isParcacigi: HandlerThread? = null

    /** Sensör iş parçacığı okur; durdurulunca eski pencereler gönderilmesin diye artar */
    @Volatile private var oturum = 0
    @Volatile private var tampon: KazaTamponu? = null

    init {
        kanal.setMethodCallHandler(this)
        olayKanali.setStreamHandler(this)
    }

    /** Motor ayrılırken */
    fun kapat() {
        durdur()
        kanal.setMethodCallHandler(null)
        olayKanali.setStreamHandler(null)
        akis = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "destekleniyor" -> result.success(sensor != null)
            "baslat" -> {
                baslat(
                    esikG = call.argument<Number>("esikG")?.toDouble() ?: 2.5,
                    oncesiMs = call.argument<Number>("oncesiMs")?.toLong() ?: 2000L,
                    sonrasiMs = call.argument<Number>("sonrasiMs")?.toLong() ?: 2000L,
                    hz = call.argument<Number>("hz")?.toInt() ?: 100,
                )
                result.success(null)
            }
            "durdur" -> {
                durdur()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun baslat(esikG: Double, oncesiMs: Long, sonrasiMs: Long, hz: Int) {
        val y = yonetici ?: return
        val s = sensor ?: return
        if (isParcacigi != null) return
        oturum++
        tampon = KazaTamponu(
            esik = esikG.coerceAtLeast(0.5) * KazaTamponu.G,
            oncesiNs = oncesiMs.coerceAtLeast(0) * 1_000_000L,
            sonrasiNs = sonrasiMs.coerceAtLeast(0) * 1_000_000L,
            tavan = s.maximumRange.toDouble(),
        )
        val ip = HandlerThread("hareket_algilama_kaza").apply { start() }
        // 200 Hz üstü HIGH_SAMPLING_RATE_SENSORS izni ister: sınırda kalınır
        val aralikUs = 1_000_000 / hz.coerceIn(10, 200)
        if (y.registerListener(this, s, aralikUs, TOPLU_ILETIM_US, Handler(ip.looper))) {
            isParcacigi = ip
        } else {
            ip.quitSafely()
            tampon = null
        }
    }

    private fun durdur() {
        val ip = isParcacigi ?: return
        yonetici?.unregisterListener(this)
        isParcacigi = null
        oturum++
        tampon = null
        ip.quitSafely()
    }

    override fun onSensorChanged(olay: SensorEvent) {
        val t = tampon ?: return
        val v = olay.values
        val p = t.ekle(olay.timestamp, v[0].toDouble(), v[1].toDouble(), v[2].toDouble()) ?: return
        val tetikMs = KazaTamponu.epochMs(
            olayNs = p.tetikNs,
            sonNs = olay.timestamp,
            simdiEpochMs = System.currentTimeMillis(),
            acilisNs = SystemClock.elapsedRealtimeNanos(),
            monotonikNs = System.nanoTime(),
        )
        val veri = hashMapOf<String, Any>("tetik" to tetikMs, "ornekler" to p.ornekler)
        val tavan = olay.sensor?.maximumRange ?: 0f
        if (tavan > 0f) veri["tavan"] = tavan.toDouble()
        val bu = oturum
        ana.post { if (bu == oturum) akis?.success(veri) }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        akis = events
    }

    override fun onCancel(arguments: Any?) {
        akis = null
    }

    companion object {
        const val KANAL = "net.balkay/hareket_algilama/kaza"
        const val OLAY_KANALI = "net.balkay/hareket_algilama/kaza_pencereleri"
        /** Donanım toplu iletimi: pencere zaten 2 sn bekler, ~1 sn gecikme pili korur */
        private const val TOPLU_ILETIM_US = 1_000_000
    }
}
