package net.balkay.hareket_algilama

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.ActivityRecognition
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionRequest
import com.google.android.gms.location.DetectedActivity
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Telefonun hareket algılaması (Activity Transition API). Her Flutter motoruna (uygulama ve konum
 * paylaşımının ön plan servisi) ayrı kaydolur; son geçiş ortak tercih dosyasında tutulur.
 * Kaza algılamanın ivmeölçer örnekleyicisi de aynı motora ayrı kanallarla kaydolur ([KazaOrnekleyici]).
 */
class HareketAlgilamaPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var kanal: MethodChannel
    private lateinit var baglam: Context
    private var kaza: KazaOrnekleyici? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        baglam = binding.applicationContext
        kanal = MethodChannel(binding.binaryMessenger, "net.balkay/hareket_algilama")
        kanal.setMethodCallHandler(this)
        kaza = KazaOrnekleyici(baglam, binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        kanal.setMethodCallHandler(null)
        kaza?.kapat()
        kaza = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "destekleniyor" -> result.success(destekleniyor())
            "izinVar", "izinIste" -> result.success(izinVar())
            "baslat" -> baslat(result)
            "durdur" -> durdur(result)
            // İzin Ayarlar'dan geri alındıysa eski geçiş kullanılmaz
            "son" -> result.success(if (izinVar()) GecisAlici.son(baglam) else null)
            else -> result.notImplemented()
        }
    }

    private fun destekleniyor(): Boolean =
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(baglam) == ConnectionResult.SUCCESS

    private fun izinVar(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            baglam.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED

    private fun bekleyenNiyet(): PendingIntent {
        val niyet = Intent(baglam, GecisAlici::class.java)
        // Sistem geçiş bilgisini niyete ekler: Android 12+ değiştirilebilir olmalı
        val bayrak = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(baglam, 4243, niyet, bayrak)
    }

    @SuppressLint("MissingPermission")
    private fun baslat(result: MethodChannel.Result) {
        if (!izinVar() || !destekleniyor()) {
            result.success(null)
            return
        }
        val turler = listOf(
            DetectedActivity.IN_VEHICLE,
            DetectedActivity.ON_BICYCLE,
            DetectedActivity.WALKING,
            DetectedActivity.RUNNING,
            DetectedActivity.STILL,
        )
        val gecisler = turler.map {
            ActivityTransition.Builder()
                .setActivityType(it)
                .setActivityTransition(ActivityTransition.ACTIVITY_TRANSITION_ENTER)
                .build()
        }
        try {
            ActivityRecognition.getClient(baglam)
                .requestActivityTransitionUpdates(ActivityTransitionRequest(gecisler), bekleyenNiyet())
                .addOnCompleteListener { result.success(null) }
        } catch (e: SecurityException) {
            result.success(null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun durdur(result: MethodChannel.Result) {
        try {
            ActivityRecognition.getClient(baglam)
                .removeActivityTransitionUpdates(bekleyenNiyet())
                .addOnCompleteListener { result.success(null) }
        } catch (e: SecurityException) {
            result.success(null)
        }
        GecisAlici.temizle(baglam)
    }
}
