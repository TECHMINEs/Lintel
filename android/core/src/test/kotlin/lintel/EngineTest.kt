package lintel

import java.io.File
import java.math.BigDecimal
import kotlin.math.*
import kotlin.test.*

class EngineTest {
    private val rates = Rules(leafRate = Money.parse("420"), frameRate = Money.parse("160"), hingeRate = Money.parse("85"), confirmed = true)
    /** A door whose opening runs to the right from [x], hinged on the left or the right and opening upwards. */
    private fun door(x: Double, w: Double, left: Boolean = true, kind: Kind = Kind.SINGLE, sure: Double = 0.95): Door {
        val a = Point(x, 0.0); val b = Point(x + w, 0.0)
        val leaves = when (kind) { Kind.SINGLE -> listOf(if (left) Leaf(a, b, Point(x, w)) else Leaf(b, a, Point(x + w, w))); Kind.DOUBLE -> listOf(Leaf(a, Point(x + w / 2, 0.0), Point(x, w / 2)), Leaf(b, Point(x + w / 2, 0.0), Point(x + w, w / 2))); else -> listOf(Leaf(a, b, b)) }
        return Door(kind, leaves, Segment(a, b), sure)
    }
    private fun plan(vararg o: Opening) = Project("Test", "x.png", 1.0, ScaleFrom.PERSON, true, openings = o.toList(), rules = rates, firm = "Example Doors", gstConfirmed = true)

    /** What the iPhone app printed for its sample flat. Both have to arrive at the same rupee. */
    @Test fun `sizes and prices agree with the iPhone app`() {
        fun line(w: Double, kind: Kind = Kind.SINGLE) = Order(listOf(Opening(1, door(0.0, w, kind = kind), w, tag = "D")), rates).let { it.lines.single() to it }
        for ((w, leaf, price) in listOf(Triple(1050.0, "938 x 2038", 11_654L), Triple(900.0, "788 x 2038", 10_194L), Triple(925.0, "813 x 2038", 10_433L), Triple(750.0, "638 x 2038", 8_733L), Triple(625.0, "513 x 2038", 7_513L))) {
            val (l, o) = line(w); assertEquals(leaf, Papers.leaf(l, rates)); assertEquals(Money(price * 100), o.price(l), "$w")
        }
        val (pair, o) = line(1200.0, Kind.DOUBLE); assertEquals("2 of 542 x 2038", Papers.leaf(pair, rates)); assertEquals(Money(1_333_300), o.price(pair))
        val s = Sum.of(listOf(Money(10_263_600)), BigDecimal.ZERO, BigDecimal(18))!!
        assertEquals("₹18,474.48", s.tax.text()); assertEquals("₹1,21,110.48", s.payable.text())
    }

    @Test fun `money is exact and typed amounts are read`() {
        assertEquals(Money(42_050), Money.parse("420.50")); assertEquals(Money(125_000), Money.parse("₹1,250")); for (bad in listOf("", "abc", "-5", "1.234", "1e5")) assertNull(Money.parse(bad), bad)
        assertEquals("₹12,34,56,789.05", Money(12_345_678_905).text()); assertEquals("₹0", Money.ZERO.text(short = true))
        assertNull(Sum.of(emptyList(), BigDecimal(101), BigDecimal(18)))
    }

    @Test fun `hands follow the drawing and every correction`() {
        val o = Opening(1, door(0.0, 900.0), 900.0, review = Review.ACCEPTED); assertEquals(Closing.CLOCKWISE, o.hand)
        assertEquals(Closing.ANTICLOCKWISE, o.swapHinge().hand); assertEquals(Closing.ANTICLOCKWISE, o.openOtherWay().hand); assertEquals(Closing.CLOCKWISE, o.swapHinge().openOtherWay().hand)
        val twice = o.swapHinge().swapHinge().door.leaves.single(); assertTrue(twice.hinge.distance(o.read.leaves[0].hinge) < 1e-6 && twice.tip.distance(o.read.leaves[0].tip) < 1e-6)
        assertEquals(Review.PENDING, o.swapHinge().review, "a door that was changed has to be accepted again")
        // Turning the whole plan round changes no hand.
        for (d in 0 until 360 step 30) { val t = { p: Point -> Point.polar(p.length, p.angle + Angle.radians(d.toDouble())) }; val l = o.read.leaves[0]; assertEquals(Closing.CLOCKWISE, Leaf(t(l.hinge), t(l.latch), t(l.tip)).closing) }
    }

