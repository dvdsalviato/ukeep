package com.dvdsalviato.ukeep

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import java.util.Locale

/** Marcello sopra a quello che stai facendo: sfera, ascolto e risposta. */
class MarcelloActivity : Activity(), RecognitionListener {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var orb: SynapseView
    private lateinit var who: TextView
    private lateinit var words: TextView
    private var ear: SpeechRecognizer? = null
    private var tts: TextToSpeech? = null
    private var ttsOk: Boolean? = null
    private var toSay: Pair<String, Boolean>? = null
    private var turn = 0
    /** Ho già la frase di questo turno: gli errori che arrivano dopo non contano. */
    private var got = false

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        visible = true
        WakeService.clearCall(this)
        val dp = resources.displayMetrics.density
        orb = SynapseView(this)
        orb.contentDescription = "Marcello. Tocca per parlare"
        // niente sfondo: solo la sfera. L'ombra tiene leggibile il testo
        // sopra qualsiasi sfondo della Home o delle app
        who = TextView(this).apply {
            setTextColor(0xFFFFB48F.toInt()); textSize = 15f; gravity = Gravity.CENTER
            setShadowLayer(10 * dp, 0f, 1.5f * dp, 0xF0000000.toInt())
        }
        words = TextView(this).apply {
            setTextColor(0xFFFFF1E8.toInt()); textSize = 24f; gravity = Gravity.CENTER
            typeface = Typeface.SERIF
            maxLines = 7
            setShadowLayer(12 * dp, 0f, 2 * dp, 0xF0000000.toInt())
        }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val p = (24 * dp).toInt()
            setPadding(p, (72 * dp).toInt(), p, 0)
            addView(who, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
            addView(words, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        }
        val root = FrameLayout(this).apply {
            addView(orb, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
            addView(top, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.TOP))
        }
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        // tocco sulla sfera: riparla. Fuori: chiude
        root.setOnTouchListener { v, e ->
            if (e.action == android.view.MotionEvent.ACTION_UP) {
                val dx = e.x - v.width / 2f
                val dy = e.y - v.height / 2f
                val r = v.width * .47f
                if (dx * dx + dy * dy < r * r) { v.performClick(); begin() } else finish()
            }
            true
        }
        setContentView(root)
        tts = TextToSpeech(this) { s ->
            main.post {
                if (isDestroyed) return@post
                val ok = s == TextToSpeech.SUCCESS &&
                    (tts?.setLanguage(Locale.ITALIAN) ?: -1) >= TextToSpeech.LANG_AVAILABLE
                ttsOk = ok
                toSay?.let { say(it.first, it.second) }
            }
        }
        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) {}
            override fun onDone(id: String?) { main.post { spoken(id) } }
            @Deprecated("Deprecated in Java")
            override fun onError(id: String?) { main.post { spoken(id) } }
        })
        try {
            MarcelloEngine.warm(this)
        } catch (e: Throwable) {
            android.util.Log.w("Marcello", "motore", e)
        }
        begin()
    }

    override fun onNewIntent(i: Intent?) {
        super.onNewIntent(i)
        begin()
    }

    private fun begin() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            show(SynapseView.Mood.REST, "Marcello", "Per sentirti mi serve il microfono")
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1)
            return
        }
        listen()
    }

    override fun onRequestPermissionsResult(code: Int, p: Array<out String>, r: IntArray) {
        super.onRequestPermissionsResult(code, p, r)
        if (r.isEmpty()) return
        if (r[0] == PackageManager.PERMISSION_GRANTED) listen()
        else show(SynapseView.Mood.REST, "Marcello",
            "Senza microfono non ti sento. Attivalo in Impostazioni › App › Ukeep › Autorizzazioni")
    }

    private fun listen() {
        turn++
        got = false
        main.removeCallbacksAndMessages(null)
        toSay = null
        tts?.stop()
        WakeService.pause(Long.MAX_VALUE)
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            show(SynapseView.Mood.REST, "Marcello",
                "Su questo telefono manca il riconoscimento vocale di Google")
            return
        }
        ear?.destroy()
        ear = SpeechRecognizer.createSpeechRecognizer(this).also {
            it.setRecognitionListener(this)
            it.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "it-IT")
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                .putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName))
        }
        orb.level = 0f
        show(SynapseView.Mood.LISTEN, "Ti ascolto", "")
    }

    private fun show(m: SynapseView.Mood, w: String, t: String) {
        orb.mood = m
        who.text = w
        words.text = t
    }

    private fun say(t: String, again: Boolean) {
        show(SynapseView.Mood.SPEAK, "Marcello", t)
        orb.level = -1f
        toSay = Pair(t, again)
        val id = (if (again) "again" else "end") + turn
        when (ttsOk) {
            null -> {
                // parte appena la voce è pronta; se non arriva, basta il testo
                main.postDelayed({ if (ttsOk == null) spoken(id) }, 3500L + t.length * 60)
                return
            }
            true -> if (tts?.speak(t, TextToSpeech.QUEUE_FLUSH, null, id) == TextToSpeech.SUCCESS) return
            else -> {}
        }
        main.postDelayed({ spoken(id) }, 1500L + t.length * 60)
    }

    private fun spoken(id: String?) {
        if (toSay == null || id?.endsWith("$turn") != true) return
        toSay = null
        if (id.startsWith("again")) listen()
        else {
            orb.mood = SynapseView.Mood.REST
            main.postDelayed({ finish() }, 2200)
        }
    }

    // --- riconoscimento vocale
    override fun onReadyForSpeech(p: Bundle?) {}
    override fun onBeginningOfSpeech() {}
    override fun onBufferReceived(b: ByteArray?) {}
    override fun onEvent(t: Int, p: Bundle?) {}
    override fun onRmsChanged(db: Float) {
        if (orb.mood == SynapseView.Mood.LISTEN) orb.level = ((db + 2) / 12).coerceIn(0f, 1f)
    }
    override fun onPartialResults(p: Bundle?) {
        val t = heard(p)
        if (t.isNotEmpty() && orb.mood == SynapseView.Mood.LISTEN) words.text = t
    }
    override fun onEndOfSpeech() {
        if (orb.mood == SynapseView.Mood.LISTEN) orb.mood = SynapseView.Mood.THINK
    }
    override fun onError(e: Int) {
        // Alcuni telefoni mandano un errore anche dopo aver capito la frase:
        // prima chiudeva la sfera e la risposta ("Fatto!") non si sentiva
        if (got || orb.mood == SynapseView.Mood.SPEAK) return
        val t = when (e) {
            SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                "Mi serve internet per capirti. Tocca la sfera per riprovare"
            SpeechRecognizer.ERROR_CLIENT -> return
            else -> "Non ti ho sentito. Tocca la sfera e riprova"
        }
        show(SynapseView.Mood.REST, "Marcello", t)
        main.postDelayed({ finish() }, 7000)
    }
    override fun onResults(p: Bundle?) {
        val t = heard(p)
        if (got) return
        if (t.isEmpty()) return onError(SpeechRecognizer.ERROR_NO_MATCH)
        got = true
        main.removeCallbacksAndMessages(null)
        show(SynapseView.Mood.THINK, "Ci penso", t)
        val mine = turn
        MarcelloEngine.ask(this, t) { r, again ->
            if (!isDestroyed && mine == turn) say(r, again)
        }
    }

    private fun heard(p: Bundle?) =
        p?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim() ?: ""

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) finish()
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        ear?.destroy()
        tts?.shutdown()
        MarcelloEngine.rest()
        WakeService.resume()
        visible = false
        super.onDestroy()
    }

    companion object {
        /** true mentre la sfera è a schermo (WakeService controlla se è partita). */
        @Volatile var visible = false
    }
}
