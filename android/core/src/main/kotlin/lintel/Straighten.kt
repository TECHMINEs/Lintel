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

    /** Width over height of the real sheet, or null when the edges hardly converge or give an impossible lens. */
    fun shape(photo: Grey, c: List<Point>, film: Double? = null): Double? {
        val u0 = photo.width / 2.0; val v0 = photo.height / 2.0
        fun h(p: Point) = doubleArrayOf(p.x - u0, p.y - v0, 1.0)
        fun cross(a: DoubleArray, b: DoubleArray) = doubleArrayOf(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
        fun dot(a: DoubleArray, b: DoubleArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
        val m1 = h(c[0]); val m2 = h(c[1]); val m4 = h(c[2]); val m3 = h(c[3])
        val k2 = dot(cross(m1, m4), m3) / dot(cross(m2, m4), m3); val k3 = dot(cross(m1, m4), m2) / dot(cross(m3, m4), m2)
        val n2 = DoubleArray(3) { k2 * m2[it] - m1[it] }; val n3 = DoubleArray(3) { k3 * m3[it] - m1[it] }
        val size = max(photo.width, photo.height).toDouble()
        val far = 4 * size * size
        // With hardly any perspective the lens can't be found, and hardly matters: any long one gives the same answer.
        val lens = n2[2] * n3[2]; var f2 = if (abs(lens) > 1e-9) -(n2[0] * n3[0] + n2[1] * n3[1]) / lens else far
        // Edges that stay level in one direction don't tell. The main camera of a phone sees as a 26 mm lens does on film.
        if (abs(n2[2]) < 0.05 || abs(n3[2]) < 0.05) f2 = (size * (film ?: 26.0) / 36).pow(2)
        if (film != null) f2 = (size * film / 36).pow(2)
        if (f2 < 0.16 * size * size || f2 > 25 * size * size) return null
        val a = (n2[0] * n2[0] + n2[1] * n2[1]) / f2 + n2[2] * n2[2]; val b = (n3[0] * n3[0] + n3[1] * n3[1]) / f2 + n3[2] * n3[2]
        val r = sqrt(a / b); if (!r.isFinite() || r !in 0.2..5.0) return null
        // Paper of the A sizes is the square root of two, and a hand on a corner is only good to a few pixels.
        return listOf(sqrt(2.0), 1 / sqrt(2.0)).firstOrNull { abs(r / it - 1) < 0.025 } ?: r
    }

    /** From the unit square to the four corners. */
    private fun projection(c: List<Point>): DoubleArray {
        val (p0, p1, p2, p3) = c; val d1 = p1 - p2; val d2 = p3 - p2; val s = p0 - p1 + p2 - p3
        val k = d1.x * d2.y - d2.x * d1.y; val g = (s.x * d2.y - d2.x * s.y) / k; val h = (d1.x * s.y - s.x * d1.y) / k
        return doubleArrayOf(p1.x - p0.x + g * p1.x, p3.x - p0.x + h * p3.x, p0.x, p1.y - p0.y + g * p1.y, p3.y - p0.y + h * p3.y, p0.y, g, h)
    }
}
