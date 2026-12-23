package lintel.ui

import androidx.compose.runtime.*
import androidx.compose.ui.graphics.ImageBitmap
import lintel.*
import java.io.File
import java.math.BigDecimal
import kotlin.math.*

/** What the screens ask of the phone. They know nothing of Android, so that they can also be drawn and tested on a computer. */
interface Phone {
    /** Where the app keeps its own files. Nothing is kept anywhere else. */
    val files: File
    val hasCamera: Boolean
    /** Lets a person choose a drawing. It comes back through [App.take] or [App.choosePage]. */
    fun choose(from: Source)
    fun share(name: String, type: String, data: ByteArray)
    fun print(name: String, pdf: ByteArray)
    /** The drawing's ink as pictures to draw with: at full size, at half and at a quarter. */
    fun ink(g: Grey): List<ImageBitmap>
    fun load(f: File): Grey?
    fun save(g: Grey, f: File)
    /** Runs long work away from the screen, and [onScreen] brings its result back. */
    fun behind(work: () -> Unit)
    fun onScreen(work: () -> Unit)
    fun feel(t: Touch)
    /** The words on the clipboard, if there are any. */
    fun pasted(): String?
    val sample: Grey?
}

enum class Source { FILES, PHOTOS, CAMERA }
enum class Touch { PICK, DONE, WRONG }
enum class Page { HOME, PAGES, CORNERS, LIST, PLAN, CHECK, SIDE, ORDER, SETTINGS }
enum class Tool { LOOK, MEASURE, ADD }
enum class Theme(val title: String) { SYSTEM("System"), LIGHT("Light"), DARK("Dark") }

/** A plan in the list. */
class Card(val id: String, val name: String, val doors: Int, val toSettle: Int, val picture: ImageBitmap?)

/** A file with several pages, waiting for one to be chosen. */
class Pages(val name: String, val count: Int, val small: (Int) -> Grey?, val large: (Int) -> Grey?)

/** A photo waiting for its corners. [film] is the lens as the camera noted it. */
class Snap(val name: String, val photo: Grey, val film: Double?, val picture: ImageBitmap)

/** Everything the app knows while it runs. The screens show it, and call it when something is pressed. */
@Stable
class App(val phone: Phone) {
    var page by mutableStateOf(Page.HOME)
    var theme by mutableStateOf(Theme.SYSTEM); private set
    var busy by mutableStateOf<String?>(null); private set
    var problem by mutableStateOf<String?>(null)
    var plans by mutableStateOf<List<Card>>(emptyList()); private set
    var pages by mutableStateOf<Pages?>(null); private set
    var snap by mutableStateOf<Snap?>(null); private set
    /** The list that is being gone through, and the name it will have. */
    var list by mutableStateOf<DoorList?>(null)
    var listName by mutableStateOf("")

    // The plan that is open.
    var project by mutableStateOf<Project?>(null); private set
    var undoName by mutableStateOf<String?>(null); private set
    var redoName by mutableStateOf<String?>(null); private set
    var pictures by mutableStateOf<List<ImageBitmap>>(emptyList()); private set
    var sheet by mutableStateOf(Box(0.0, 0.0, 1.0, 1.0)); private set
    var selected by mutableStateOf<Int?>(null)
    /** Where the window stands over the plan. It stays there while another page is looked at. */
    var view by mutableStateOf(View()); private set
    /** It has just been read, and its doors haven't been shown yet. */
    var isNew by mutableStateOf(false)
    var tool by mutableStateOf(Tool.LOOK); private set
    var points by mutableStateOf<List<Point>>(emptyList()); private set
    /** Where the finger is aiming, while it is down. */
    var aim by mutableStateOf<Point?>(null)

    private var id: String? = null
    /** The plan that is open, to find it again if the phone ends the app. */
    val openPlan get() = id
    private var history: History? = null
    private var traced: Traced? = null
    private var near: SpatialIndex? = null
    private val store = Store(File(phone.files, "plans"))
    private val habits = Store(File(phone.files, "habits"))
    /** The workshop's sizes, the supplier and the firm, which every new plan starts with. */
    var habit by mutableStateOf(Project("Habits", "")); private set

    private fun drawing(id: String) = File(phone.files, "plans/$id.png")
    private fun small(id: String) = File(phone.files, "plans/$id.small.png")
    private val themeFile get() = File(phone.files, "theme.txt")

    init {
        theme = runCatching { Theme.valueOf(themeFile.readText().trim()) }.getOrDefault(Theme.SYSTEM)
        runCatching { habits.load("mine") }.getOrNull()?.let { habit = it.first }
        list()
    }

