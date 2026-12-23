package lintel

import kotlin.math.*
import kotlin.random.Random
import kotlin.test.*

/** Lists of sizes as people write them in messages. The lines are those that the iPhone app's reader is tested with, so that both read alike. */
class DoorListTest {
    private class Case(val text: String, w: Number, h: Number, val n: Int, val left: Int, val right: Int) { val w = w.toDouble(); val h = h.toDouble() }
    private fun ft(feet: Number, inches: Number = 0) = (feet.toDouble() * 12 + inches.toDouble()) * 25.4
    private fun only(s: String) = DoorList(s).let { l -> assertNotNull(l.lines.firstOrNull(), "$s: ${l.unread} ${l.headings}") }

    private val cases = listOf(
        Case("D1 - 3'-6\" x 7'-0\" - 5 nos", ft(3, 6), ft(7), 5, 0, 0),
        Case("D1 1050x2100 5 LH", 1050, 2100, 5, 5, 0),
        Case("3x7 4 pcs flush, left", ft(3), ft(7), 4, 4, 0),
        Case("Main door 42x84 1no teak", ft(0, 42), ft(0, 84), 1, 0, 0),
        Case("D2 900 X 2100 = 10 (6L 4R)", 900, 2100, 10, 6, 4),
        Case("2'6\"x7' - 12 nos waterproof (bath)", ft(2, 6), ft(7), 12, 0, 0),
        Case("30\"x80\" 5", ft(0, 30), ft(0, 80), 5, 0, 0),
        Case("1) 36 x 81 - 10", ft(0, 36), ft(0, 81), 10, 0, 0),
        Case("D3\t750\t2100\t6\tRH\tFlush laminate", 750, 2100, 6, 0, 6),
        Case("90x210 3", 900, 2100, 3, 0, 0),
        Case("0.9 x 2.1 m 3 nos", 900, 2100, 3, 0, 0),
        Case("D4, 900mm x 2100mm, qty: 3, left hand", 900, 2100, 3, 3, 0),
        Case("4 nos 900x2100 right", 900, 2100, 4, 0, 4),
        Case("D5 900*2100-2", 900, 2100, 2, 0, 0),
        Case("door 2 ft 6 in x 6 ft 9 in, 3 nos", ft(2, 6), ft(6, 9), 3, 0, 0),
        Case("32½ x 80¼ 2nos", ft(0, 32.5), ft(0, 80.25), 2, 0, 0),
        Case("Size 900 by 2100, 3 doors", 900, 2100, 3, 0, 0),
        Case("• 3’ x 7’ – 8 nos.", ft(3), ft(7), 8, 0, 0),
        Case("900x2100x35 6 nos", 900, 2100, 6, 0, 0),
        Case("3'x7' 5 nos @ 3200", ft(3), ft(7), 5, 0, 0),
        Case("D7 1,050 x 2,100 2 nos", 1050, 2100, 2, 0, 0),
        Case("900x2100", 900, 2100, 1, 0, 0),
        Case("D8 3 x 7 left 3, right 2", ft(3), ft(7), 5, 3, 2),
        Case("3'-6 x 7'-0 - 5", ft(3, 6), ft(7), 5, 0, 0),
        Case("3' 6 x 7' 0 5 nos", ft(3, 6), ft(7), 5, 0, 0),
        Case("3'x7'-2 nos", ft(3), ft(7), 2, 0, 0),
        Case("900x2100 left 5 nos", 900, 2100, 5, 5, 0),
        Case("12 nos 2'-9\" X 6'-9\" 30mm commercial flush RH", ft(2, 9), ft(6, 9), 12, 0, 12),
    )

    @Test fun `lines are read as people mean them`() {
        for (c in cases) { val l = only(c.text); assertEquals(c.w, l.width, 0.6, c.text); assertEquals(c.h, l.height, 0.6, c.text); assertEquals(listOf(c.n, c.left, c.right), listOf(l.quantity, l.left, l.right), c.text); assertNull(l.question, c.text) }
    }

    @Test fun `what a door is like is kept`() {
        assertEquals("Teak veneer", only("D1 900x2100 4 nos teak veneer").make); assertEquals(Kind.SLIDING, only("SD1 2400x2400 sliding aluminium 2 nos").kind)
        val g = only("double door 1500 x 2100 2nos glazed"); assertEquals(Kind.DOUBLE to "Glazed", g.kind to g.make); assertEquals(2, only("1500x2100 2 pairs").quantity); assertEquals("Bath", only("2'6\"x7' 12 nos waterproof (bath)").into)
    }

