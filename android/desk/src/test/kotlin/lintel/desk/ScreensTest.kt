package lintel.desk

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import lintel.*
import lintel.ui.*
import org.junit.*
import java.io.File
import java.nio.file.Files
import kotlin.test.*
import kotlin.test.Test

/** The app's own screens, worked as fingers would work them. */
@OptIn(ExperimentalTestApi::class)
class ScreensTest {
    @get:Rule val rule = createComposeRule()
    private lateinit var home: File; private lateinit var phone: Computer; private lateinit var app: App
    private var window by mutableStateOf(DpSize(400.dp, 860.dp))

    @Before fun open() { home = Files.createTempDirectory("lintel-test").toFile(); phone = Computer(home); app = App(phone) }
    @After fun clean() { home.deleteRecursively() }
    private fun show() = rule.setContent { Box(Modifier.size(window)) { LintelScreen(app, computerFaces) } }
    private fun press(text: String) { rule.onNodeWithText(text).performScrollToIfNeeded().performClick(); rule.waitForIdle() }
    private fun SemanticsNodeInteraction.performScrollToIfNeeded() = apply { runCatching { performScrollTo() } }
    private fun named(name: String) = rule.onNodeWithContentDescription(name)
    /** The place on the window of a place on the plan. The canvas is found by the plan's own size. */
    private fun touch(vararg p: Point) = rule.onNode(hasTestTag("plan")).performTouchInput { for (q in p) { down(app.view.toScreen(q)); up(); advanceEventTime(600) } }.also { rule.waitForIdle() }
    private val mm = 160 / 1000.0
    private fun plan(x: Double, y: Double) = Point((x + 700) * mm, (y + 700) * mm)
    private fun type(field: String, s: String) { named(field).performScrollToIfNeeded().performTextReplacement(s); named(field).performImeAction(); rule.waitForIdle() }

    @Test fun `from a drawing to a final order by touch`() {
        show(); press("Sample"); assertEquals(7, app.project!!.openings.size); assertEquals(Page.PLAN, app.page)
        press("Measure"); touch(plan(0.0, 8000.0), plan(11_000.0, 8000.0)); type("Its real length", "11000"); press("Set the scale")
        val p = app.project!!; assertEquals(ScaleFrom.PERSON, p.scaleFrom); assertEquals(1000 / 160.0, p.millimetresPerPixel, 0.03)
        // The flat was drawn with these widths, going down the sheet.
        assertEquals(listOf(750.0, 800.0, 900.0, 900.0, 1050.0, 1800.0, 2000.0), p.openings.map { it.widthBy(p.rules) }.sorted())
        // A second length, down the sheet, confirms the scale.
        named("Measure").performClick(); touch(plan(0.0, 0.0), plan(0.0, 8000.0)); type("Its real length", "8 m"); rule.onNodeWithText("That agrees with the present scale.").assertExists(); press("It agrees. Keep the scale"); assertTrue(app.project!!.scaleChecked)
        // Every door is looked at in turn and accepted.
        touch(app.project!!.openings.first { it.door.kind == Kind.SINGLE }.door.let { Point.midpoint(it.leaves[0].hinge, it.leaves[0].tip) }); assertNotNull(app.selected)
        repeat(7) { press("Accept"); if (app.next() != null) press("Next") }
        assertTrue(app.project!!.openings.all { it.review == Review.ACCEPTED })
        // What is left is the workshop, which the list leads to.
        rule.onNodeWithText("Check", substring = true).performClick(); press("Open the workshop"); press("These are my workshop's sizes"); assertTrue(app.project!!.isFinal(Document.ORDER))
        named("Back to the plan").performClick(); rule.onNodeWithText("Order").performClick(); rule.onAllNodesWithText("Share")[0].performScrollTo().performClick()
        assertEquals("Sample flat door order.pdf", phone.shared.single().name); assertTrue(String(phone.shared.single().data, Charsets.ISO_8859_1).startsWith("%PDF-1.4"))
        // Closed and opened again, it is the same to the last detail.
        val last = app.project!!; named("Back to the plan").performClick(); named("All plans").performClick(); rule.onNodeWithText("7 doors, ready to order").assertExists(); press("Sample flat"); assertEquals(last, app.project)
    }

    @Test fun `prices, tax and drafts`() {
        show(); press("Sample"); rule.onNodeWithText("Order").performClick(); rule.onAllNodesWithText("Share the draft")[0].performScrollTo().performClick(); assertTrue(phone.shared.single().name.contains("DRAFT"))
        rule.runOnIdle { app.settle("Rates") { it.copy(rules = it.rules.copy(leafRate = Money.parse("420"), frameRate = Money.parse("160"), hingeRate = Money.parse("85"))) } }
        type("From, your firm", "Example Doors"); type("Discount %", "2.5"); assertEquals("Example Doors", app.project!!.firm); assertEquals("2.5", app.project!!.discount.toPlainString())
        type("GST %", "500"); rule.onNodeWithText("Type a percentage from 0 to 100.").assertExists(); assertEquals("18", app.project!!.gst.toPlainString(), "a rate that can't be is not taken")
        assertEquals("Example Doors", App(phone).habit.firm, "the next plan starts with it")
    }