    fun wear(t: Theme) { theme = t; behind { runCatching { themeFile.writeText(t.name) }.onFailure { phone.onScreen { fail("The theme couldn't be saved. The phone may be full.") } } } }

    private fun list() = behind {
        val all = store.ids().mapNotNull { i ->
            val p = runCatching { store.load(i) }.getOrNull()?.first ?: return@mapNotNull null
            Card(i, p.name, p.order.quantity, p.blocking(Document.ORDER).size, runCatching { phone.load(small(i))?.let { phone.ink(it).first() } }.getOrNull())
        }
        phone.onScreen { plans = all }
    }

    // Bringing a drawing in

    fun choosePage(p: Pages) { if (p.count == 1) take(p.name) { p.large(0) } else { pages = p; page = Page.PAGES } }
    fun takePage(n: Int) { val p = pages ?: return; pages = null; take("${p.name}, page ${n + 1}") { p.large(n) } }

    fun photo(name: String, photo: Grey, film: Double?) { snap = Snap(name, photo, film, phone.ink(photo).last()); page = Page.CORNERS }
    /** Corners go round from the upper left, in pixels of the photo with y pointing down. Null leaves the photo as it is. */
    fun straighten(corners: List<Point>?) {
        val s = snap ?: return
        take(s.name, isPhoto = true) { if (corners == null) s.photo else Straighten.sheet(s.photo, corners, film = s.film) }
        snap = null
    }
    /** Goes to the list of the plan that is open, or to an empty one. */
    fun startList() { val p = project; list = DoorList(p?.list ?: ""); listName = p?.name ?: "List, ${java.time.LocalDate.now().let { "${it.dayOfMonth} ${it.month.name.lowercase().replaceFirstChar { c -> c.uppercase() }.take(3)}" }}"; page = Page.LIST }

    /** Draws the list and opens it as a plan. A list that was changed is another plan, and what was set about prices and the client goes along. */
    fun makeList() { val l = list ?: return; if (l.open.isNotEmpty()) return; val old = project; val oldID = id; val name = listName.trim().ifEmpty { "List" }
        work("Drawing the doors") {
            val made = ListPlan(l, name); val g = made.picture; val from = old ?: habit
            val p = made.project.copy(rules = from.rules, supplier = from.supplier, firm = from.firm, gst = from.gst, client = old?.client ?: "", discount = old?.discount ?: BigDecimal.ZERO, gstConfirmed = old?.gstConfirmed ?: false, prices = old?.prices ?: emptyMap())
            val i = System.currentTimeMillis().toString(36); val art = phone.ink(g); phone.save(g, drawing(i)); phone.save(g.scaled(min(1.0, 360.0 / max(g.width, g.height))), small(i)); store.save(i, p)
            if (oldID != null) { store.remove(oldID); drawing(oldID).delete(); small(oldID).delete() };
            { list = null; show(i, p, null, Box(0.0, 0.0, g.width.toDouble(), g.height.toDouble()), art); isNew = true; phone.feel(Touch.DONE) }
        }
    }
    fun takeSample() = take("Sample flat") { phone.sample }

    /** Reads a drawing and opens it as a new plan. */
    fun take(name: String, isPhoto: Boolean = false, get: () -> Grey?) = work("Reading the drawing") {
        val g = get() ?: return@work { fail("That drawing couldn't be opened. Lintel reads PDF, PNG and JPEG files.") }
        val t = Tracer.of(g)?.trace()
        if (t == null || t.lines.size < 8) return@work { fail("Lintel found no lines on it. A sharper picture, taken straight on and in good light, usually works.") }
        val box = Box(0.0, 0.0, g.width.toDouble(), g.height.toDouble()); val k = Project.guess(t)
        val start = Project(name, "$name.png", isPhoto = isPhoto, rules = habit.rules, supplier = habit.supplier, firm = habit.firm, gst = habit.gst)
        val read = if (k == null) start else start.read(t, box, k, ScaleFrom.DOORS)
        val i = System.currentTimeMillis().toString(36); val art = phone.ink(g)
        phone.save(g, drawing(i)); phone.save(g.scaled(min(1.0, 360.0 / max(g.width, g.height))), small(i)); store.save(i, read);
        { show(i, read, t, box, art); isNew = true }
    }

    fun open(i: String) = work("Opening") {
        val (p, wasDamaged) = store.load(i) ?: return@work { fail("That plan isn't here any more.") }
        val g = phone.load(drawing(i)) ?: return@work { fail("The drawing of this plan is missing, so it can't be opened.") }
        val art = phone.ink(g); val box = Box(0.0, 0.0, g.width.toDouble(), g.height.toDouble())
        behind { val t = Tracer.of(g)?.trace(); phone.onScreen { if (id == i && t != null) { traced = t; near = SpatialIndex(t.lines.map(::boxOf)) } } };
        { show(i, p, null, box, art); if (wasDamaged) problem = "The last save of this plan was damaged. This is the one before it." }
    }

