package lintel

import kotlin.math.*

/**
 * A list of sizes as a drawing: every door the way it was understood, in rows, each line of the list on a row of its own. Hands and sizes can
 * then be checked by eye, and the picture can go back to whoever wrote the list.
 */
class ListPlan(private val list: DoorList, private val name: String) {
    private class Placed(val line: DoorList.Line, val nth: Int, /** Where its opening begins, in millimetres with y pointing up. */ val x: Double, val y: Double)
    private val leafOf = { l: DoorList.Line -> when (l.kind) { Kind.SINGLE -> l.width; Kind.DOUBLE -> l.width / 2; Kind.UNEQUAL -> l.width * 2 / 3; else -> 0.0 } }
    private val doors: List<Placed>; private val wide: Double; private val high: Double

    init {
        require(list.lines.isNotEmpty()) { "There is no size on this list." }; require(list.quantity <= DoorList.MOST) { "This list comes to ${list.quantity} doors. That is probably a mistake in one of its numbers." }
        // More doors to a row when there are many, so that the picture stays nearer to a square than to a ribbon.
        val row = max(8, ceil(sqrt(list.quantity * 1.6)).toInt()); val out = ArrayList<Placed>(); var y = 0.0
        for (l in list.lines) { y -= 300; for (from in 0 until l.quantity step row) { y -= leafOf(l) + 350; for (n in from until min(l.quantity, from + row)) out.add(Placed(l, n, 500 + (n - from) * (l.width + 700), y)) }; y -= 350 }
        doors = out; wide = out.maxOf { it.x + it.line.width } + 700; high = 200 - y
    }
    /** Pixels to a millimetre: a tenth, or less when the list is so long that the picture would be too large to draw. */
    private val k = min(0.12, 4000 / max(wide, high))
    private fun at(x: Double, y: Double) = Point(x * k, (y + high - 100) * k)

    private fun door(p: Placed): Door {
        val l = p.line; val a = at(p.x, p.y); val b = at(p.x + l.width, p.y); val u = (b - a).unit; val up = Point(0.0, 1.0)
        fun leaf(h: Point, way: Double, r: Double) = Leaf(h, h + u * (way * r), h + up * r)
        val w = a.distance(b); val c = list.hand(l, p.nth)
        val leaves = when (l.kind) {
            Kind.SINGLE -> when (c) { Closing.CLOCKWISE -> listOf(leaf(a, 1.0, w)); Closing.ANTICLOCKWISE -> listOf(leaf(b, -1.0, w)); null -> emptyList() }
            Kind.DOUBLE -> listOf(leaf(a, 1.0, w / 2), leaf(b, -1.0, w / 2))
            Kind.UNEQUAL -> when (c) { Closing.CLOCKWISE -> listOf(leaf(a, 1.0, w * 2 / 3), leaf(b, -1.0, w / 3)); Closing.ANTICLOCKWISE -> listOf(leaf(a, 1.0, w / 3), leaf(b, -1.0, w * 2 / 3)); null -> emptyList() }
            else -> listOf(Leaf(a, a + u * (w * 0.54), a + u * (w * 0.54)), Leaf(a + u * (w * 0.46), b, b))
        }
        return Door(l.kind, leaves, Segment(a, b), 1.0, listOf(Evidence("On your list", true)))
    }

    /** The plan with every door on it, looked over by whoever went through the list. */
    val project: Project get() = Project(name, "$name.png", 1 / k, ScaleFrom.PERSON, true, list = list.settled, openings = doors.mapIndexed { i, p ->
        val l = p.line; val d = door(p)
        Opening(i + 1, d, l.width, byHand = true, review = Review.ACCEPTED, tag = l.tag ?: "", into = l.into ?: "", make = l.make ?: "", width = l.width.roundToInt().toDouble(), height = l.height.roundToInt().toDouble(), hungOnSite = list.handsLater && d.hand == null && (l.kind == Kind.SINGLE || l.kind == Kind.UNEQUAL))
    })

    val picture: Grey get() {
        val w = ceil(wide * k).toInt().coerceAtLeast(400); val h = ceil(high * k).toInt().coerceAtLeast(200); val px = ByteArray(w * h) { -1 }
        fun dot(p: Point) { val u = p.x.roundToInt(); val v = h - 1 - p.y.roundToInt(); for (dy in 0..1) for (dx in 0..1) if (u + dx in 0 until w && v + dy in 0 until h) px[(v + dy) * w + u + dx] = 20 }
        fun line(a: Point, b: Point) { val n = (a.distance(b) * 2).toInt().coerceAtLeast(1); for (i in 0..n) dot(a + (b - a) * (i.toDouble() / n)) }
        fun wall(x0: Double, x1: Double, y: Double) { line(at(x0, y), at(x1, y)); line(at(x0, y - 150), at(x1, y - 150)) }
        for (row in doors.groupBy { it.y }.values) { var x = 0.0
            for (p in row) {
                wall(x, p.x, p.y); line(at(p.x, p.y), at(p.x, p.y - 150)); x = p.x + p.line.width; line(at(x, p.y), at(x, p.y - 150)); val d = door(p)
                if (d.kind.swings) for (l in d.leaves) { val side = (l.latch - l.hinge) * (40 / (l.width / k)); line(l.hinge, l.tip); line(l.hinge + side, l.tip + side); line(l.tip, l.tip + side)
                    val from = (l.latch - l.hinge).angle; val turn = Angle.wrap((l.tip - l.hinge).angle - from); val n = (l.width * 3).toInt(); for (i in 0..n) dot(l.hinge + Point.polar(l.width, from + turn * i / n)) }
                // Shut, because nobody has said which way it opens. A sliding one is two panels, one before the other.
                if (!d.kind.swings || d.leaves.isEmpty()) for ((a, b, y) in if (d.kind.swings) listOf(Triple(0.0, 1.0, 55.0)) else listOf(Triple(0.0, 0.54, 30.0), Triple(0.46, 1.0, 85.0))) { val x0 = p.x + a * p.line.width; val x1 = p.x + b * p.line.width; for (yy in listOf(y, y + 45)) line(at(x0, p.y - yy), at(x1, p.y - yy)); for (xx in listOf(x0, x1)) line(at(xx, p.y - y), at(xx, p.y - y - 45)) }
            }
            wall(x, x + 300, row[0].y)
        }
        return Grey(w, h, px)
    }
}
