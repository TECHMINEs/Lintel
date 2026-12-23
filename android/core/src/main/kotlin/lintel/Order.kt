package lintel

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.*

/** The workshop's sizes and rates. They are common ones to start from until somebody says that they are theirs. */
data class Rules(
    val frameFace: Double = 65.0, val rebate: Double = 12.0, val gap: Double = 3.0, val floorGap: Double = 6.0, val usualHeight: Double = 2100.0, val widthStep: Double = 25.0,
    val stock: List<Double> = listOf(2440.0, 3050.0, 3660.0, 4270.0), val kerf: Double = 4.0, val postExtra: Double = 50.0, val hinges: Int = 3, val tallHinges: Int = 4, val tallFrom: Double = 2400.0,
    val leafRate: Money? = null, val frameRate: Money? = null, val hingeRate: Money? = null, val confirmed: Boolean = false,
) { fun stepped(mm: Double) = if (widthStep > 0) (mm / widthStep).roundToLong() * widthStep else mm.roundToLong().toDouble() }

/** What a supplier calls the two hands. Never guessed: a person is shown both doors and types the words. */
data class Supplier(val name: String = "", val clockwise: String = "", val anticlockwise: String = "") {
    val fault: String? get() = when {
        name.isBlank() -> "Give the supplier a name."
        clockwise.isBlank() || anticlockwise.isBlank() -> "Type what they call each of the two doors."
        clockwise.trim().equals(anticlockwise.trim(), ignoreCase = true) -> "Both doors have the same name, so an order couldn't tell them apart."
        else -> null
    }
}

enum class Review { PENDING, ACCEPTED, REJECTED }

/** One door, as it was read and as a person left it. Nothing that was read is ever overwritten. */
data class Opening(val id: Int, val read: Door, val drawnWidth: Double, val byHand: Boolean = false, val review: Review = Review.PENDING, val changed: Door? = null, val tag: String = "", val into: String = "", val make: String = "",
                   val width: Double? = null, val height: Double? = null, val site: Double? = null, val siteKept: Boolean = false, val note: String = "", /** Which side it hinges on is settled in the building. */ val hungOnSite: Boolean = false) {
    val door get() = changed ?: read
    val hand get() = door.hand
    val isUnsure get() = review == Review.PENDING && read.confidence < 0.75 && door.kind != Kind.LIFT
    val isOrdered get() = review != Review.REJECTED && !isUnsure && door.kind != Kind.LIFT
    fun widthBy(r: Rules) = width ?: r.stepped(drawnWidth)
    fun heightBy(r: Rules) = height ?: r.usualHeight
    /** How the tape in the building differs from what would be ordered, or null. */
    fun siteGap(r: Rules): String? = site?.takeIf { !siteKept && abs(it - widthBy(r)) > 5 }?.let { "${it.roundToInt()} mm wide on site, and ${widthBy(r).roundToInt()} is ordered" }

    /** Hung on the other jamb, opening to the same side of the wall. */
    fun swapHinge() = turned(true)
    /** Opening to the other side of the wall, on the same jamb. */
    fun openOtherWay() = turned(false)
    private fun turned(alongWall: Boolean): Opening {
        val d = door; val u = d.opening.direction; val a = d.opening.a; val long = d.opening.length
        fun t(p: Point): Point { val along = (p - a).dot(u); val over = u.cross(p - a); return if (alongWall) a + u * (long - along) + u.perpendicular * over else a + u * along - u.perpendicular * over }
        val now = d.copy(leaves = d.leaves.map { Leaf(t(it.hinge), t(it.latch), t(it.tip)) })
        return copy(changed = now, review = if (review == Review.ACCEPTED) Review.PENDING else review)
    }
    fun asKind(k: Kind): Opening {
        val o = door.opening; val first = door.leaves.firstOrNull(); val u = o.direction; val side = if (first == null || u.cross(first.tip - o.a) >= 0) 1.0 else -1.0; val up = u.perpendicular * side; val w = o.length
        val leaves = when (k) { Kind.SINGLE -> listOf(Leaf(o.a, o.b, o.a + up * w)); Kind.DOUBLE -> listOf(Leaf(o.a, o.midpoint, o.a + up * (w / 2)), Leaf(o.b, o.midpoint, o.b + up * (w / 2)))
            Kind.UNEQUAL -> { val m = o.a + u * (w * 0.68); listOf(Leaf(o.a, m, o.a + up * (w * 0.68)), Leaf(o.b, m, o.b + up * (w * 0.32))) }; else -> listOf(Leaf(o.a, o.midpoint, o.midpoint), Leaf(o.midpoint, o.b, o.b)) }
        return copy(changed = door.copy(kind = k, leaves = leaves, bothWays = false), review = if (review == Review.ACCEPTED) Review.PENDING else review)
    }
}

data class Line(val tag: String, val kind: Kind, val width: Double, val height: Double, val make: String, val share: Double, val doors: List<Opening>) {
    val quantity get() = doors.size
    val clockwise get() = doors.count { it.hand == Closing.CLOCKWISE }
    val anticlockwise get() = doors.count { it.hand == Closing.ANTICLOCKWISE }
    val unhanded get() = quantity - clockwise - anticlockwise
    /** What to say of doors without a hand, or null when every one has a hand or is of a kind that has none. */
    val withoutHand: String? get() = if (unhanded == 0 || (kind != Kind.SINGLE && kind != Kind.UNEQUAL)) null else if (doors.all { it.door.bothWays }) "swings both ways"
        else (if (unhanded < quantity) "$unhanded " else "") + if (doors.count { it.hand == null } == doors.count { it.hungOnSite }) "hung on site" else "without a hand"
    val boughtIn get() = kind == Kind.SLIDING || kind == Kind.LIFT
    val key get() = "$tag|${kind.name}|${width.roundToInt()}x${height.roundToInt()}|$make"
    val name get() = tag.ifEmpty { "No tag" }
    val size get() = "${width.roundToInt()} x ${height.roundToInt()}"