    private fun show(i: String, p: Project, t: Traced?, box: Box, art: List<ImageBitmap>) {
        id = i; history = History(p); traced = t; near = t?.let { SpatialIndex(it.lines.map(::boxOf)) }; pictures = art; sheet = box; view = View(); selected = null; isNew = false; use(Tool.LOOK); after(); page = Page.PLAN
    }

    fun close() { project = null; history = null; id = null; traced = null; near = null; pictures = emptyList(); selected = null; pages = null; snap = null; list = null; page = Page.HOME; list() }

    fun remove(i: String) = behind { store.remove(i); drawing(i).delete(); small(i).delete(); list() }

    /** Work away from the screen. Whatever goes wrong there is said, and never ends the app. */
    private fun behind(work: () -> Unit) = phone.behind {
        try { work() } catch (e: Exception) { phone.onScreen { fail("Something went wrong: ${e.message ?: e.javaClass.simpleName}.") } } catch (e: OutOfMemoryError) { phone.onScreen { fail("The phone is short of memory. Close other apps and try again.") } }
    }

    /** Long work. It returns what to do on the screen once it is finished. */
    private fun work(what: String, job: () -> (() -> Unit)) {
        if (busy != null) return
        busy = what
        behind {
            val then = try { job() } catch (e: OutOfMemoryError) { { fail("That drawing is too large for this phone. Save a smaller copy, or a part of it.") } } catch (e: Exception) { { fail(e.message ?: "Something went wrong.") } }
            phone.onScreen { busy = null; then() }
        }
    }

    fun fail(why: String) { problem = why; phone.feel(Touch.WRONG) }

    // Changing the plan. Every change is saved, and every one can be undone.

    fun change(name: String, f: (Project) -> Project) { val h = history ?: return; val was = h.now; h.change(name, f(was)); if (h.now != was) { after(); save() } }
    fun edit(name: String, door: Int, f: (Opening) -> Opening) = change(name) { it.edit(door, f) }
    fun undo() { history?.undo(); after(); save(); phone.feel(Touch.PICK) }
    fun redo() { history?.redo(); after(); save(); phone.feel(Touch.PICK) }

    private fun after() { val h = history ?: return; project = h.now; undoName = h.undoName; redoName = h.redoName; if (h.now.openings.none { it.id == selected }) selected = null }

    private val saving = Any()
    @Volatile private var latest: Pair<String, Project>? = null
    private fun save() {
        latest = (id ?: return) to (project ?: return)
        behind { synchronized(saving) {
            val (i, p) = latest ?: return@synchronized; latest = null
            try { store.save(i, p) } catch (e: Exception) { phone.onScreen { fail("This plan couldn't be saved. The phone may be full.") } }
        } }
    }

    /** The workshop, the supplier and the firm belong to the person, so they are kept for the next plan too. */
    fun settle(name: String, f: (Project) -> Project) {
        habit = f(habit); val h = habit
        behind { runCatching { habits.save("mine", h) }.onFailure { phone.onScreen { fail("Your settings couldn't be saved. The phone may be full.") } } }
        if (project != null) change(name, f)
    }

    // Tools

    fun use(t: Tool) { if (t == Tool.MEASURE && project?.list != null) return; tool = t; points = emptyList(); aim = null; if (t != Tool.LOOK) selected = null }

    /** The end of a line or a place on one, if there is one within [reach], so that a finger can hit a corner exactly. */
    fun snap(p: Point, reach: Double): Point {
        val t = traced ?: return p; val i = near ?: return p; var best = reach; var out: Point? = null
        val close = i.query(p, reach).map { t.lines[it] }
        for (l in close) for (e in listOf(l.a, l.b)) if (e.distance(p) < best) { best = e.distance(p); out = e }
        if (out != null) return out
        best = 0.6 * reach
        for (l in close) if (l.distance(p) < best) { best = l.distance(p); out = l.a + l.direction * (p - l.a).dot(l.direction).coerceIn(0.0, l.length) }
        return out ?: p
    }

    /** A place that was touched while a tool is in use. */
    fun place(p: Point) {
        if (tool == Tool.LOOK || (tool == Tool.MEASURE && points.size == 2)) return
        points = points + p; phone.feel(Touch.PICK)
        if (tool == Tool.ADD && points.size == 3) {
            val (hinge, latch, side) = points
            if (hinge.distance(latch) * (project?.millimetresPerPixel ?: 0.0) < 300) { fail("Those two places are too close together for a door."); points = emptyList(); return }
            change("Add a door") { it.add(hinge, latch, side) }; val new = project?.openings?.lastOrNull()?.id; use(Tool.LOOK); selected = new
        }
    }

