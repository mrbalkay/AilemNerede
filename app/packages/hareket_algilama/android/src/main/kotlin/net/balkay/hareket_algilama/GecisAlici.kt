package net.balkay.hareket_algilama

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.google.android.gms.location.ActivityTransitionResult
import com.google.android.gms.location.DetectedActivity

/** Google Play hizmetlerinin gönderdiği hareket geçişlerini saklar. */
class GecisAlici : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!ActivityTransitionResult.hasResult(intent)) return
        val sonuc = ActivityTransitionResult.extractResult(intent) ?: return
        val olay = sonuc.transitionEvents.lastOrNull() ?: return
        val ad = when (olay.activityType) {
            DetectedActivity.IN_VEHICLE -> "driving"
            DetectedActivity.ON_BICYCLE -> "cycling"
            DetectedActivity.WALKING -> "walking"
            DetectedActivity.RUNNING -> "running"
            DetectedActivity.STILL -> "still"
            else -> "unknown"
        }
        context.getSharedPreferences(DOSYA, Context.MODE_PRIVATE).edit()
            .putString(DURUM, ad)
            .putLong(ZAMAN, System.currentTimeMillis())
            .apply()
    }

    companion object {
        private const val DOSYA = "hareket_algilama"
        private const val DURUM = "durum"
        private const val ZAMAN = "zaman"
        private const val GECERLILIK_MS = 10 * 60 * 1000L

        fun son(context: Context): String? {
            val t = context.getSharedPreferences(DOSYA, Context.MODE_PRIVATE)
            val zaman = t.getLong(ZAMAN, 0L)
            val durum = t.getString(DURUM, null)
            // Geçişler yalnızca durum değişince gelir: aynı durumda uzun süre kalmak (ör. araçta)
            // eskimiş sayılmaz; yalnızca araç dışı durumlar 10 dk sonra güvenilmez olur.
            if (durum == null) return null
            if (durum != "driving" && durum != "still" && System.currentTimeMillis() - zaman > GECERLILIK_MS) return null
            return durum
        }

        fun temizle(context: Context) {
            context.getSharedPreferences(DOSYA, Context.MODE_PRIVATE).edit().clear().apply()
        }
    }
}