    @Test fun `nothing is final until it has been settled`() {
        var p = Project("Test", "x.png", 1.0, ScaleFrom.DOORS, openings = listOf(Opening(1, door(0.0, 900.0), 900.0), Opening(2, door(3000.0, 800.0, sure = 0.6), 800.0)))
        assertTrue(Document.entries.none { p.isFinal(it) }); assertEquals(1, p.order.quantity, "a doubtful find is left out")
        p = p.copy(scaleFrom = ScaleFrom.PERSON, scaleChecked = true, rules = rates).edit(2) { it.copy(review = Review.REJECTED) }.acceptAll()
        assertTrue(p.isFinal(Document.ORDER), "${p.blocking(Document.ORDER).map { it.title }}"); assertFalse(p.isFinal(Document.QUOTATION))
        p = p.copy(firm = "Example Doors", gstConfirmed = true); assertTrue(p.isFinal(Document.QUOTATION))
        p = p.edit(1) { it.copy(site = 880.0) }; assertFalse(p.isFinal(Document.ORDER)); assertEquals(Fix.SITE, p.blocking(Document.ORDER).single().fix); assertEquals(900.0, p.order.lines.single().width, "measuring changes nothing by itself")
        assertTrue(p.edit(1) { it.copy(siteKept = true) }.isFinal(Document.ORDER)); assertEquals(1, p.edit(1) { it.copy(site = 904.0) }.let { q -> if (q.isFinal(Document.ORDER)) 1 else 0 })
    }

    @Test fun `a photo has to be measured both ways`() {
        val across = Segment(Point(0.0, 0.0), Point(3000.0, 10.0)); val down = Segment(Point(0.0, 0.0), Point(5.0, 3000.0)); val l = door(0.0, 900.0).leaves[0]; fun turn(p: Point) = Point(-p.y, p.x + 9000)
        val up = Door(Kind.SINGLE, listOf(Leaf(turn(l.hinge), turn(l.latch), turn(l.tip))), Segment(turn(l.hinge), turn(l.latch)), 0.95)
        val p = plan(Opening(1, door(0.0, 900.0), 900.0, review = Review.ACCEPTED), Opening(2, up, 900.0, review = Review.ACCEPTED)).copy(isPhoto = true, measured = listOf(across))
        assertEquals(listOf(2), p.blocking(Document.ORDER).single().doors); assertTrue(p.confirm(down).isFinal(Document.ORDER)); assertFalse(p.confirm(across).isFinal(Document.ORDER))
        assertTrue(p.copy(isPhoto = false).isFinal(Document.ORDER)); assertTrue(p.edit(2) { it.copy(width = 900.0) }.isFinal(Document.ORDER)); assertEquals(p, Store.decode(Store.encode(p)))
    }

    @Test fun `a supplier's own words are used, and never words that can't tell doors apart`() {
        val p = plan(Opening(1, door(0.0, 900.0), 900.0, review = Review.ACCEPTED, tag = "D1")); assertEquals("clockwise (5)", p.hand(Closing.CLOCKWISE))
        val s = p.copy(supplier = Supplier("North", "Lefty", "Righty")); assertEquals("Lefty (5)", s.hand(Closing.CLOCKWISE)); assertTrue(Papers.csv(s).contains("Lefty (5),Righty (6)")); assertTrue(String(Papers.make(s, Document.ORDER), Charsets.ISO_8859_1).contains("Lefty \\(5\\) at North"))
        assertEquals("clockwise (5)", p.copy(supplier = Supplier("North", "left", " Left ")).hand(Closing.CLOCKWISE))
    }

    @Test fun `letters a PDF can't show are named`() {
        val p = plan(Opening(1, door(0.0, 900.0), 900.0, tag = "D1")); assertEquals("", Papers.lost(p)); assertEquals("नो", Papers.lost(p.copy(client = "नो नो")).trim())
        val pair = Line("D", Kind.UNEQUAL, 1225.0, 2100.0, "", 0.69, emptyList()); assertEquals("765 + 344 x 2038", Papers.leaf(pair, rates))
    }

    @Test fun `every bar adds up and every piece is cut once`() {
        val rnd = java.util.Random(7)
        repeat(60) {
            val pieces = List(1 + rnd.nextInt(24)) { if (rnd.nextInt(3) < 2) 2150.0 else 600.0 + rnd.nextInt(14) * 50 }; val c = CutList.plan(pieces, Rules().stock, 4.0)
            assertEquals(pieces.sorted(), c.bars.flatMap { it.pieces }.sorted()); assertTrue(c.bars.all { b -> b.pieces.sum() + 4.0 * (b.pieces.size - 1) <= b.stock + 1e-6 && b.stock in Rules().stock })
        }
        assertEquals(listOf(5000.0), CutList.plan(listOf(5000.0, 900.0), Rules().stock, 4.0).tooLong)
    }