    /** Two fingers either side of the middle of the plan, moving apart. */
    private fun spread(from: Float, to: Float) { rule.onNode(hasTestTag("plan")).performTouchInput { pinch(center - Offset(from, 0f), center - Offset(to, 0f), center + Offset(from, 0f), center + Offset(to, 0f)) }; rule.waitForIdle() }

    @Test fun `two fingers move and zoom the plan and never measure it`() {
        show(); press("Sample"); val was = app.view.zoom; val mid = Offset(app.view.size.width / 2f, app.view.size.height / 2f); val c = app.view.toPlan(mid)
        spread(40f, 120f); assertTrue(app.view.zoom > was * 2.2, "${app.view.zoom / was}"); assertTrue(app.view.toPlan(mid).distance(c) * app.view.zoom < 12, "what is between the fingers stays there")
        // One finger moves it, and the plan goes with the finger.
        val before = app.view.toPlan(mid); rule.onNode(hasTestTag("plan")).performTouchInput { swipe(center, center + Offset(100f, 60f), 200) }; rule.waitForIdle(); val by = app.view.toScreen(before) - mid; assertTrue(by.x in 75f..101f && by.y in 40f..61f, "$by")
        named("Measure").performClick(); spread(40f, 60f); assertEquals(0, app.points.size)
        named("Put the tool away").performClick(); named("Show the whole plan").performClick(); rule.waitForIdle(); assertEquals(was, app.view.zoom, was * 0.02)
        // The place that was zoomed to is still there after another page.
        spread(40f, 120f); val now = app.view.zoom; rule.onNodeWithText("Order").performClick(); rule.onNodeWithText("Plan").performClick(); rule.waitForIdle(); assertEquals(now, app.view.zoom, 1e-6)
    }

    @Test fun `corrections can be undone and done again`() {
        show(); press("Sample"); val o = app.project!!.openings.first { it.door.kind == Kind.SINGLE }; rule.runOnIdle { app.selected = o.id }; val first = app.project
        press("Hinge on the other side"); assertEquals(o.hand!!.reversed, app.project!!.openings.first { it.id == o.id }.hand)
        press("Double"); assertEquals(Kind.DOUBLE, app.project!!.openings.first { it.id == o.id }.door.kind)
        type("Opening width", "3'-0\""); assertEquals(914.4, app.project!!.openings.first { it.id == o.id }.width!!, 0.01)
        named("Undo: Width").performClick(); named("Undo: Change the kind").performClick(); named("Undo: Hinge on the other side").performClick(); rule.waitForIdle(); assertEquals(first, app.project)
        repeat(3) { rule.onNodeWithContentDescription("Do again", substring = true).performClick() }; rule.waitForIdle(); assertEquals(914.4, app.project!!.openings.first { it.id == o.id }.width!!, 0.01)
        named("Close").performClick(); assertNull(app.selected)
    }

    @Test fun `a missing door is added by hand`() {
        show(); press("Sample"); named("Add a door").performClick(); rule.onNodeWithText("Touch the hinge side of the opening.").assertExists()
        touch(plan(1500.0, 4000.0), plan(2300.0, 4000.0), plan(2300.0, 5000.0)); assertEquals(8, app.project!!.openings.size)
        val d = app.project!!.openings.last(); assertTrue(d.byHand && d.review == Review.ACCEPTED); assertEquals(Closing.CLOCKWISE, d.hand); assertEquals(d.id, app.selected)
    }

    @Test fun `a photo is straightened and has to be measured both ways`() {
        show(); rule.runOnIdle { app.photo("Photo", Sample.flat(), 26.0) }; assertEquals(Page.CORNERS, app.page)
        // Every corner is dragged out to the edge of the sheet.
        for ((n, by) in listOf("Upper left corner" to Offset(-60f, -60f), "Upper right corner" to Offset(60f, -60f), "Lower right corner" to Offset(60f, 60f), "Lower left corner" to Offset(-60f, 60f))) named(n).performTouchInput { down(center); repeat(12) { moveBy(by / 12f) }; repeat(6) { moveBy(by / 6f) }; up() }
        press("Straighten it"); val p = assertNotNull(app.project); assertTrue(p.isPhoto); assertEquals(7, p.openings.size)
        val line = Segment(Point(app.sheet.width * 0.056, 300.0), Point(app.sheet.width * 0.944, 300.0)); rule.runOnIdle { app.use(Tool.MEASURE); app.place(line.a); app.place(line.b); app.measure(11_000.0) }; rule.waitForIdle()
        rule.onNodeWithText("Check", substring = true).performClick(); rule.onNodeWithText("The photo has only been measured one way").assertExists()
    }

