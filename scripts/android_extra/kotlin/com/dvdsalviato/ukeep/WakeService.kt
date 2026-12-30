package com.dvdsalviato.ukeep

import android.Manifest
import android.annotation.SuppressLint
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.PixelFormat
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import org.vosk.Model
import org.vosk.Recognizer
import kotlin.concurrent.thread
import kotlin.math.sqrt

/**
 * Aspetta "Oi Marcello". Tutto sul telefono: l'audio non viene salvato né
 * mandato da nessuna parte. A schermo spento il microfono è chiuso; con lo
 * schermo acceso il riconoscimento lavora solo quando qualcuno parla.
 */
class WakeService : Service() {
    private val lock = Object()
    @Volatile private var alive = true
    @Volatile private var screen = true

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            screen = i.action != Intent.ACTION_SCREEN_OFF
            poke()
        }
    }

    private fun poke() = synchronized(lock) { lock.notifyAll() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        self = this
        screen = getSystemService(PowerManager::class.java).isInteractive
        registerReceiver(screenReceiver, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == OFF) {
            prefs(this).edit().putBoolean("wake", false).apply()
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                startForeground(7301, notice(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(7301, notice())
            }
        } catch (e: Exception) {
            Log.w("Marcello", "ascolto non avviato: $e")
            stopSelf()
            return START_NOT_STICKY
        }
        if (!running) {
            running = true
            thread(name = "marcello-wake") { listen() }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        alive = false
        running = false
        status = "Spento"
        level = 0.0
        self = null
        poke()
        try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
        super.onDestroy()
    }

    private fun notice(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("marcello", "Marcello in ascolto", NotificationManager.IMPORTANCE_LOW)
                .apply { setShowBadge(false) })
        val talk = PendingIntent.getActivity(this, 1,
            Intent(this, MarcelloActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE)
        val off = PendingIntent.getService(this, 2,
            Intent(this, WakeService::class.java).setAction(OFF), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, "marcello")
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle("Marcello è in ascolto")
            .setContentText("Di’ “Oi Marcello” oppure tocca qui")
            .setContentIntent(talk)
            .setOngoing(true)
            .setColor(getColor(R.color.ukeep_accent))
            .addAction(Notification.Action.Builder(null, "Spegni", off).build())
            .build()
    }

    private fun canHear() = alive && screen && SystemClock.elapsedRealtime() > pausedUntil

    private fun listen() {
        var model: Model? = null
        var rec: Recognizer? = null
        try {
            status = "Preparo la voce"
            model = Model(VoiceModel.dir(this).path)
            rec = Recognizer(model, 16000f, GRAMMAR)
            while (alive) {
                if (!canHear()) {
                    status = when {
                        !screen -> "Schermo spento: non ascolto"
                        else -> "In pausa"
                    }
                    level = 0.0
                    synchronized(lock) {
                        if (alive && !canHear()) if (screen) lock.wait(400) else lock.wait()
                    }
                    continue
                }
                rec.reset()
                if (hear(rec)) wake()
            }
        } catch (e: Throwable) {
            Log.w("Marcello", "ascolto interrotto", e)
            status = "Errore: ${e.message ?: e.javaClass.simpleName}"
        } finally {
            rec?.close()
            model?.close()
            if (alive) stopSelf()
        }
    }

    /** true quando sente la parola; false se deve mettersi in pausa. */
    @SuppressLint("MissingPermission")
    private fun hear(rec: Recognizer): Boolean {
        val min = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT)
        val mic = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, 16000,
            AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(min, 16000))
        if (mic.state != AudioRecord.STATE_INITIALIZED) {
            mic.release()
            status = "Microfono occupato da un'altra app"
            pause(3000)
            return false
        }
        status = "In ascolto"
        var silent = 0
        try {
            mic.startRecording()
            var buf = ShortArray(1600) // un decimo di secondo
            val before = ArrayDeque<ShortArray>()
            var floor = 120.0
            var tail = 0
            var hits = 0
            while (canHear()) {
                val n = mic.read(buf, 0, buf.size)
                if (n <= 0) {
                    status = "Il microfono non risponde"
                    pause(2000); return false
                }
                var e = 0.0
                for (i in 0 until n) e += buf[i].toDouble() * buf[i]
                val loud = sqrt(e / n)
                level = loud
                // silenzio perfetto per 5 secondi: Android ci passa audio vuoto
                // (un'altra app sta usando il microfono)
                silent = if (loud < 0.5) silent + 1 else 0
                status = if (silent > 50) "Ricevo solo silenzio: il microfono è usato da un'altra app"
                    else "In ascolto"
                floor += (loud - floor) * if (loud < floor) 0.2 else 0.01
                if (loud > maxOf(70.0, floor * 1.5)) {
                    if (tail == 0) while (before.isNotEmpty()) {
                        val b = before.removeFirst()
                        rec.acceptWaveForm(b, b.size)
                    }
                    tail = 10
                }
                if (tail == 0) {
                    before.addLast(buf.copyOf(n))
                    if (before.size > 4) before.removeFirst()
                    continue
                }
                val end = rec.acceptWaveForm(buf, n)
                val said = if (end) rec.result else rec.partialResult
                val txt = TEXT.find(said)?.groupValues?.get(1)?.replace("[unk]", "")?.trim() ?: ""
                if (txt.isNotEmpty()) {
                    heard = txt
                    heardAt = System.currentTimeMillis()
                }
                hits = if (WORD.containsMatchIn(said)) hits + 1 else 0
                if (hits >= 2 || (end && hits > 0)) return true
                if (--tail == 0) { rec.reset(); hits = 0 }
            }
            return false
        } finally {
            try { mic.stop() } catch (_: Exception) {}
            mic.release()
        }
    }

    private val ui = Handler(Looper.getMainLooper())

    private fun wake() {
        if (getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
            pause(1500)
            return
        }
        pause(5000) // lascio il microfono a MarcelloActivity
        wokeAt = System.currentTimeMillis()
        buzz()
        ui.post {
            // Da Android 15 un'app in sottofondo può aprire una schermata solo
            // se ha una finestra visibile sopra le altre: ne metto una da
            // 1 pixel, trasparente, giusto il tempo di aprire la sfera.
            val pin = pinOverlay()
            ui.postDelayed({
                try {
                    startActivity(Intent(this, MarcelloActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                } catch (e: Exception) {
                    Log.w("Marcello", "apertura: $e")
                }
                ui.postDelayed({
                    unpin(pin)
                    // se Android l'ha bloccata, avviso da toccare
                    if (!MarcelloActivity.visible) callNotice()
                }, 1200)
            }, if (pin != null) 150L else 0L)
        }
    }

    /** Vibrazione breve: "ti ho sentito". */
    private fun buzz() {
        try {
            getSystemService(Vibrator::class.java)
                ?.vibrate(VibrationEffect.createOneShot(35, VibrationEffect.DEFAULT_AMPLITUDE))
        } catch (_: Exception) {}
    }

    private fun pinOverlay(): View? {
        if (!Settings.canDrawOverlays(this)) return null
        return try {
            val v = View(this)
            val lp = WindowManager.LayoutParams(1, 1,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT)
            lp.gravity = Gravity.TOP or Gravity.START
            getSystemService(WindowManager::class.java).addView(v, lp)
            v
        } catch (e: Exception) {
            Log.w("Marcello", "finestra: $e")
            null
        }
    }

    private fun unpin(v: View?) {
        if (v == null) return
        try { getSystemService(WindowManager::class.java).removeView(v) } catch (_: Exception) {}
    }

    /** Ripiego: notifica in alto "Ti ho sentito, tocca per parlare". */
    private fun callNotice() {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CALL_CHANNEL, "Marcello ti ha sentito",
                NotificationManager.IMPORTANCE_HIGH).apply { setShowBadge(false) })
        val talk = PendingIntent.getActivity(this, 3,
            Intent(this, MarcelloActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = Notification.Builder(this, CALL_CHANNEL)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle("Oi! Ti ho sentito")
            .setContentText("Tocca per parlare con Marcello")
            .setContentIntent(talk)
            .setFullScreenIntent(talk, true)
            .setAutoCancel(true)
            .setTimeoutAfter(10000)
            .setCategory(Notification.CATEGORY_CALL)
            .setColor(getColor(R.color.ukeep_accent))
            .build()
        try { nm.notify(CALL_ID, n) } catch (e: Exception) { Log.w("Marcello", "avviso: $e") }
    }

    companion object {
        private const val OFF = "marcello.off"
        private const val CALL_CHANNEL = "marcello_call"
        private const val CALL_ID = 7302

        fun clearCall(c: Context) {
            try { c.getSystemService(NotificationManager::class.java).cancel(CALL_ID) } catch (_: Exception) {}
        }

        // parole simili comprese, così non scatta con "martello" o "cancello"
        private const val GRAMMAR = "[\"ehi marcello\", \"oi marcello\", \"marcello\", " +
            "\"martello\", \"cancello\", \"castello\", \"marcella\", \"marco\", \"macello\", " +
            "\"modello\", \"fratello\", \"cervello\", \"[unk]\"]"
        private val WORD = Regex("\\bmarcello\\b")
        private val TEXT = Regex("\"(?:partial|text)\"\\s*:\\s*\"([^\"]*)\"")

        // stato per la pagina Marcello (prova dell'ascolto)
        @Volatile var status = "Spento"
        @Volatile var level = 0.0
        @Volatile var heard = ""
        @Volatile var heardAt = 0L
        @Volatile var wokeAt = 0L

        @Volatile var running = false
        @Volatile private var pausedUntil = 0L
        @Volatile private var self: WakeService? = null

        private fun prefs(c: Context) = c.getSharedPreferences("marcello", Context.MODE_PRIVATE)

        fun enabled(c: Context) = prefs(c).getBoolean("wake", false) && VoiceModel.ready(c) &&
            c.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

        fun start(c: Context): Boolean {
            prefs(c).edit().putBoolean("wake", true).apply()
            if (!enabled(c)) return false
            return try {
                c.startForegroundService(Intent(c, WakeService::class.java))
                true
            } catch (e: Exception) {
                Log.w("Marcello", "avvio: $e")
                false
            }
        }

        fun stop(c: Context) {
            prefs(c).edit().putBoolean("wake", false).apply()
            c.stopService(Intent(c, WakeService::class.java))
        }

        fun pause(ms: Long) {
            pausedUntil = if (ms == Long.MAX_VALUE) ms else SystemClock.elapsedRealtime() + ms
        }

        fun resume() {
            pause(300)
            self?.poke()
        }
    }
}
