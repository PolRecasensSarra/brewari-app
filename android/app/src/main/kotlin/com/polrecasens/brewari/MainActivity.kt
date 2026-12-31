package com.polrecasens.brewari

import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // For what is looked at without touching: Wrapped and a recipe.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "brewari/screen")
            .setMethodCallHandler { call, result ->
                if (call.method == "keepOn") {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        // For the email that reports a problem.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "brewari/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "name") {
                    result.success("${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE}")
                } else {
                    result.notImplemented()
                }
            }
        // For the timer of a recipe.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "brewari/brew")
            .setMethodCallHandler { call, result ->
                if (call.method == "signal") {
                    signal()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    /** Two short beeps and a vibration, or as little of it as the ringer mode allows. */
    @Suppress("DEPRECATION") // VibratorManager needs Android 12.
    private fun signal() {
        val mode = (getSystemService(AUDIO_SERVICE) as AudioManager).ringerMode
        if (mode == AudioManager.RINGER_MODE_SILENT) return
        val vibrator = getSystemService(VIBRATOR_SERVICE) as Vibrator
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createOneShot(400, VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            vibrator.vibrate(400)
        }
        if (mode != AudioManager.RINGER_MODE_NORMAL) return
        try {
            val tone = ToneGenerator(AudioManager.STREAM_NOTIFICATION, ToneGenerator.MAX_VOLUME)
            tone.startTone(ToneGenerator.TONE_PROP_ACK)
            Handler(Looper.getMainLooper()).postDelayed({ tone.release() }, 1000)
        } catch (_: RuntimeException) {
            // The phone has no player free; it has vibrated.
        }
    }
}
