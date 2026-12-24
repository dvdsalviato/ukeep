package com.dvdsalviato.ukeep

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random

/** La sfera di sinapsi: circa un quarto dello schermo. */
class SynapseView(c: Context) : View(c) {
    enum class Mood(val spin: Float, val sparks: Float, val voice: Float, val scale: Float) {
        REST(.12f, 6f, 0f, 1.05f),
        LISTEN(.22f, 26f, .13f, 1.02f),
        THINK(1f, 110f, .03f, .94f),
        SPEAK(.32f, 60f, .17f, 1f)
    }

    private class Node(val x: Float, val y: Float, val z: Float, val big: Boolean) {
        val phase = Random.nextFloat() * 6.28f
        val w = 1.6f + Random.nextFloat() * 2.2f
        var sx = 0f; var sy = 0f; var depth = 0f; var heat = 0f
    }
    private class Link(val a: Int, val b: Int) {
        val bend = (Random.nextFloat() - .5f) * .5f
        var qx = 0f; var qy = 0f
    }
    private class Spark(val l: Link, val from: Int) {
        var t = 0f
        val v = 1.3f + Random.nextFloat() * 1.4f
    }

    var mood = Mood.REST
    /** Volume della voce, 0..1. Se negativo si muove da sola (mentre parla). */
    var level = -1f

    private val dp = resources.displayMetrics.density
    private val nodes: List<Node>
    private val links = ArrayList<Link>()
    private val near: List<List<Link>>
    private var sparks = ArrayList<Spark>()
    private var born = ArrayList<Spark>()
    private var last = 0L
    private var time = 0f
    private var rot = 0f
    private var on = 0f
    private var voice = 0f
    private var owed = 0f
    private var spin = Mood.REST.spin
    private var rate = Mood.REST.sparks
    private var amp = 0f
    private var scale = 1f

