package com.dvdsalviato.ukeep

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Motore Flutter senza schermo che esegue marcelloMain() (lib/main.dart).
 * Resta acceso un minuto dopo l'uso: così "annulla" funziona e le notifiche
 * agli altri fanno in tempo a partire.
 */
object MarcelloEngine {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var ch: MethodChannel? = null
    private var ready = false
    private var waiting: (() -> Unit)? = null
    private val off = Runnable {
        engine?.destroy()
        engine = null
        ch = null
        ready = false
        waiting = null
    }

    fun warm(c: Context) {
        main.removeCallbacks(off)
        if (engine != null) return
        val app = c.applicationContext
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(app)
        loader.ensureInitializationComplete(app, null)
        val e = FlutterEngine(app)
        engine = e
        ch = MethodChannel(e.dartExecutor.binaryMessenger, "ukeep/marcello").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "ready") {
                    ready = true
                    result.success(null)
                    waiting?.invoke()
                    waiting = null
                } else result.notImplemented()
            }
        }
        e.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "marcelloMain"))
    }

    fun ask(c: Context, text: String, done: (String, Boolean) -> Unit) {
        warm(c)
        var answered = false
        val reply = { say: String, again: Boolean ->
            if (!answered) {
                answered = true
                done(say, again)
            }
        }
        val go: () -> Unit = {
            ch?.invokeMethod("ask", text, object : MethodChannel.Result {
                override fun success(r: Any?) {
                    val m = r as? Map<*, *>
                    reply(m?.get("say") as? String ?: "Non ci sono riuscito.", m?.get("again") == true)
                }
                override fun error(code: String, msg: String?, d: Any?) =
                    reply("Non ci sono riuscito.", false)
                override fun notImplemented() = reply("Non ci sono riuscito.", false)
            })
        }
        if (ready) go() else waiting = go
        main.postDelayed({ reply("Ci sto mettendo troppo. Riprova tra poco.", false) }, 25000)
    }

    fun rest() {
        main.removeCallbacks(off)
        main.postDelayed(off, 60000)
    }
}