    val measured: Segment? get() = if (tool == Tool.MEASURE && points.size == 2) Segment(points[0], points[1]).takeIf { it.length > 8 } else null
    fun again() { points = emptyList() }

    /** Sets the scale from the line that was measured, or confirms it when the two agree. */
    fun measure(millimetres: Double) {
        val line = measured ?: return; val p = project ?: return
        if (p.agrees(line, millimetres)) { change("Check the scale") { it.confirm(line) }; use(Tool.LOOK); phone.feel(Touch.DONE); return }
        val t = traced ?: return fail("Lintel is still reading the lines. Try again in a moment.")
        val box = sheet; val h = history
        work("Reading it again") {
            val new = p.read(t, box, millimetres / line.length, ScaleFrom.PERSON, line);
            { if (history === h) { change("Set the scale") { new }; use(Tool.LOOK); phone.feel(Touch.DONE) } }
        }
    }

    fun acceptDoors(ids: List<Int>) { if (ids.isNotEmpty()) change("Accept ${ids.size} ${if (ids.size == 1) "door" else "doors"}") { p -> p.copy(openings = p.openings.map { if (it.id in ids) it.copy(review = Review.ACCEPTED) else it }) } }
    /** Leaves the side-by-side check, for the plan when something on it has to be looked at. */
    fun finishSide(odd: Set<Int>) { if (odd.isEmpty()) page = Page.CHECK else { page = Page.PLAN; use(Tool.LOOK); selected = odd.min() } }

    // What is left to settle

    /** The next door that somebody should look at, after the one that is chosen. */
    fun next(): Int? {
        val todo = project?.openings?.filter { it.review == Review.PENDING && it.door.kind != Kind.LIFT }?.map { it.id } ?: return null
        val i = todo.indexOfFirst { it == selected }
        return if (todo.isEmpty()) null else if (i >= 0) todo[(i + 1) % todo.size].takeIf { it != selected } else todo.first()
    }

    fun fix(i: Issue) = when (i.fix) {
        Fix.MEASURE -> { page = Page.PLAN; use(Tool.MEASURE) }
        Fix.LOOK, Fix.ACCEPT, Fix.SITE -> { page = Page.PLAN; use(Tool.LOOK); selected = i.doors.firstOrNull() }
        Fix.WORKSHOP -> page = Page.SETTINGS
        Fix.PRICE, Fix.TERMS -> page = Page.ORDER
    }

    fun share(d: Document) { val p = project ?: return; phone.share(Papers.fileName(p, d), if (d == Document.ROWS) "text/csv" else "application/pdf", Papers.make(p, d)) }
    fun print(d: Document) { val p = project ?: return; phone.print(Papers.fileName(p, d), Papers.make(p, d)) }

    /** Goes back one step. False when there is nowhere left to go, and the app should close. */
    fun back(): Boolean {
        when {
            problem != null -> problem = null
            page == Page.SIDE -> page = Page.CHECK
            page == Page.LIST -> { list = null; page = if (project != null) Page.PLAN else Page.HOME }
            page == Page.SETTINGS || page == Page.CHECK || page == Page.ORDER -> page = if (project != null) Page.PLAN else Page.HOME
            page == Page.PLAN && tool != Tool.LOOK -> use(Tool.LOOK)
            page == Page.PLAN && selected != null -> selected = null
            page != Page.HOME -> close()
            else -> return false
        }
        return true
    }

    /** What a screen reader says about a door on the plan. */
    fun say(o: Opening): String {
        val p = project ?: return ""
        val state = when { o.isUnsure -> "might not be a door"; o.review == Review.ACCEPTED -> "accepted"; o.review == Review.REJECTED -> "left out"; else -> "not checked yet" }
        return listOfNotNull(o.tag.ifEmpty { "Door ${o.id}" }, o.door.kind.title.lowercase(), "${o.widthBy(p.rules).roundToInt()} wide", o.hand?.let(p::hand), state).joinToString(", ")
    }

    /** A price for one line, or null to go back to the workshop's rates. */
    fun price(l: Line, m: Money?) = change("Price") { it.copy(prices = if (m == null) it.prices - l.key else it.prices + (l.key to m)) }
    fun percent(s: String): BigDecimal? = s.trim().removeSuffix("%").trim().toBigDecimalOrNull()?.takeIf { it >= BigDecimal.ZERO && it <= BigDecimal(100) && it.scale() <= 2 }
}