    private val add = PorterDuffXfermode(PorterDuff.Mode.ADD)
    private val glow = Paint(Paint.FILTER_BITMAP_FLAG).apply { xfermode = add }
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; xfermode = add }
    private val paths = List(3) { Path() }
    private val rect = RectF()
    private val peach = sprite(0xFFB48F, true)
    private val rose = sprite(0xFF7F96, true)
    private val halo = sprite(0xFF7F96, false)

    init {
        val n = 150
        nodes = List(n) { i ->
            val y = 1 - 2 * (i + .5f) / n
            val a = i * 2.39996f
            val q = sqrt(1 - y * y)
            val d = if (i % 3 != 0) .84f + Random.nextFloat() * .16f else .2f + Random.nextFloat() * .5f
            Node(cos(a) * q * d, y * d, sin(a) * q * d, i % 9 == 0)
        }
        val seen = HashSet<Int>()
        nodes.forEachIndexed { i, p ->
            nodes.indices.filter { it != i }.sortedBy {
                val o = nodes[it]
                (p.x - o.x) * (p.x - o.x) + (p.y - o.y) * (p.y - o.y) + (p.z - o.z) * (p.z - o.z)
            }.take(if (p.big) 7 else 3).forEach { j ->
                if (seen.add(min(i, j) * n + maxOf(i, j))) links.add(Link(i, j))
            }
        }
        near = nodes.indices.map { i -> links.filter { it.a == i || it.b == i } }
    }

    private fun sprite(rgb: Int, core: Boolean): Bitmap {
        val b = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888)
        fun a(v: Int) = (v shl 24) or rgb
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        p.shader = RadialGradient(32f, 32f, 32f,
            intArrayOf(if (core) Color.WHITE else a(255), a(0xE0), a(0x38), a(0)),
            floatArrayOf(0f, .16f, .45f, 1f), Shader.TileMode.CLAMP)
        Canvas(b).drawCircle(32f, 32f, 32f, p)
        return b
    }

    private fun dot(c: Canvas, b: Bitmap, x: Float, y: Float, r: Float, alpha: Float) {
        glow.alpha = (alpha.coerceIn(0f, 1f) * 255).toInt()
        rect.set(x - r, y - r, x + r, y + r)
        c.drawBitmap(b, null, rect, glow)
    }

    override fun onDraw(c: Canvas) {
        val now = System.nanoTime()
        val dt = if (last == 0L) .016f else min(.05f, (now - last) / 1e9f)
        last = now
        time += dt
        val t = time
        val ease = 1 - exp(-dt * 3.5f)
        spin += (mood.spin - spin) * ease
        rate += (mood.sparks - rate) * ease
        amp += (mood.voice - amp) * ease
        scale += (mood.scale - scale) * ease
        on += (1 - on) * (1 - exp(-dt * 3f))
        val target = if (level >= 0) level
            else abs(sin(t * 7.3f) * sin(t * 2.9f + 1)) * .7f + abs(sin(t * 13.1f)) * .3f
        voice += (target - voice) * min(1f, dt * 12)
        rot = (rot + dt * spin) % (2 * PI).toFloat()

        val w = width.toFloat()
        val h = height.toFloat()
        val cx = w / 2
        val cy = h / 2
        val r0 = min(sqrt(w * h * .25f / PI.toFloat()), w * .47f)
        val sa = sin(rot); val ca = cos(rot)
        val tilt = .35f + sin(t * .2f) * .15f
        val st = sin(tilt); val ct = cos(tilt)
        val open = 1 + (1 - on) * 1.5f
        for (p in nodes) {
            val wave = sin(p.y * 4 + p.x * 3 - t * 6) * .5f + .5f
            val k = (scale + amp * voice * (.35f + wave)) * open * (1 + sin(t * 1.1f + p.phase) * .035f) * r0
            val a = p.x * ca - p.z * sa
            val b = p.x * sa + p.z * ca
            val y = p.y * ct - b * st
            val z = p.y * st + b * ct
            val pr = k / (1.12f - z * .12f)
            p.sx = cx + a * pr
            p.sy = cy + y * pr
            p.depth = (z + 1) / 2
            p.heat *= 1 - dt * 3
        }
        dot(c, halo, cx, cy, r0 * 1.25f, on * (.22f + amp * voice))

        paths.forEach { it.rewind() }
        for (e in links) {
            val a = nodes[e.a]; val b = nodes[e.b]
            val k = e.bend * (1 + .5f * sin(t + e.a))
            e.qx = (a.sx + b.sx) / 2 - (b.sy - a.sy) * k
            e.qy = (a.sy + b.sy) / 2 + (b.sx - a.sx) * k
            val p = paths[((a.depth + b.depth) * 1.5f).toInt().coerceIn(0, 2)]
            p.moveTo(a.sx, a.sy)
            p.quadTo(e.qx, e.qy, b.sx, b.sy)
        }
        for (i in 0..2) {
            line.color = if (i == 2) 0xFFFFC3A6.toInt() else 0xFFF08A98.toInt()
            line.alpha = (on * floatArrayOf(.16f, .32f, .6f)[i] * 255).toInt()
            line.strokeWidth = dp * floatArrayOf(.7f, .9f, 1.2f)[i]
            c.drawPath(paths[i], line)
        }
        nodes.forEachIndexed { i, p ->
            val r = (p.w * (if (p.big) 2.1f else 1f) * (.6f + p.depth) + p.heat * 5) * 2.4f * dp
            dot(c, if (i % 4 != 0) peach else rose, p.sx, p.sy, r, on * (.3f + p.depth * .6f + p.heat))
        }

        owed += dt * rate * (if (amp > .08f) .4f + voice * 1.4f else 1f)
        while (owed > 1) {
            owed--
            val e = links.random()
            if (sparks.size < 170) sparks.add(Spark(e, if (Random.nextBoolean()) e.a else e.b))
        }
        born.clear()
        for (s in sparks) {
            s.t += dt * s.v
            val to = if (s.from == s.l.a) s.l.b else s.l.a
            val b = nodes[to]
            if (s.t >= 1) {
                b.heat = min(1f, b.heat + .6f)
                if (Random.nextFloat() < .45f && near[to].isNotEmpty()) born.add(Spark(near[to].random(), to))
                continue
            }
            born.add(s)
            val a = nodes[s.from]
            for (j in 0..3) {
                val u = maxOf(0f, s.t - j * .07f)
                val v = 1 - u
                dot(c, peach, v * v * a.sx + 2 * v * u * s.l.qx + u * u * b.sx,
                    v * v * a.sy + 2 * v * u * s.l.qy + u * u * b.sy,
                    (6.5f - j * 1.3f) * dp, on * (1 - j * .24f) * (.35f + a.depth * .65f))
            }
        }
        val old = sparks
        sparks = born
        born = old
        postInvalidateOnAnimation()
    }
}