    @Test fun `a project survives the disk, a damaged file and a newer Lintel`() {
        val dir = File.createTempFile("lintel", "").let { it.delete(); it.mkdirs(); it }
        try {
            val s = Store(dir); val p = plan(Opening(1, door(0.0, 900.0), 900.0, tag = "D\"1\"\n", note = "₹ नोट", site = 890.5), Opening(2, door(2000.0, 1200.0, kind = Kind.DOUBLE), 1200.0).swapHinge()).copy(prices = mapOf("a|b" to Money(5)), supplier = Supplier("N", "l", "r"), discount = BigDecimal("2.5"))
            s.save("a", p); assertEquals(p, s.load("a")!!.first); val q = p.copy(client = "New"); s.save("a", q); assertEquals(q to false, s.load("a"))
            File(dir, "a.json").writeText("{\"lintel\":1,\"doors\":[{"); assertEquals(p to true, s.load("a"), "the version before it comes back, and says so")
            assertFailsWith<IllegalArgumentException> { Store.decode("{\"lintel\":99}") }; assertFailsWith<IllegalArgumentException> { Store.decode("[]") }; assertNull(s.load("none")); assertEquals(listOf("a"), s.ids())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `every step can be taken back and made again`() {
        val h = History(plan(Opening(1, door(0.0, 900.0), 900.0))); val first = h.now
        h.change("Swap", h.now.edit(1) { it.swapHinge() }); h.change("Width", h.now.edit(1) { it.copy(width = 850.0) }); val last = h.now
        h.undo(); h.undo(); assertEquals(first, h.now); assertNull(h.undoName); h.redo(); h.redo(); assertEquals(last, h.now); assertEquals("Width", h.undoName)
        h.undo(); h.change("Tag", h.now.edit(1) { it.copy(tag = "D9") }); assertNull(h.redoName)
    }

    @Test fun `spreadsheets can't be made to run anything`() { assertTrue(Papers.csv(plan(Opening(1, door(0.0, 900.0), 900.0, tag = "=1+1", make = "Teak, \"A\""))).let { "'=1+1," in it && "\"Teak, \"\"A\"\"\"" in it }) }

    /** A room with a door, drawn as a scanner would give it, found again to within a centimetre. Decisions stay with it at a new scale. */
    @Test fun `a door is found on a picture and keeps its decisions`() {
        val w = 1400; val h = 1000; val px = ByteArray(w * h) { -1 }
        fun dot(x: Double, y: Double) { for (dy in -1..1) for (dx in -1..1) { val u = x.roundToInt() + dx; val v = h - 1 - (y.roundToInt() + dy); if (u in 0 until w && v in 0 until h) px[v * w + u] = 0 } }
        fun line(a: Point, b: Point) { val n = (a.distance(b) * 2).toInt().coerceAtLeast(1); for (i in 0..n) { val p = a + (b - a) * (i.toDouble() / n); dot(p.x, p.y) } }
        fun box(x: Double, y: Double, u: Double, v: Double) { line(Point(x, y), Point(u, y)); line(Point(u, y), Point(u, v)); line(Point(u, v), Point(x, v)); line(Point(x, v), Point(x, y)) }
        // 5 mm to a pixel: a wall 200 thick with an opening of 900 in it, inside a building of 6 metres.
        box(100.0, 400.0, 500.0, 440.0); box(680.0, 400.0, 1300.0, 440.0); box(60.0, 60.0, 1340.0, 940.0); line(Point(500.0, 440.0), Point(500.0, 620.0)); for (i in 0..400) { val a = PI / 2 * i / 400; dot(500 + 180 * cos(a), 440 + 180 * sin(a)) }
        val t = assertNotNull(Tracer.of(Grey(w, h, px))).trace(); val box = Box(0.0, 0.0, w.toDouble(), h.toDouble())
        var p = Project("T", "x").read(t, box, 5.0, ScaleFrom.PERSON); val o = p.openings.single(); assertEquals(Kind.SINGLE, o.door.kind); assertEquals(Closing.CLOCKWISE, o.hand); assertEquals(900.0, o.drawnWidth, 15.0)
        assertEquals(850 / 180.0, assertNotNull(Project.guess(t)), 0.1); assertNotNull(Project.trial(p, 50.0)!!.second); assertNull(Project.trial(p, 5.0)!!.second)
        p = p.edit(o.id) { it.copy(tag = "D7", review = Review.ACCEPTED) }.read(t, box, 5.5, ScaleFrom.PERSON); assertEquals("D7", p.openings.single().tag); assertEquals(Review.PENDING, p.openings.single().review, "its size changed, so it has to be looked at again")
    }
}
