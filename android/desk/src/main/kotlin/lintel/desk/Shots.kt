package lintel.desk

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import lintel.*
import lintel.ui.*
import org.jetbrains.skia.EncodedImageFormat
import java.io.File
import java.nio.file.Files

/** Draws every screen into a folder, in both themes and at the sizes of a phone, a phone on its side and a tablet. */
fun main(args: Array<String>) {
    val out = File(args.firstOrNull() ?: "build/shots").also { it.mkdirs() }; val home = Files.createTempDirectory("lintel").toFile()
    fun draw(name: String, w: Int, h: Int, density: Float = 2f, letters: Float = 1f, content: @Composable () -> Unit) {
        val scene = ImageComposeScene((w * density).toInt(), (h * density).toInt(), Density(density, letters)) { content() }
        // Long enough for every movement to have ended.
        for (t in 0..40) scene.render(t * 100_000_000L)
        File(out, "$name.png").writeBytes(scene.render(5_000_000_000L).encodeToData(EncodedImageFormat.PNG)!!.bytes); scene.close()
    }
    fun app(theme: Theme) = App(Computer(File(home, theme.name))).also { it.wear(theme) }
    try {
        for (theme in listOf(Theme.LIGHT, Theme.DARK)) {
            val t = theme.name.lowercase(); val a = app(theme); fun shot(name: String, w: Int = 400, h: Int = 860, letters: Float = 1f) = draw("$t-$name", w, h, letters = letters) { LintelScreen(a, computerFaces) }
            shot("1-home-empty"); a.takeSample(); a.isNew = false; shot("2-plan"); a.selected = a.project!!.openings.first { it.door.kind == Kind.SINGLE }.id; shot("3-door"); shot("3-door-side", 860, 400); shot("3-door-tablet", 1180, 800)
            a.selected = null; a.use(Tool.MEASURE); val top = Point((0.7) * 160, 8.7 * 160); a.place(top); a.aim = Point(11.7 * 160, 8.7 * 160); shot("4-aim"); a.aim = null; a.place(Point(11.7 * 160, 8.7 * 160)); shot("4-measure"); a.measure(11_000.0)
            shot("5-measured"); a.page = Page.CHECK; shot("6-check"); shot("6-check-large", letters = 2f); a.change("Accept all") { it.acceptAll() }; a.settle("Rates") { it.copy(rules = it.rules.copy(leafRate = Money.parse("420"), frameRate = Money.parse("160"), hingeRate = Money.parse("85"), confirmed = true), firm = "Example Doors") }
            a.page = Page.ORDER; shot("7-order", h = 2600); shot("7-order-tablet", 1180, 800); shot("7-order-large", letters = 2f); a.page = Page.SETTINGS; shot("8-settings", h = 2500); a.page = Page.PLAN; shot("9-accepted"); shot("9-accepted-tablet", 800, 1180)
            a.change("Take back") { p -> p.copy(openings = p.openings.map { it.copy(review = Review.PENDING) }) }; a.page = Page.SIDE; shot("12-side"); shot("12-side-tablet", 1180, 800)
            a.close(); a.startList(); shot("13-list-empty"); a.list = DoorList("D1 3'-6\" x 7'-0\" 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 2.6 x 7 6 nos bathroom"); shot("13-list", h = 1500)
            a.list = a.list!!.calling(Closing.CLOCKWISE).leavingHands(true).let { l -> l.replacing(l.lines[2].id, l.lines[2].question!!.answers[0].line) }; a.makeList(); a.isNew = false; shot("14-from-list"); a.close(); shot("1-home"); a.photo("Photo", Sample.flat(), null); shot("10-corners"); a.close(); a.fail("That drawing couldn't be opened. Lintel reads PDF, PNG and JPEG files."); shot("11-problem")
        }
        println("${out.list()!!.count { it.endsWith(".png") }} pictures in $out")
    } finally { home.deleteRecursively() }
}
