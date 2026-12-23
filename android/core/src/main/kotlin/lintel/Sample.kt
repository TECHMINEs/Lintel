package lintel

import kotlin.math.*

/** A made-up flat to try the app on, drawn by the app itself. Six doors: four single, a pair and a sliding one. */
object Sample {
    private const val PER_METRE = 160.0
    private const val WALL = 0.15

    fun flat(): Grey {
        val g = Pen(((12.4) * PER_METRE).toInt(), ((9.4) * PER_METRE).toInt())
        // Outer walls, and the ones between the rooms, each with its openings from and to.
        g.wall(0.0, 0.0, 11.0, true, 4.6 to 5.65); g.wall(8.0 - WALL, 0.0, 11.0, true, 1.2 to 2.9, 7.0 to 8.8)
        g.wall(0.0, 0.0, 8.0, false); g.wall(11.0 - WALL, 0.0, 8.0, false, 4.9 to 6.9)
        g.wall(4.0, 0.0, 11.0, true, 2.5 to 3.4, 4.5 to 6.3, 8.4 to 9.3); g.wall(4.0, 4.0, 8.0, false, 6.4 to 7.15); g.wall(7.0, 0.0, 8.0, false, 2.9 to 3.7)
        // Windows: glass in the middle of the wall.
        for ((x0, x1) in listOf(1.2 to 2.9, 7.0 to 8.8)) for (y in listOf(7.85, 7.925, 8.0)) g.line(x0, y, x1, y)
        // Doors: hinge, which way the opening runs from it, and to which side it opens.
        g.door(4.6, WALL, 1.05, 0.0, 1); g.door(3.4, 4.0 + WALL, 0.9, 180.0, -1); g.door(8.4, 4.0 + WALL, 0.9, 0.0, 1); g.door(4.0, 6.4, 0.75, 90.0, 1); g.door(7.0 + WALL, 3.7, 0.8, -90.0, 1)
        g.door(4.5, 4.0, 0.9, 0.0, -1); g.door(6.3, 4.0, 0.9, 180.0, 1)
        for ((y0, x) in listOf(4.9 to 10.88, 5.87 to 10.93)) g.box(x, y0, x + 0.045, y0 + 1.03)
        // A bed, a table and a sink, which are none of them doors.
        g.box(0.4, 5.3, 2.4, 7.1); g.line(0.8, 5.3, 0.8, 7.1); g.box(1.4, 1.2, 3.0, 2.2); g.box(8.4, 0.5, 9.0, 0.95); g.circle(8.7, 0.72, 0.15)
        return g.done()
    }

    private class Pen(val w: Int, val h: Int) {
        private val px = ByteArray(w * h) { -1 }
        private fun at(m: Double) = (m + 0.7) * PER_METRE
        private fun dot(x: Double, y: Double) { val u = x.roundToInt(); val v = h - 1 - y.roundToInt(); for (dy in 0..1) for (dx in 0..1) if (u + dx in 0 until w && v + dy in 0 until h) px[(v + dy) * w + u + dx] = 20 }
        fun line(x0: Double, y0: Double, x1: Double, y1: Double) { val n = (hypot(x1 - x0, y1 - y0) * PER_METRE * 2).toInt().coerceAtLeast(1); for (i in 0..n) { val t = i.toDouble() / n; dot(at(x0 + (x1 - x0) * t), at(y0 + (y1 - y0) * t)) } }
        fun box(x0: Double, y0: Double, x1: Double, y1: Double) { line(x0, y0, x1, y0); line(x1, y0, x1, y1); line(x1, y1, x0, y1); line(x0, y1, x0, y0) }
        fun circle(x: Double, y: Double, r: Double) = turn(x, y, r, 0.0, 360.0)
        private fun turn(x: Double, y: Double, r: Double, from: Double, by: Double) { val n = (abs(by) / 180 * PI * r * PER_METRE * 2).toInt(); for (i in 0..n) { val a = (from + by * i / n) * PI / 180; dot(at(x + r * cos(a)), at(y + r * sin(a))) } }
        /** Two lines, [WALL] apart, left open where there is a door or a window. */
        fun wall(across: Double, from: Double, to: Double, level: Boolean, vararg open: Pair<Double, Double>) {
            var at = from
            for ((a, b) in open.sortedBy { it.first } + (to to to)) { if (level) box(at, across, a, across + WALL) else box(across, at, across + WALL, a); at = b }
        }
        /** The opening runs from the hinge at [way] degrees, and [side] is +1 when the leaf stands to the left of it. */
        fun door(x: Double, y: Double, size: Double, way: Double, side: Int) {
            val a = way * PI / 180; val o = a + side * PI / 2; val dx = cos(a) * 0.04; val dy = sin(a) * 0.04
            line(x, y, x + size * cos(o), y + size * sin(o)); line(x + dx, y + dy, x + dx + size * cos(o), y + dy + size * sin(o)); line(x + size * cos(o), y + size * sin(o), x + dx + size * cos(o), y + dy + size * sin(o)); turn(x, y, size, way, side * 90.0)
        }
        fun done() = Grey(w, h, px)
    }
}
