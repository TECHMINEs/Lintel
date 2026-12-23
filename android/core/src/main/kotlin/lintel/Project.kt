package lintel

import java.math.BigDecimal
import kotlin.math.*

enum class ScaleFrom { NOTHING, DOORS, PERSON }

/** One plan and everything decided about it. It never changes: each change makes a new one, which is what makes undoing certain. */
data class Project(val name: String, val drawing: String, val millimetresPerPixel: Double = 0.0, val scaleFrom: ScaleFrom = ScaleFrom.NOTHING, val scaleChecked: Boolean = false, val isPhoto: Boolean = false, /** The list of sizes this was drawn from, when there was no drawing. */ val list: String? = null, /** Lines whose real lengths a person gave, and which agree with the scale. */ val measured: List<Segment> = emptyList(), val openings: List<Opening> = emptyList(),
                   val rules: Rules = Rules(), val prices: Map<String, Money> = emptyMap(), val supplier: Supplier = Supplier(), val firm: String = "", val client: String = "", val discount: BigDecimal = BigDecimal.ZERO, val gst: BigDecimal = BigDecimal(18), val gstConfirmed: Boolean = false) {
    val order by lazy { Order(openings, rules, prices) }
    val issues by lazy { Issue.of(this) }
    fun blocking(d: Document) = issues.filter { d in it.holdsUp }
    fun isFinal(d: Document) = blocking(d).isEmpty()

    /** What the hands are called on everything made from this. The symbol of IS 4043 stays beside a supplier's word. */
    fun hand(c: Closing) = if (supplier.fault == null) "${(if (c == Closing.CLOCKWISE) supplier.clockwise else supplier.anticlockwise).trim()} (${c.symbol})" else "${c.name.lowercase()} (${c.symbol})"

    fun edit(id: Int, f: (Opening) -> Opening) = copy(openings = openings.map { if (it.id == id) f(it) else it })
    fun accept(id: Int) = edit(id) { it.copy(review = if (it.review == Review.ACCEPTED) Review.PENDING else Review.ACCEPTED) }
    /** Doubtful ones are never swept along. */
    fun acceptAll() = copy(openings = openings.map { if (it.isOrdered) it.copy(review = Review.ACCEPTED) else it })

    /** Reads the picture at a scale. Decisions go to the door that stands where theirs stood, and one whose size changed has to be accepted again. */
    fun read(t: Traced, box: Box, millimetresPerPixel: Double, from: ScaleFrom, line: Segment? = null): Project {
        val found = Drawing.doors(t, box, millimetresPerPixel).sortedWith(compareBy({ -(it.opening.midpoint.y / (box.height / 24)).toInt() }, { it.opening.midpoint.x })); val left = openings.toMutableList(); var next = (openings.maxOfOrNull { it.id } ?: 0) + 1
        val fresh = found.map { d ->
            val was = left.filter { !it.byHand }.minByOrNull { it.read.opening.midpoint.distance(d.opening.midpoint) }?.takeIf { it.read.opening.midpoint.distance(d.opening.midpoint) < 0.4 * d.width }; val w = d.width * millimetresPerPixel
            if (was != null) { left.remove(was); was.copy(read = d, drawnWidth = w, review = if (was.review == Review.ACCEPTED && abs(rules.stepped(w) - rules.stepped(was.drawnWidth)) > 5 && was.width == null) Review.PENDING else was.review) } else Opening(next++, d, w)
        }
        return copy(openings = fresh + left.filter { it.byHand }.map { it.copy(drawnWidth = it.read.width * millimetresPerPixel) }, millimetresPerPixel = millimetresPerPixel, scaleFrom = from, scaleChecked = false, measured = listOfNotNull(line))
    }

    fun add(hinge: Point, latch: Point, side: Point): Project {
        val across = (latch - hinge).unit.perpendicular; val s = if (across.dot(side - hinge) >= 0) 1.0 else -1.0; val r = hinge.distance(latch)
        val d = Door(Kind.SINGLE, listOf(Leaf(hinge, latch, hinge + across * (s * r))), Segment(hinge, latch), 1.0, listOf(Evidence("Added by you", true)))
        return copy(openings = openings + Opening((openings.maxOfOrNull { it.id } ?: 0) + 1, d, r * millimetresPerPixel, byHand = true, review = Review.ACCEPTED))
    }

    /** A person measured something. The first line sets the scale, and a second one that agrees confirms it. */
    fun agrees(line: Segment, millimetres: Double) = scaleFrom == ScaleFrom.PERSON && abs(millimetres / (line.length * millimetresPerPixel) - 1) < 0.012
    fun confirm(line: Segment) = copy(scaleChecked = true, measured = measured + line)
    /** Whether anything was measured that runs roughly this way. A line at 45 degrees speaks for both directions. */
    fun isMeasured(angle: Double) = measured.any { Angle.betweenLines(it.angle, angle) < Angle.radians(50.0) }

    companion object {
        /** People are the same size everywhere, so doors are too. A first guess until something is measured, and it never counts as more. */
        fun guess(t: Traced): Double? {
            val index = SpatialIndex(t.lines.map(::boxOf))
            val swings = t.arcs.filter { a -> abs(a.sweep) in Angle.radians(25.0)..Angle.radians(100.0) && listOf(a.startPoint, a.endPoint).any { tip -> index.query(tip, 0.06 * a.radius).any { val l = t.lines[it]; l.length > 0.9 * a.radius && l.length < 1.4 * a.radius && l.distance(a.center) < 0.1 * a.radius && Angle.betweenLines(l.angle, (tip - a.center).angle) < Angle.radians(4.0) } } }.map { it.radius }.sorted()
            // The band of sizes, a factor of 1.45 wide, that holds the most.
            var best = emptyList<Double>(); for (i in swings.indices) { val band = swings.drop(i).takeWhile { it <= swings[i] * 1.45 }; if (band.size >= best.size) best = band }
            return best.getOrNull(best.size / 2)?.let { 850 / it }
        }

        /** What a new scale would do to the doors, before it is set. */
        fun trial(p: Project, millimetresPerPixel: Double): Pair<String, String?>? {
            val w = p.openings.filter { it.review != Review.REJECTED && it.door.kind == Kind.SINGLE && !it.byHand }.map { it.read.width * millimetresPerPixel }.sorted(); if (w.isEmpty()) return null; val usual = w[w.size / 2]
            return "Single doors would be ${w.first().roundToInt()} to ${w.last().roundToInt()} mm wide." to if (usual in 560.0..1300.0) null else "Most doors would be about ${(usual / 10).roundToInt() * 10} mm wide, which doors hardly ever are."
        }
    }
}

