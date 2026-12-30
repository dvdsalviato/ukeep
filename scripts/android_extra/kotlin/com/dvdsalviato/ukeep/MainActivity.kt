package com.dvdsalviato.ukeep

import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ukeep/marcello_ctl")
        val main = Handler(Looper.getMainLooper())
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    startActivity(Intent(this, MarcelloActivity::class.java))
                    result.success(null)
                }
                "pinWidget" -> result.success(MarcelloWidget.pin(this))
                "wakeOn" -> result.success(WakeService.enabled(this))
                "wakeStatus" -> result.success(mapOf(
                    "running" to WakeService.running,
                    "status" to WakeService.status,
                    "level" to WakeService.level,
                    "heard" to WakeService.heard,
                    "heardAt" to WakeService.heardAt,
                    "wokeAt" to WakeService.wokeAt,
                    "overlay" to Settings.canDrawOverlays(this),
                ))
                "wakeStop" -> {
                    WakeService.stop(this)
                    result.success(null)
                }
                "wakeStart" -> thread {
                    val ok = try {
                        VoiceModel.prepare(applicationContext) { p ->
                            main.post { ch.invokeMethod("progress", p) }
                        }
                        true
                    } catch (e: Exception) {
                        android.util.Log.w("Marcello", "modello: $e")
                        false
                    }
                    main.post { result.success(ok && WakeService.start(this)) }
                }
                "assistSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_VOICE_INPUT_SETTINGS))
                    } catch (_: Exception) {
                        startActivity(Intent(Settings.ACTION_SETTINGS))
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // dopo un riavvio Android lascia usare il microfono solo da qui
        if (WakeService.enabled(this) && !WakeService.running) WakeService.start(this)
    }
}
