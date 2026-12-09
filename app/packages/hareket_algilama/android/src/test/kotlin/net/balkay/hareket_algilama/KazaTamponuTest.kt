package net.balkay.hareket_algilama

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KazaTamponuTest {
    private val g = KazaTamponu.G
    private val ms = 1_000_000L
    private val sn = 1_000_000_000L

    private fun tampon(tavan: Double = 0.0) =
        KazaTamponu(esik = 2.5 * g, oncesiNs = 2000 * ms, sonrasiNs = 2000 * ms, tavan = tavan)

    /** 100 Hz örnekler: [bas, bit) ns aralığında; ivme zamana göre verilir. Çıkan pencereler döner. */
    private fun besle(
        t: KazaTamponu,
        bas: Long,
        bit: Long,
        ivme: (Long) -> Triple<Double, Double, Double> = { Triple(0.0, 0.0, g) },
    ): List<KazaTamponu.Pencere> {
        val cikan = mutableListOf<KazaTamponu.Pencere>()
        var z = bas
        while (z < bit) {
            val (x, y, zz) = ivme(z)
            t.ekle(z, x, y, zz)?.let { cikan += it }
            z += 10 * ms
        }
        return cikan
    }

    /** 3. sn'de 50 ms süren, x ekseninde [darbeG] g darbe; telefon masada (yerçekimi z'de) */
    private fun darbe(darbeG: Double, anlar: List<Long> = listOf(3 * sn)): (Long) -> Triple<Double, Double, Double> = { z ->
        if (anlar.any { z >= it && z < it + 50 * ms }) Triple(darbeG * g, 0.0, g) else Triple(0.0, 0.0, g)
    }

    @Test
    fun durgunTelefonPencereGondermez() {
        assertTrue(besle(tampon(), 0, 10 * sn).isEmpty())
    }

    @Test
    fun darbedenSonraIkiSnBekleyipTekPencereGonderir() {
        val t = tampon()
        assertTrue(besle(t, 0, 4900 * ms, darbe(5.0)).isEmpty())
        val cikan = besle(t, 4900 * ms, 8 * sn, darbe(5.0))
        assertEquals(1, cikan.size)
        val p = cikan[0]
        assertEquals(3 * sn, p.tetikNs)
        val o = p.ornekler
        assertEquals(0, o.size % 4)
        // ilk örnek tetikten 2 sn önce, son örnek 2 sn sonra (ms, tetiğe göre)
        assertEquals(-2000.0, o[0], 0.001)
        assertEquals(2000.0, o[o.size - 4], 0.001)
        assertEquals(401, o.size / 4)
        // yerçekimi dahil, m/sn²: tetik anındaki örnek
        val i = (0 until o.size / 4).first { o[it * 4] == 0.0 } * 4
        assertEquals(5.0 * g, o[i + 1], 1e-9)
        assertEquals(g, o[i + 3], 1e-9)
    }

    @Test
    fun esikAltindakiSarsintiTetiklemez() {
        assertTrue(besle(tampon(), 0, 8 * sn, darbe(2.0)).isEmpty())
    }

    @Test
    fun yereDikDarbeYercekimiCikarilarakOlculur() {
        // |a| - g yaklaşımı burada 1,79 g bulurdu; vektörel çıkarma 2,6 g bulur
        assertEquals(1, besle(tampon(), 0, 8 * sn, darbe(2.6)).size)
    }

    @Test
    fun toplanirkenGelenTetikAyniPencereyeKatilir() {
        val cikan = besle(tampon(), 0, 10 * sn, darbe(5.0, listOf(3 * sn, 4 * sn)))
        assertEquals(1, cikan.size)
        assertEquals(3 * sn, cikan[0].tetikNs)
        assertEquals(2000.0, cikan[0].ornekler[cikan[0].ornekler.size - 4], 0.001)
    }

    @Test
    fun pencereGittiktenSonrakiTetikYeniPencereAcar() {
        val cikan = besle(tampon(), 0, 12 * sn, darbe(5.0, listOf(3 * sn, 6 * sn)))
        assertEquals(listOf(3 * sn, 6 * sn), cikan.map { it.tetikNs })
    }

    @Test
    fun sensorTavaninaVuranOkumaTetikler() {
        // tavan 2 g: z ekseni tavanda (yerçekimi çıkarılınca yalnızca 1 g) yine de tetikler
        val t = tampon(tavan = 2 * g)
        val cikan = besle(t, 0, 8 * sn) { z ->
            if (z >= 3 * sn && z < 3 * sn + 30 * ms) Triple(0.0, 0.0, 2 * g) else Triple(0.0, 0.0, g)
        }
        assertEquals(1, cikan.size)
        assertEquals(3 * sn, cikan[0].tetikNs)
    }

    @Test
    fun telefonunYavasDonmesiTetiklemez() {
        // 1 sn içinde yerçekimi z'den x'e geçer (telefon elde çevrilir)
        val cikan = besle(tampon(), 0, 8 * sn) { z ->
            val a = ((z - 3 * sn).toDouble() / sn).coerceIn(0.0, 1.0) * Math.PI / 2
            Triple(g * Math.sin(a), 0.0, g * Math.cos(a))
        }
        assertTrue(cikan.isEmpty())
    }

    @Test
    fun oncekiOrneklerIkiSnIleSinirli() {
        val cikan = besle(tampon(), 0, 30 * sn, darbe(5.0, listOf(20 * sn)))
        assertEquals(1, cikan.size)
        assertTrue(cikan[0].ornekler[0] >= -2000.0)
    }

    @Test
    fun geriGidenZamanYokSayilir() {
        val t = tampon()
        besle(t, 0, 3 * sn)
        assertNull(t.ekle(1 * sn, 5 * g, 0.0, g))
        // tetik sayılmadı: 3 sn sonra da pencere yok
        assertTrue(besle(t, 3 * sn, 8 * sn).isEmpty())
    }

    @Test
    fun sifirlaToplananPencereyiAtar() {
        val t = tampon()
        besle(t, 0, 4 * sn, darbe(5.0))
        t.sifirla()
        assertTrue(besle(t, 4 * sn, 10 * sn).isEmpty())
    }

    @Test
    fun cokHizliSensorTamponuTasirmaz() {
        // 1 kHz örnekleme: pencere yine 2 sn öncesini kapsar
        val t = tampon()
        var z = 0L
        var p: KazaTamponu.Pencere? = null
        while (z < 8 * sn && p == null) {
            val ax = if (z >= 3 * sn && z < 3 * sn + 50 * ms) 5 * g else 0.0
            p = t.ekle(z, ax, 0.0, g)
            z += ms
        }
        assertNotNull(p)
        assertEquals(-2000.0, p!!.ornekler[0], 0.001)
    }

    @Test
    fun olayZamaniAcilistanBuyanaSaatleCevrilir() {
        // Olay zamanı elapsedRealtimeNanos tabanında: şimdi 10 sn, son örnek 9,5 sn, tetik 7,5 sn
        assertEquals(
            1_000_000L - 2_500,
            KazaTamponu.epochMs(olayNs = 7_500 * ms, sonNs = 9_500 * ms, simdiEpochMs = 1_000_000L, acilisNs = 10 * sn, monotonikNs = 4 * sn),
        )
    }

    @Test
    fun olayZamaniMonotonikSaatleyseOnaGoreCevrilir() {
        // Bazı eski cihazlarda zaman System.nanoTime tabanında (derin uykuyu saymaz)
        assertEquals(
            1_000_000L - 250,
            KazaTamponu.epochMs(olayNs = 3_750 * ms, sonNs = 3_750 * ms, simdiEpochMs = 1_000_000L, acilisNs = 100 * sn, monotonikNs = 4 * sn),
        )
    }

    @Test
    fun saatTabaniAnlasilmazsaAcilisSaatiKullanilir() {
        assertEquals(
            // ne açılış (50 sn geride) ne monotonik saat (20 sn ileride) uyuyor
            1_000_000L - 50_000,
            KazaTamponu.epochMs(olayNs = 50 * sn, sonNs = 50 * sn, simdiEpochMs = 1_000_000L, acilisNs = 100 * sn, monotonikNs = 30 * sn),
        )
    }
}