    @Test fun `the theme is kept, and every window size shows the plan`() {
        show(); named("Settings").performClick(); press("Dark"); assertEquals(Theme.DARK, App(phone).theme); named("All plans").performClick(); press("Sample")
        rule.runOnIdle { app.selected = app.project!!.openings.first { it.door.kind == Kind.SINGLE }.id }
        for (w in listOf(DpSize(860.dp, 400.dp), DpSize(1180.dp, 800.dp), DpSize(320.dp, 560.dp), DpSize(400.dp, 860.dp))) {
            window = w; rule.waitForIdle(); val o = app.project!!.openings.first { it.id == app.selected }; val b = o.door.box
            if (w.width > 720.dp || w.height < 480.dp) assertEquals(0f, app.view.covered, "nothing lies over the plan when the panel stands beside it")
            for (p in listOf(Point(b.minX, b.minY), Point(b.maxX, b.maxY))) { val at = app.view.toScreen(p); assertTrue(at.x in 0f..app.view.size.width.toFloat() && at.y in 0f..(app.view.size.height - app.view.covered), "the whole door is in sight at $w: $at in ${app.view.size}, ${app.view.covered} covered") }
        }
    }

    @Test fun `a pasted list becomes an order`() {
        show(); phone.clipboard = "D1 3'-6\" x 7'-0\" 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 2.6 x 7 6 nos bathroom"; press("Type or paste a list of sizes"); assertEquals(Page.LIST, app.page); press("Paste"); assertEquals(3, app.list!!.lines.size)
        rule.onNodeWithText("Make the order: 11 doors").assertIsNotEnabled(); named("Left is clockwise").performScrollToIfNeeded().performClick(); press("2'-6\" x 7'-0\""); press("6 doors have no hand. That is settled on site"); assertEquals(emptyList(), app.list!!.open)
        press("Make the order: 11 doors"); val p = assertNotNull(app.project); assertEquals(Page.PLAN, app.page); assertEquals(11, p.order.quantity); assertEquals(3 to 1, p.order.lines.first { it.tag == "D2" }.let { it.clockwise to it.anticlockwise })
        rule.onNodeWithContentDescription("Measure").assertDoesNotExist(); rule.runOnIdle { app.settle("Workshop") { it.copy(rules = it.rules.copy(confirmed = true)) } }; assertTrue(app.project!!.isFinal(Document.ORDER), "${app.project!!.issues.map { it.title }}")
        // One line more: the list is another plan now, and the workshop's word goes along with it.
        press("Change it"); rule.runOnIdle { app.list = DoorList(app.list!!.text + "\nSD1 2400x2400 sliding 1") }; press("Make the order: 12 doors"); assertEquals(12, app.project!!.order.quantity); assertTrue(app.project!!.isFinal(Document.ORDER)); named("All plans").performClick(); assertEquals(1, app.plans.size)
    }

    @Test fun `doors are checked side by side`() {
        show(); press("Sample"); rule.onNodeWithText("Check", substring = true).performClick(); press("Check them side by side"); assertEquals(Page.SIDE, app.page)
        rule.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription("Door 1,", substring = true)); rule.onNode(hasContentDescription("Door 1,", substring = true)).performClick(); var pages = 0
        while (app.page == Page.SIDE && rule.onAllNodes(hasText("right", substring = true) and hasClickAction() or (hasText("See the rest") and hasClickAction())).fetchSemanticsNodes().isNotEmpty() && pages++ < 20) { rule.onAllNodes(hasText("right", substring = true) and hasClickAction() or (hasText("See the rest") and hasClickAction()))[0].performClick(); rule.waitForIdle() }
        rule.onNodeWithText("6 doors checked").assertExists(); press("Look at it"); assertEquals(1, app.selected); assertEquals(listOf(1), app.project!!.openings.filter { it.review != Review.ACCEPTED }.map { it.id }); named("Close").performClick(); named("Undo: Accept 6 doors").performClick(); assertTrue(app.project!!.openings.none { it.review == Review.ACCEPTED })
    }

    @Test fun `what can't be read is explained`() {
        show(); rule.runOnIdle { app.take("Nothing") { null } }; rule.onNodeWithText("That drawing couldn't be opened.", substring = true).assertExists(); press("All right"); assertNull(app.problem)
        rule.runOnIdle { app.take("White") { Grey(900, 900, ByteArray(810_000) { -1 }) } }; rule.onNodeWithText("Lintel found no lines on it.", substring = true).assertExists(); assertEquals(Page.HOME, app.page)
    }
}
