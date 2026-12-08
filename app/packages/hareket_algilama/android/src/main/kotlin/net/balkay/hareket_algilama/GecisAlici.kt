package net.balkay.hareket_algilama

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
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
        /**
         * Son geçiş ve zamanı. Geçişler yalnızca durum değişince gelir; eskiliğe Dart tarafı
         * karar verir. Telefon yeniden başladıysa kayıt düşmüştür: önceki geçiş yok sayılır.
         */
        fun son(context: Context): Map<String, Any>? {
            val t = context.getSharedPreferences(DOSYA, Context.MODE_PRIVATE)
            val zaman = t.getLong(ZAMAN, 0L)
            val durum = t.getString(DURUM, null) ?: return null
            val acilis = System.currentTimeMillis() - SystemClock.elapsedRealtime()
            if (zaman < acilis) return null
            return mapOf("durum" to durum, "zaman" to zaman)
        }

        fun temizle(context: Context) {
            context.getSharedPreferences(DOSYA, Context.MODE_PRIVATE).edit().clear().apply()
        }
    }
}