    fun leaves(r: Rules): List<Pair<Double, Double>> {
        val clear = width - 2 * r.frameFace + 2 * r.rebate; val tall = floor(height - r.frameFace + r.rebate - r.gap - r.floorGap)
        if (kind == Kind.SINGLE) return listOf(floor(clear - 2 * r.gap) to tall)
        val both = clear - 3 * r.gap
        return listOf(floor(both * share) to tall, floor(both * (1 - share)) to tall)
    }
    fun hingesEach(r: Rules) = if (boughtIn) 0 else (if (kind == Kind.SINGLE) 1 else 2) * (if (height > r.tallFrom) r.tallHinges else r.hinges)
    fun leafSqFt(r: Rules): BigDecimal = if (boughtIn) BigDecimal.ZERO else leaves(r).fold(BigDecimal.ZERO) { s, (w, h) -> s + (BigDecimal(w.roundToLong()) * BigDecimal(h.roundToLong()) * BigDecimal(100)).divide(BigDecimal(3048L * 3048L), 2, RoundingMode.HALF_UP) }
    fun frameFt(r: Rules): BigDecimal = if (boughtIn) BigDecimal.ZERO else (BigDecimal((2 * height + width).roundToLong()) * BigDecimal(10)).divide(BigDecimal(3048), 2, RoundingMode.HALF_UP)

    /** One door at the workshop's rates, to the nearest rupee. Null until every rate is set. */
    fun atRates(r: Rules): Money? {
        if (boughtIn) return null
        val a = r.leafRate ?: return null; val b = r.frameRate ?: return null; val c = r.hingeRate ?: return null
        val paise = leafSqFt(r) * BigDecimal(a.paise) + frameFt(r) * BigDecimal(b.paise) + BigDecimal(hingesEach(r)) * BigDecimal(c.paise)
        return Money(paise.divide(BigDecimal(100), 0, RoundingMode.HALF_UP).toLong() * 100)
    }
}

class Order(openings: List<Opening>, val rules: Rules, val prices: Map<String, Money> = emptyMap()) {
    val lines: List<Line> = openings.filter { it.isOrdered }.groupBy { o ->
        val share = if (o.door.kind == Kind.UNEQUAL) (o.door.leaves.maxOf { it.width } / o.door.leaves.sumOf { it.width } * 100).roundToInt() / 100.0 else 0.5
        listOf(o.tag, o.door.kind, o.widthBy(rules).roundToInt(), o.heightBy(rules).roundToInt(), o.make, share)
    }.map { (k, v) -> Line(k[0] as String, k[1] as Kind, (k[2] as Int).toDouble(), (k[3] as Int).toDouble(), k[4] as String, k[5] as Double, v) }
        .sortedWith(compareBy({ it.tag.isEmpty() }, { Regex("""\D+""").find(it.tag)?.value ?: "" }, { Regex("""\d+""").find(it.tag)?.value?.toIntOrNull() ?: 0 }, { it.kind }, { -it.width }))
    val quantity get() = lines.sumOf { it.quantity }
    fun price(l: Line): Money? = prices[l.key] ?: l.atRates(rules)
    fun amount(l: Line): Money? = price(l)?.times(l.quantity)
    fun sum(discount: BigDecimal, gst: BigDecimal) = Sum.of(lines.map(::amount), discount, gst)
    val cutting by lazy { CutList.plan(lines.filter { !it.boughtIn }.flatMap { l -> List(l.quantity * 2) { l.height + rules.postExtra } + List(l.quantity) { l.width } }, rules.stock, rules.kerf) }
}

/** What to buy and how to saw it. */
class CutList(val bars: List<Bar>, val tooLong: List<Double>) {
    data class Bar(val stock: Double, val pieces: List<Double>, val left: Double)
    val waste get() = bars.sumOf { it.stock }.let { t -> if (t > 0) 1 - bars.sumOf { b -> b.pieces.sum() } / t else 0.0 }

    companion object {
        /** Fills one bar after another with whatever leaves least over, trying every combination that fits. Each piece costs a saw cut. */
        fun plan(pieces: List<Double>, stock: List<Double>, kerf: Double): CutList {
            val longest = stock.maxOrNull() ?: 0.0; val left = java.util.TreeMap<Double, Int>(reverseOrder()); val tooLong = pieces.filter { it > longest }; val bars = ArrayList<Bar>()
            for (p in pieces) if (p <= longest) left.merge(p, 1, Int::plus)
            while (left.isNotEmpty()) {
                val must = left.firstKey(); var best: Bar? = null
                for (s in stock.sorted()) { if (must > s) continue
                    var tries = 0
                    fun fill(room: Double, have: List<Double>, from: Double) {
                        val b = Bar(s, have, max(0.0, room)); val r = b.left / s; val old = best
                        if (old == null || r < old.left / old.stock - 1e-9) best = b
                        for ((p, n) in left) { if (p > from || ++tries > 4000) continue; if (have.count { it == p } < n && p <= room + 1e-9) fill(room - p - kerf, have + p, p) }
                    }
                    fill(s - must - kerf, listOf(must), must) }
                val b = best!!; bars.add(b); for (p in b.pieces) left.merge(p, -1) { a, c -> (a + c).takeIf { it > 0 } }
            }
            return CutList(bars, tooLong)
        }
    }
}