    @Test fun `doubts are asked about, and an answer settles them`() {
        val a = assertNotNull(only("3.6 x 7 - 4 nos").question); assertTrue(a.answers[0].title.startsWith("3'-6\"") && a.answers[1].title.startsWith("3'-7")); assertEquals(ft(3, 6), only(a.answers[0].line).width, 0.6); assertNull(only("2.75 x 7 4 nos").question)
        assertEquals("Is it 914 wide and 2134 high?", only("7' x 3' 2 nos").question?.text); assertEquals("Only 4 of 5 doors have a hand.", only("D1 900x2100 5 nos 3L 1R").question?.text); assertEquals("Is that 7'-2\" high, or 2 doors?", only("3'x7'-2").question?.text)
        for (s in listOf("3.6 x 7 - 4 nos", "3'x7'-2", "7' x 3' 2 nos", "36 x 7 2 nos", "300 x 600 2 nos", "D1 900x2100 5 nos 3L 1R", "D1 900x2100 3 nos 3L 1R", "D1 900x2100 3200", "D1 900 x 2100 2 nos type 7"))
            for (x in assertNotNull(DoorList(s).lines[0].question, s).answers) assertNull(DoorList(s).replacing(0, x.line).lines.single().question, "$s -> ${x.line}")
    }

    @Test fun `left means nothing until somebody says`() {
        val l = DoorList("D1 900x2100 3 nos 2L 1R"); assertEquals(listOf("Say which door the list calls left."), l.open); assertNull(l.hand(l.lines[0], 0))
        for (c in Closing.entries) { val m = l.calling(c); assertTrue(m.open.isEmpty()); assertEquals(mapOf(c to 2, c.reversed to 1), (0..2).groupingBy { m.hand(m.lines[0], it)!! }.eachCount()) }
    }

    /** From a message to a final order: every door drawn, none touching another, and nothing asked for that the site settles. */
    @Test fun `a list becomes a plan and an order`() {
        val list = DoorList("D1 1050x2100 1 no left teak\nD2 900x2100 10 nos 3L 1R (checked)\nD4 1200x2100 double 1 no glazed\nSD1 2400x2400 sliding 1").calling(Closing.CLOCKWISE); val p = ListPlan(list.leavingHands(true), "List").project
        assertEquals(13, p.openings.size); assertEquals(list.quantity, p.order.quantity); assertTrue(p.isFinal(Document.ROWS), "${p.issues.map { it.title }}"); assertFalse(ListPlan(list, "List").project.isFinal(Document.ROWS), "without a word on the other six they are missing a hand")
        val d2 = p.order.lines.first { it.tag == "D2" }; assertEquals(listOf(3, 1, 6), listOf(d2.clockwise, d2.anticlockwise, d2.unhanded)); assertTrue("6 hung on site" in Papers.csv(p)); assertTrue(String(Papers.make(p, Document.ORDER), Charsets.ISO_8859_1).contains("6 hung on site"))
        for ((i, a) in p.openings.withIndex()) for (b in p.openings.drop(i + 1)) assertFalse(a.door.box.intersects(b.door.box), "${a.id} and ${b.id}")
        assertEquals(p, Store.decode(Store.encode(p))); val g = ListPlan(list, "List").picture; assertTrue(g.width in 400..4096 && g.height in 200..4096, "${g.width} x ${g.height}"); assertTrue(g.pixels.count { it.toInt() == 20 } > 2000)
        assertEquals(400, ListPlan(DoorList("900x2100 400 nos (checked)").calling(Closing.CLOCKWISE), "L").project.openings.size)
    }

    @Test fun `titles, totals and noise are told apart, and a settled list reads the same`() {
        val l = DoorList("Doors for Example Homes\nFirst floor\nD1 900x2100 5\nD2 750x2100 3\n\nTotal 9 nos\nplease send by 5pm to 12 Example Road"); assertEquals(listOf(2, 2, 1), listOf(l.lines.size, l.headings.size, l.unread.size)); assertTrue("The list says 9 in all, and its lines come to 8." in l.open)
        val m = DoorList("D1 1050x2100 1 no left teak main door\nD2 900x2100 4 nos 3R 1L flush veneer\nSD1 2400x2400 sliding 1").calling(Closing.ANTICLOCKWISE); val again = DoorList(m.settled); assertTrue(again.open.isEmpty(), "${again.open}"); assertEquals(m.lines.map { it.copy(id = 0) }, again.lines.map { it.copy(id = 0) })
    }

    @Test fun `anything can be typed`() {
        val g = Random(9); val bits = listOf("D1", "900", "x", "2100", "3'", "6\"", "½", "nos", "L", "R", "left", "-", "=", "(", ")", "@", "₹", "\t", ",", ".", "1/2", "mm", "ft", "total", "#", "# left =", "नोट", "🚪", "3.6", "*", "\n", "  ")
        repeat(4000) { val s = List(1 + g.nextInt(13)) { bits.random(g) }.joinToString(if (g.nextBoolean()) " " else ""); val l = DoorList(s); l.open; DoorList(l.settled).open }
    }
}
