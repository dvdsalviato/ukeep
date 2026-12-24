package com.dvdsalviato.ukeep

import android.content.Context
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipInputStream

/** Modello vocale italiano di Vosk (Apache 2.0): si scarica una volta sola. */
object VoiceModel {
    private const val NAME = "vosk-model-small-it-0.22"
    private const val LINK = "https://alphacephei.com/vosk/models/$NAME.zip"

    fun dir(c: Context) = File(c.noBackupFilesDir, NAME)
    fun ready(c: Context) = File(dir(c), ".ok").exists()

    @Synchronized
    fun prepare(c: Context, progress: (Int) -> Unit) {
        if (ready(c)) return
        val base = c.noBackupFilesDir
        val zip = File(base, "$NAME.zip")
        try {
            val con = URL(LINK).openConnection() as HttpURLConnection
            con.connectTimeout = 15000
            con.readTimeout = 20000
            if (con.responseCode != 200) throw IOException("HTTP ${con.responseCode}")
            val total = con.contentLength.toLong()
            var got = 0L
            var last = -1
            con.inputStream.use { i ->
                zip.outputStream().use { o ->
                    val b = ByteArray(64 * 1024)
                    while (true) {
                        val n = i.read(b)
                        if (n < 0) break
                        o.write(b, 0, n)
                        got += n
                        val p = if (total > 0) (got * 100 / total).toInt() else 0
                        if (p != last) { last = p; progress(p) }
                    }
                }
            }
            if (total > 0 && got != total) throw IOException("Download incompleto")
            dir(c).deleteRecursively()
            val root = base.canonicalPath + File.separator
            ZipInputStream(zip.inputStream().buffered()).use { z ->
                while (true) {
                    val e = z.nextEntry ?: break
                    val f = File(base, e.name)
                    if (!f.canonicalPath.startsWith(root)) throw IOException("Percorso non valido")
                    if (e.isDirectory) f.mkdirs() else {
                        f.parentFile?.mkdirs()
                        f.outputStream().use { z.copyTo(it) }
                    }
                }
            }
            if (!dir(c).isDirectory) throw IOException("Modello non trovato")
            File(dir(c), ".ok").writeText("ok")
        } finally {
            zip.delete()
        }
    }
}
