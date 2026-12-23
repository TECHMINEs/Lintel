package lintel

import kotlin.math.*

/** A place on a drawing, with y pointing up. */
data class Point(val x: Double, val y: Double) {
    operator fun plus(o: Point) = Point(x + o.x, y + o.y)
    operator fun minus(o: Point) = Point(x - o.x, y - o.y)
    operator fun times(k: Double) = Point(x * k, y * k)
    fun dot(o: Point) = x * o.x + y * o.y
    fun cross(o: Point) = x * o.y - y * o.x
    val length get() = hypot(x, y)
    val unit: Point get() { val l = length; return if (l > 0) Point(x / l, y / l) else ZERO }
    val angle get() = atan2(y, x)
    /** A quarter turn anticlockwise. */
    val perpendicular get() = Point(-y, x)
    fun distance(o: Point) = hypot(x - o.x, y - o.y)

    companion object {
        val ZERO = Point(0.0, 0.0)
        fun polar(r: Double, a: Double) = Point(r * cos(a), r * sin(a))
        fun midpoint(a: Point, b: Point) = Point((a.x + b.x) / 2, (a.y + b.y) / 2)
    }
}

object Angle {
    fun radians(d: Double) = d * PI / 180
    fun degrees(r: Double) = r * 180 / PI
    /** Into the half turn either way: above minus pi, up to pi. */
    fun wrap(a: Double): Double { var r = (a + PI) % (2 * PI); if (r <= 0) r += 2 * PI; return r - PI }
    /** How far two lines are from running the same way, whichever ends come first. From 0 to a quarter turn. */
    fun betweenLines(a: Double, b: Double): Double { val d = abs(wrap(a - b)); return min(d, PI - d) }
}

data class Segment(val a: Point, val b: Point) {
    val length get() = a.distance(b)
    val direction get() = (b - a).unit
    val angle get() = (b - a).angle
    val midpoint get() = Point.midpoint(a, b)
    fun distance(p: Point): Double {
        val d = b - a; val l2 = d.dot(d)
        if (l2 <= 0) return a.distance(p)
        return p.distance(a + d * max(0.0, min(1.0, (p - a).dot(d) / l2)))
    }
    /** From the endless line through it. */
    fun lineDistance(p: Point) = abs((p - a).cross(direction))
    fun reversed() = Segment(b, a)
}

/** Part of a circle, from [start] by [sweep], both in radians and anticlockwise. */
data class Arc(val center: Point, val radius: Double, val start: Double, val sweep: Double) {
    val end get() = start + sweep
    val startPoint get() = at(0.0)
    val endPoint get() = at(1.0)
    fun at(t: Double) = center + Point.polar(radius, start + sweep * t)
    val box: Box get() = Box.of((0..16).map { at(it / 16.0) })

    class Fit(val center: Point, val radius: Double, val worst: Double)

    companion object {
        /** The circle that comes nearest to all the points, and how far the worst of them is from it. */
        fun fit(pts: List<Point>): Fit? {
            if (pts.size < 3) return null
            val n = pts.size.toDouble(); val mx = pts.sumOf { it.x } / n; val my = pts.sumOf { it.y } / n
            var suu = 0.0; var svv = 0.0; var suv = 0.0; var suuu = 0.0; var svvv = 0.0; var suvv = 0.0; var svuu = 0.0
            for (p in pts) {
                val u = p.x - mx; val v = p.y - my
                suu += u * u; svv += v * v; suv += u * v; suuu += u * u * u; svvv += v * v * v; suvv += u * v * v; svuu += v * u * u
            }
            val det = suu * svv - suv * suv
            if (abs(det) <= 1e-12 * max(suu, svv) * max(suu, svv)) return null
            val r1 = (suuu + suvv) / 2; val r2 = (svvv + svuu) / 2; val uc = (r1 * svv - r2 * suv) / det; val vc = (r2 * suu - r1 * suv) / det
            val c = Point(mx + uc, my + vc); val r = sqrt(uc * uc + vc * vc + (suu + svv) / n)
            return Fit(c, r, pts.maxOf { abs(it.distance(c) - r) })
        }

        fun through(from: Point, via: Point, to: Point, center: Point, radius: Double): Arc {
            val a0 = (from - center).angle; val toVia = Angle.wrap((via - center).angle - a0); var sweep = Angle.wrap((to - center).angle - a0)
            if (toVia > 0 && sweep < 0) sweep += 2 * PI
            if (toVia < 0 && sweep > 0) sweep -= 2 * PI
            return Arc(center, radius, a0, sweep)
        }
    }
}

data class Box(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double) {
    val width get() = max(0.0, maxX - minX)
    val height get() = max(0.0, maxY - minY)
    val center get() = Point((minX + maxX) / 2, (minY + maxY) / 2)
    val diagonal get() = hypot(width, height)
    /** Smaller by [d] on every side, or larger when [d] is negative. */
    fun inset(d: Double) = Box(minX + d, minY + d, maxX - d, maxY - d)
    fun contains(p: Point) = p.x in minX..maxX && p.y in minY..maxY
    fun intersects(o: Box) = minX <= o.maxX && maxX >= o.minX && minY <= o.maxY && maxY >= o.minY

    companion object {
        fun of(p: Collection<Point>) = if (p.isEmpty()) Box(0.0, 0.0, 0.0, 0.0) else Box(p.minOf { it.x }, p.minOf { it.y }, p.maxOf { it.x }, p.maxOf { it.y })
        fun of(vararg p: Point) = of(p.toList())
    }
}

/** Finds the boxes near a place without looking at all of them. */
class SpatialIndex(private val boxes: List<Box>) {
    private val all = Box(boxes.minOfOrNull { it.minX } ?: 0.0, boxes.minOfOrNull { it.minY } ?: 0.0, boxes.maxOfOrNull { it.maxX } ?: 0.0, boxes.maxOfOrNull { it.maxY } ?: 0.0)
    private val side = max(1, min(400, sqrt(boxes.size.toDouble()).toInt()))
    private val w = max(all.width / side, 1e-9); private val h = max(all.height / side, 1e-9)
    private val cells = arrayOfNulls<ArrayList<Int>>(side * side)
    private var stamp = IntArray(boxes.size); private var turn = 0

    init { boxes.forEachIndexed { i, b -> each(b) { c -> (cells[c] ?: ArrayList<Int>().also { cells[c] = it }).add(i) } } }

    private inline fun each(b: Box, f: (Int) -> Unit) {
        val x0 = ((b.minX - all.minX) / w).toInt().coerceIn(0, side - 1); val x1 = ((b.maxX - all.minX) / w).toInt().coerceIn(0, side - 1)
        val y0 = ((b.minY - all.minY) / h).toInt().coerceIn(0, side - 1); val y1 = ((b.maxY - all.minY) / h).toInt().coerceIn(0, side - 1)
        for (y in y0..y1) for (x in x0..x1) f(y * side + x)
    }

    fun query(b: Box): List<Int> {
        val out = ArrayList<Int>(); turn += 1
        each(b) { c -> cells[c]?.forEach { i -> if (stamp[i] != turn) { stamp[i] = turn; if (boxes[i].intersects(b)) out.add(i) } } }
        out.sort()
        return out
    }
    fun query(p: Point, radius: Double) = query(Box(p.x - radius, p.y - radius, p.x + radius, p.y + radius))
}

fun boxOf(s: Segment) = Box.of(s.a, s.b)
