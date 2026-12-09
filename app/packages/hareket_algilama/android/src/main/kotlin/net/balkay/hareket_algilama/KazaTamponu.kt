package net.balkay.hareket_algilama

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Kaza algılamanın ön tetik tamponu (Android'e bağlı değil; birim testleri JVM'de çalışır).
 * Son ~[oncesiNs] + [sonrasiNs] örneği halka tamponda tutar. Yerçekimi alçak geçiren süzgeçle
 * (~1 sn) kestirilip vektörel çıkarılır; kalan ivme ≥ [esik] ya da herhangi bir eksen sensör
 * tavanındaysa ön tetik olur. Tetikten [sonrasiNs] sonra tek pencere döner; toplanırken gelen
 * ön tetik aynı pencereye katılır.
 *
 * Zamanlar ns (SensorEvent.timestamp tabanında), ivme m/sn² ve yerçekimi dahildir.
 */
class KazaTamponu(
    private val esik: Double,
    private val oncesiNs: Long,
    private val sonrasiNs: Long,
    /** Sensörün eksen başına ölçebildiği en büyük değer (m/sn²); 0 ise bilinmiyor */
    private val tavan: Double = 0.0,
) {
    /** [ornekler]: [dtMs, ax, ay, az, ...]; dtMs tetiğe göre (öncesi eksi) */
    class Pencere(val tetikNs: Long, val ornekler: DoubleArray)

    private val zamanlar = LongArray(KAPASITE)
    private val xler = DoubleArray(KAPASITE)
    private val yler = DoubleArray(KAPASITE)
    private val zler = DoubleArray(KAPASITE)
    private var bas = 0
    private var adet = 0

    private var yercekimiVar = false
    private var gx = 0.0
    private var gy = 0.0
    private var gz = 0.0
    private var sonNs = Long.MIN_VALUE
    private var tetikNs = BOS

    /** Örneği ekler; bir pencere tamamlandıysa onu döner */
    fun ekle(zamanNs: Long, ax: Double, ay: Double, az: Double): Pencere? {
        if (adet > 0 && zamanNs <= sonNs) return null
        val bosluk = if (adet > 0) zamanNs - sonNs else Long.MAX_VALUE
        sonNs = zamanNs

        // Yerçekimi kestirimi bu örnekten önceki haliyle çıkarılır (darbe kestirime karışmasın)
        var tetikledi = tavan > 0 && max(abs(ax), max(abs(ay), abs(az))) >= tavan * TAVAN_PAYI
        if (yercekimiVar && bosluk <= SURE_SABITI_NS) {
            val dx = ax - gx
            val dy = ay - gy
            val dz = az - gz
            if (sqrt(dx * dx + dy * dy + dz * dz) >= esik) tetikledi = true
            val a = bosluk.toDouble() / (SURE_SABITI_NS + bosluk)
            gx += a * dx
            gy += a * dy
            gz += a * dz
        } else {
            // İlk örnek ya da uzun boşluk: kestirim baştan
            gx = ax
            gy = ay
            gz = az
            yercekimiVar = true
        }

        koy(zamanNs, ax, ay, az)

        var cikan: Pencere? = null
        if (tetikNs != BOS && zamanNs >= tetikNs + sonrasiNs) {
            cikan = pencere(tetikNs)
            tetikNs = BOS
        }
        if (tetikledi && tetikNs == BOS) tetikNs = zamanNs
        return cikan
    }

    /** Tamponu ve toplanan pencereyi atar */
    fun sifirla() {
        bas = 0
        adet = 0
        yercekimiVar = false
        sonNs = Long.MIN_VALUE
        tetikNs = BOS
    }

    private fun koy(zamanNs: Long, ax: Double, ay: Double, az: Double) {
        val i = (bas + adet) % KAPASITE
        zamanlar[i] = zamanNs
        xler[i] = ax
        yler[i] = ay
        zler[i] = az
        if (adet < KAPASITE) adet++ else bas = (bas + 1) % KAPASITE
        // Pencereye girmeyecek kadar eski örnekler düşer
        val enEski = zamanNs - oncesiNs - sonrasiNs - PAY_NS
        while (adet > 0 && zamanlar[bas] < enEski) {
            bas = (bas + 1) % KAPASITE
            adet--
        }
    }

    private fun pencere(t: Long): Pencere {
        val bas0 = t - oncesiNs
        val bit = t + sonrasiNs
        val duz = ArrayList<Double>(adet * 4)
        for (k in 0 until adet) {
            val i = (bas + k) % KAPASITE
            val z = zamanlar[i]
            if (z < bas0 || z > bit) continue
            duz += (z - t) / 1e6
            duz += xler[i]
            duz += yler[i]
            duz += zler[i]
        }
        return Pencere(t, duz.toDoubleArray())
    }

    companion object {
        const val G = 9.80665
        /** ~1 kHz'de 8 sn: hızlı sensörde de öncesi kaybolmaz */
        private const val KAPASITE = 8192
        private const val SURE_SABITI_NS = 1_000_000_000L
        private const val PAY_NS = 500_000_000L
        private const val TAVAN_PAYI = 0.99
        private const val BOS = Long.MIN_VALUE
        private const val SAAT_PAYI_NS = 50_000_000L
        private const val SAAT_SINIRI_NS = 10_000_000_000L

        /**
         * Olay zamanını (ns) Unix ms'ye çevirir. SensorEvent.timestamp çoğu cihazda
         * elapsedRealtimeNanos ([acilisNs]) tabanındadır; bazı eski cihazlarda System.nanoTime
         * ([monotonikNs]). Taban son örneğe ([sonNs]) göre seçilir: son örnek en fazla ~1 sn
         * (donanım toplu iletimi) eskidir.
         */
        fun epochMs(olayNs: Long, sonNs: Long, simdiEpochMs: Long, acilisNs: Long, monotonikNs: Long): Long {
            fun uyar(taban: Long) = taban - sonNs in -SAAT_PAYI_NS..SAAT_SINIRI_NS
            val taban = if (!uyar(acilisNs) && uyar(monotonikNs)) monotonikNs else acilisNs
            return simdiEpochMs - Math.round((taban - olayNs) / 1e6)
        }
    }
}