enum class Document(val title: String) { ORDER("Door order"), QUOTATION("Quotation"), CUTTING("Cutting list"), ROWS("Plain rows") }
enum class Fix { MEASURE, LOOK, ACCEPT, SITE, WORKSHOP, PRICE, TERMS }

/** Something that has to be settled before a document is more than a draft. */
data class Issue(val title: String, val detail: String, val fix: Fix, val holdsUp: Set<Document>, val doors: List<Int> = emptyList(), val line: String? = null) {
    companion object {
        private val ALL = Document.entries.toSet()
        /** What holds something up comes first. */
        fun of(p: Project): List<Issue> = all(p).sortedBy { it.holdsUp.isEmpty() }

        private fun all(p: Project): List<Issue> = buildList {
            val live = p.openings.filter { it.isOrdered }; val unsure = p.openings.filter { it.isUnsure }; val open = live.filter { it.review != Review.ACCEPTED }; fun many(n: Int, one: String, more: String) = if (n == 1) "One $one" else "$n $more"
            fun name(o: Opening) = o.tag.ifEmpty { "Door ${o.id}" }
            if (p.scaleFrom != ScaleFrom.PERSON) add(Issue("The sizes aren't certain", if (p.scaleFrom == ScaleFrom.DOORS) "The scale is a guess from the doors themselves. Measure something you know the length of." else "Lintel couldn't tell how large this drawing is. Measure something you know the length of.", Fix.MEASURE, ALL))
            else if (p.isPhoto && live.any { it.width == null && it.site == null && !p.isMeasured(it.door.opening.angle) }) live.filter { it.width == null && it.site == null && !p.isMeasured(it.door.opening.angle) }.let { other ->
                add(Issue("The photo has only been measured one way", "${if (other.size == 1) "One door lies" else "${other.size} doors lie"} the other way, and a camera can squeeze a sheet in one direction. Measure something that runs across the first.", Fix.MEASURE, ALL, other.map { it.id }))
            } else if (!p.scaleChecked) add(Issue("The scale rests on one measurement", "If its length was mistyped, every width is wrong by as much. Measure a second thing.", Fix.MEASURE, emptySet()))
            if (unsure.isNotEmpty()) add(Issue(many(unsure.size, "find might not be a door", "finds might not be doors"), "They are left out until you say.", Fix.LOOK, ALL, unsure.map { it.id }))
            if (open.isNotEmpty()) add(Issue(many(open.size, "door hasn't been checked", "doors haven't been checked"), "Look at each on the plan: its size, and which way it hangs.", Fix.ACCEPT, setOf(Document.ORDER, Document.CUTTING, Document.ROWS), open.map { it.id }))
            for (o in live) o.siteGap(p.rules)?.let { add(Issue("${name(o)} doesn't fit its opening", "$it.", Fix.SITE, ALL, listOf(o.id))) }
            val bare = live.filter { (it.door.kind == Kind.SINGLE || it.door.kind == Kind.UNEQUAL) && it.hand == null && !it.door.bothWays && !it.hungOnSite }
            if (bare.isNotEmpty()) add(Issue(many(bare.size, "door has no hinge side", "doors have no hinge side"), "Set which side the hinges are on, or say on the list that the site decides.", Fix.ACCEPT, setOf(Document.ORDER, Document.ROWS), bare.map { it.id }))
            if (live.isEmpty() && unsure.isEmpty()) add(Issue("There are no doors on this order", "Add doors by hand, or measure something so that Lintel can look again.", Fix.MEASURE, ALL))
            if (!p.rules.confirmed) add(Issue("Your workshop's sizes haven't been confirmed", "Leaves and frames are worked out from common ones.", Fix.WORKSHOP, setOf(Document.ORDER, Document.CUTTING)))
            if (p.order.cutting.tooLong.isNotEmpty()) add(Issue("Some pieces are longer than any timber you buy", "The longest is ${p.order.cutting.tooLong.max().roundToInt()} mm.", Fix.WORKSHOP, setOf(Document.CUTTING)))
            for (l in p.order.lines) if (p.order.price(l) == null) add(Issue("${l.name}, ${l.size}, has no price", if (l.boughtIn) "Bought in, so it needs its supplier's price." else "Set your rates, or give it a price.", Fix.PRICE, setOf(Document.QUOTATION), line = l.key))
            if (p.firm.isBlank()) add(Issue("The quotation doesn't say who it is from", "Your firm's name is empty.", Fix.TERMS, setOf(Document.QUOTATION)))
            if (!p.gstConfirmed) add(Issue("The GST rate hasn't been confirmed", "${p.gst.toPlainString()}% is only a starting value.", Fix.TERMS, setOf(Document.QUOTATION)))
        }
    }
}

/** Every step back and forward. */
class History(first: Project) {
    private val past = ArrayDeque<Pair<String, Project>>(); private val future = ArrayDeque<Pair<String, Project>>()
    var now = first; private set
    val undoName get() = past.lastOrNull()?.first
    val redoName get() = future.lastOrNull()?.first
    fun change(name: String, p: Project) { if (p == now) return; past.addLast(name to now); if (past.size > 200) past.removeFirst(); future.clear(); now = p }
    fun undo() { val (n, p) = past.removeLastOrNull() ?: return; future.addLast(n to now); now = p }
    fun redo() { val (n, p) = future.removeLastOrNull() ?: return; past.addLast(n to now); now = p }
}
