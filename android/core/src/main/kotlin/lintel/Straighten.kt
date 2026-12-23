package lintel

import kotlin.math.*

/**
 * A photo of a sheet, made square.
 *
 * Four corners alone don't say how long the sheet is compared with its width, because a tilted camera squeezes one of them. The shape is
 * worked out from how the edges converge (Zhang and He, 2007), so that a scale measured across the sheet also holds down it.
 */
object Straighten {
    /** [film] is the lens as the camera noted it, in millimetres on 35 mm film. Corners in the order top left, top right, bottom right, bottom left, in picture pixels with y pointing down. */
    fun sheet(photo: Grey, corners: List<Point>, longest: Int = 3200, film: Double? = null): Grey? {
        if (!isUsable(corners)) return null
        val (tl, tr, br, bl) = corners
        val across = max(tl.distance(tr), bl.distance(br)); val down = max(tl.distance(bl), tr.distance(br))
        val shape = shape(photo, corners, film) ?: (across / down)
        val big = min(longest.toDouble(), max(across, down))
        val w = (if (shape >= 1) big else big * shape).roundToInt(); val h = (if (shape >= 1) big / shape else big).roundToInt()
        if (w < 200 || h < 200) return null
        val m = projection(corners); val out = ByteArray(w * h); val p = photo.pixels; val pw = photo.width; val ph = photo.height
        for (y in 0 until h) {
            val v = (y + 0.5) / h
            for (x in 0 until w) {
                val u = (x + 0.5) / w; val d = m[6] * u + m[7] * v + 1
                val sx = (m[0] * u + m[1] * v + m[2]) / d - 0.5; val sy = (m[3] * u + m[4] * v + m[5]) / d - 0.5
                val x0 = floor(sx).toInt().coerceIn(0, pw - 2); val y0 = floor(sy).toInt().coerceIn(0, ph - 2)
                val fx = (sx - x0).coerceIn(0.0, 1.0); val fy = (sy - y0).coerceIn(0.0, 1.0); val i = y0 * pw + x0
                fun at(k: Int) = (p[k].toInt() and 255).toDouble()
                val top = at(i) * (1 - fx) + at(i + 1) * fx; val low = at(i + pw) * (1 - fx) + at(i + pw + 1) * fx
                out[y * w + x] = (top * (1 - fy) + low * fy).roundToInt().toByte()
            }
        }
        return Grey(w, h, out)
    }

    /** Four corners that go round once and enclose something worth reading. */
    fun isUsable(c: List<Point>): Boolean {
        if (c.size != 4) return false
        val turns = (0..3).map { (c[(it + 1) % 4] - c[it]).cross(c[(it + 2) % 4] - c[(it + 1) % 4]) }
        return (turns.all { it > 0 } || turns.all { it < 0 }) && (0..3).all { c[it].distance(c[(it + 1) % 4]) > 80 }
    }

    /**
     * Width over height of the real sheet, or null when no sheet could look like that. Without the camera's note of its lens, the
     * corners tell it when nudging one of them hardly changes the answer. Otherwise it is taken to be a phone's main lens.
     */
    fun shape(photo: Grey, c: List<Point>, film: Double? = null): Double? {
        val long = max(photo.width, photo.height).toDouble()
        fun settle(r: Double) = if (!r.isFinite() || r !in 0.2..5.0) null else listOf(sqrt(2.0), 1 / sqrt(2.0)).firstOrNull { abs(r / it - 1) < 0.02 } ?: r
        if (film != null) return settle(shape(photo, c, long * film / 36))
        val usual = settle(shape(photo, c, long * 26 / 36)); val f = lens(photo, c)?.takeIf { it in long * 10 / 36..long * 140 / 36 } ?: return usual
        val r = shape(photo, c, f); val nudge = long / 800
        for (i in c.indices) for (d in listOf(Point(nudge, 0.0), Point(0.0, nudge))) {
            val moved = c.toMutableList().also { it[i] = it[i] + d }; val g = lens(photo, moved) ?: return usual
            if (abs(shape(photo, moved, g) / r - 1) >= 0.01) return usual
        }
        return settle(r)
    }

    private fun shape(photo: Grey, c: List<Point>, f: Double): Double {
        val (a, b) = edges(photo, c); fun size(n: DoubleArray) = (n[0] * n[0] + n[1] * n[1]) / (f * f) + n[2] * n[2]
        return sqrt(size(a) / size(b))
    }

    /** The lens that would make the two edges square to each other. */
    private fun lens(photo: Grey, c: List<Point>): Double? {
        val (a, b) = edges(photo, c); val f = -(a[0] * b[0] + a[1] * b[1]) / (a[2] * b[2])
        return if (f.isFinite() && f > 0) sqrt(f) else null
    }

    /** The directions of the sheet's top and left edges as the camera saw them, up to the lens. */
    private fun edges(photo: Grey, c: List<Point>): Pair<DoubleArray, DoubleArray> {
        fun h(p: Point) = doubleArrayOf(p.x - photo.width / 2.0, p.y - photo.height / 2.0, 1.0)
        fun cross(a: DoubleArray, b: DoubleArray) = doubleArrayOf(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
        fun dot(a: DoubleArray, b: DoubleArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
        val m1 = h(c[0]); val m2 = h(c[1]); val m4 = h(c[2]); val m3 = h(c[3])
        val k2 = dot(cross(m1, m4), m3) / dot(cross(m2, m4), m3); val k3 = dot(cross(m1, m4), m2) / dot(cross(m3, m4), m2)
        return DoubleArray(3) { k2 * m2[it] - m1[it] } to DoubleArray(3) { k3 * m3[it] - m1[it] }
    }

    /** From the unit square to the four corners. */
    private fun projection(c: List<Point>): DoubleArray {
        val (p0, p1, p2, p3) = c; val d1 = p1 - p2; val d2 = p3 - p2; val s = p0 - p1 + p2 - p3
        val k = d1.x * d2.y - d2.x * d1.y; val g = (s.x * d2.y - d2.x * s.y) / k; val h = (d1.x * s.y - s.x * d1.y) / k
        return doubleArrayOf(p1.x - p0.x + g * p1.x, p3.x - p0.x + h * p3.x, p0.x, p1.y - p0.y + g * p1.y, p3.y - p0.y + h * p3.y, p0.y, g, h)
    }
}
