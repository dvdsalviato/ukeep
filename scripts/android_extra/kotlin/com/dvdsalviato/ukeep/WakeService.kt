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
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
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
            model = Model(VoiceModel.dir(this).path)
            rec = Recognizer(model, 16000f, GRAMMAR)
            while (alive) {
                if (!canHear()) {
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
            pause(3000)
            return false
        }
        try {
            mic.startRecording()
            var buf = ShortArray(1600) // un decimo di secondo
            val before = ArrayDeque<ShortArray>()
            var floor = 120.0
            var tail = 0
            var hits = 0
            while (canHear()) {
                val n = mic.read(buf, 0, buf.size)
                if (n <= 0) { pause(2000); return false }
                var e = 0.0
                for (i in 0 until n) e += buf[i].toDouble() * buf[i]
                val loud = sqrt(e / n)
                floor += (loud - floor) * if (loud < floor) 0.2 else 0.01
                if (loud > maxOf(90.0, floor * 1.7)) {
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

    private fun wake() {
        if (getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
            pause(1500)
            return
        }
        pause(5000) // lascio il microfono a MarcelloActivity
        try {
            startActivity(Intent(this, MarcelloActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            Log.w("Marcello", "apertura: $e")
        }
    }

    companion object {
        private const val OFF = "marcello.off"
        // parole simili comprese, così non scatta con "martello" o "cancello"
        private const val GRAMMAR = "[\"ehi marcello\", \"oi marcello\", \"marcello\", " +
            "\"martello\", \"cancello\", \"castello\", \"marcella\", \"marco\", \"macello\", " +
            "\"modello\", \"fratello\", \"cervello\", \"[unk]\"]"
        private val WORD = Regex("\\bmarcello\\b")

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
