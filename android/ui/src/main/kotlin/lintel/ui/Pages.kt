package lintel.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.*
import lintel.*
import java.math.BigDecimal
import kotlin.math.*

@Composable
private fun Scrolled(content: @Composable ColumnScope.() -> Unit) = Box(Modifier.fillMaxSize().background(ink.floor), Alignment.TopCenter) {
    Column(Modifier.widthIn(max = 760.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 20.dp), Arrangement.spacedBy(16.dp), content = content)
}

/** Where a drawing is brought in, and where the plans already here are found again. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun HomePage(app: App) = Scrolled {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Mark(Modifier.size(44.dp)); Title("Lintel", Modifier.weight(1f), 30); SignButton(Sign.SETTINGS, "Settings", { app.page = Page.SETTINGS })
    }
    Card {
        Title("From a plan or a list to a door order"); Words("Lintel finds the doors on a drawing, or reads a list of sizes, and you check them before anything is ordered.")
        Solid("Choose a file", { app.phone.choose(Source.FILES) }, sign = Sign.FILE)
        FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Arrangement.spacedBy(8.dp)) {
            if (app.phone.hasCamera) Plain("Camera", { app.phone.choose(Source.CAMERA) }, sign = Sign.CAMERA)
            Plain("Photos", { app.phone.choose(Source.PHOTOS) }, sign = Sign.PHOTO); Plain("Sample", app::takeSample, sign = Sign.SAMPLE)
        }
        Plain("Type or paste a list of sizes", app::startList, Modifier.fillMaxWidth(), sign = Sign.LIST)
        Words("PDF, PNG or JPEG. Everything stays on this phone.", color = ink.dim, size = 14)
    }
    if (app.plans.isNotEmpty()) Title("Your plans", size = 20)
    for (c in app.plans) key(c.id) {
        var asking by remember { mutableStateOf(false) }
        Card {
            Row(Modifier.fillMaxWidth().clickable(remember { MutableInteractionSource() }, null, role = Role.Button) { app.open(c.id) }.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Box(Modifier.size(84.dp, 64.dp).background(Color.White).border(1.dp, ink.line)) { c.picture?.let { Image(it, null, Modifier.fillMaxSize().padding(3.dp), contentScale = ContentScale.Fit, colorFilter = ColorFilter.tint(Color.Black)) } }
                Column(Modifier.weight(1f)) {
                    Words(c.name, color = ink.strong, size = 17, weight = FontWeight.SemiBold, lines = 2)
                    Words("${c.doors} ${if (c.doors == 1) "door" else "doors"}, ${if (c.toSettle == 0) "ready to order" else "${c.toSettle} to settle"}", color = ink.dim, size = 14)
                }
                SignButton(Sign.BIN, "Remove ${c.name}", { asking = true })
            }
            if (asking) { Words("Remove this plan and everything decided about it? It can't be brought back.", color = ink.strong); Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Plain("Remove", { app.remove(c.id) }, active = true); Plain("Keep it", { asking = false }) } }
        }
    }
}

/** A PDF with several pages. */
@Composable
fun PagesPage(app: App) {
    val p = app.pages ?: return; val small = remember(p) { mutableStateMapOf<Int, ImageBitmap>() }
    LazyVerticalGrid(GridCells.Adaptive(150.dp), Modifier.fillMaxSize().background(ink.floor), contentPadding = PaddingValues(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item(span = { GridItemSpan(maxLineSpan) }) { Title("Which page is the floor plan?") }
        items(p.count) { n ->
            LaunchedEffect(n) { if (n !in small) app.phone.behind { p.small(n)?.let { g -> val i = app.phone.ink(g).first(); app.phone.onScreen { small[n] = i } } } }
            Column(Modifier.background(ink.panel, Chamfer()).border(1.dp, ink.line, Chamfer()).clickable(remember { MutableInteractionSource() }, null, role = Role.Button) { app.takePage(n) }.padding(10.dp), Arrangement.spacedBy(8.dp)) {
                Box(Modifier.fillMaxWidth().height(130.dp).background(Color.White)) { small[n]?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit, colorFilter = ColorFilter.tint(Color.Black)) } }
                Words("Page ${n + 1}", color = ink.strong, weight = FontWeight.Medium)
            }
        }
    }
}

/** Four corners to drag onto the corners of a photographed sheet. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CornersPage(app: App) {
    val s = app.snap ?: return; val w = s.photo.width.toDouble(); val h = s.photo.height.toDouble()
    var corners by remember(s) { mutableStateOf(listOf(Point(w * 0.06, h * 0.06), Point(w * 0.94, h * 0.06), Point(w * 0.94, h * 0.94), Point(w * 0.06, h * 0.94))) }
    var held by remember { mutableStateOf<Int?>(null) }
    val names = listOf("Upper left corner", "Upper right corner", "Lower right corner", "Lower left corner"); val look = ink; val density = LocalDensity.current; val edge = with(density) { 24.dp.toPx() }
    val sound = Straighten.isUsable(corners)
    Column(Modifier.fillMaxSize().background(ink.floor)) {
        // The photo fills what room there is, and that is known before anything is drawn.
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().clipToBounds()) {
            val k = max(0.01, min((constraints.maxWidth - 2 * edge) / w, (constraints.maxHeight - 2 * edge) / h)); val left = (constraints.maxWidth - w * k) / 2; val top = (constraints.maxHeight - h * k) / 2
            fun at(p: Point) = Offset((left + p.x * k).toFloat(), (top + p.y * k).toFloat())
            Canvas(Modifier.fillMaxSize()) {
                val from = at(Point(0.0, 0.0)); drawRect(Color.White, from, Size((w * k).toFloat(), (h * k).toFloat()))
                drawImage(s.picture, dstOffset = IntOffset(from.x.roundToInt(), from.y.roundToInt()), dstSize = IntSize((w * k).roundToInt().coerceAtLeast(1), (h * k).roundToInt().coerceAtLeast(1)), colorFilter = ColorFilter.tint(Color.Black))
                val path = Path().apply { corners.map(::at).forEachIndexed { i, p -> if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) }; close() }
                drawPath(path, look.red.copy(alpha = 0.12f)); drawPath(path, if (sound) look.red else Color.Gray, style = Stroke(2.dp.toPx()))
                held?.let { n ->
                    val size = 130.dp.toPx(); val z = k * 4; val c = corners[n]; val x = if (at(c).x > this.size.width / 2) 12.dp.toPx() else this.size.width - size - 12.dp.toPx(); val y = 12.dp.toPx()
                    clipRect(x, y, x + size, y + size) {
                        drawRect(Color.White, Offset(x, y), Size(size, size)); drawImage(s.picture, dstOffset = IntOffset((x + size / 2 - c.x * z).roundToInt(), (y + size / 2 - c.y * z).roundToInt()), dstSize = IntSize((w * z).roundToInt(), (h * z).roundToInt()), colorFilter = ColorFilter.tint(Color.Black))
                        drawLine(look.red, Offset(x, y + size / 2), Offset(x + size, y + size / 2), 1.dp.toPx()); drawLine(look.red, Offset(x + size / 2, y), Offset(x + size / 2, y + size), 1.dp.toPx())
                    }
                    drawRect(look.strong, Offset(x, y), Size(size, size), style = Stroke(2.dp.toPx()))
                }
            }
            for (n in 0..3) Box(
                Modifier.offset { val p = at(corners[n]); IntOffset((p.x - edge).roundToInt(), (p.y - edge).roundToInt()) }.size(48.dp)
                    .pointerInput(s, k) { detectDragGestures({ held = n }, { held = null }, { held = null }) { c, by -> c.consume(); corners = corners.toMutableList().also { val p = it[n]; it[n] = Point((p.x + by.x / k).coerceIn(0.0, w), (p.y + by.y / k).coerceIn(0.0, h)) } } }
                    .semantics { contentDescription = names[n] },
                Alignment.Center,
            ) { Box(Modifier.size(22.dp).background(look.red, Chamfer(5.dp)).border(2.dp, Color.White, Chamfer(5.dp))) }
        }
        Column(Modifier.background(ink.panel).padding(16.dp), Arrangement.spacedBy(10.dp)) {
            Words(if (sound) "Drag the corners onto the corners of the sheet." else "The corners cross over. Put them round the sheet in order.", color = if (sound) ink.strong else ink.redText, weight = FontWeight.Medium)
            Solid("Straighten it", { app.straighten(corners) }, enabled = sound); Plain("Use it as it is", { app.straighten(null) })
        }
    }
}

/** What still has to be settled, and which papers it holds up. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CheckPage(app: App) {
    val p = app.project ?: return; val issues = p.issues
    Scrolled {
        Title(if (issues.none { it.holdsUp.isNotEmpty() }) "Everything is settled" else "What is left to settle", size = 24)
        val sure = p.openings.count { it.isOrdered && it.review != Review.ACCEPTED }
        if (sure > 1) Card { Words("$sure doors look right to Lintel and nobody has checked them. Look over the plan first. The doubtful ones are never swept along."); FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { Plain("Check them side by side", { app.page = Page.SIDE }, active = true); Plain("Accept all $sure", { app.change("Accept all") { it.acceptAll() }; app.phone.feel(Touch.DONE) }, sign = Sign.TICK) } }
        for (i in issues) Card {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Icon(Sign.WARN, if (i.holdsUp.isEmpty()) ink.dim else ink.redText, Modifier.padding(top = 2.dp)); Words(i.title, color = ink.strong, size = 17, weight = FontWeight.SemiBold) }
            Words(i.detail)
            Words(if (i.holdsUp.isEmpty()) "Worth doing, but it holds nothing up." else if (i.holdsUp.size == Document.entries.size) "Holds up every paper." else "Holds up: ${i.holdsUp.joinToString(", ") { it.title.lowercase() }}.", color = ink.dim, size = 14)
            Plain(when (i.fix) { Fix.MEASURE -> "Measure"; Fix.LOOK, Fix.ACCEPT -> if (i.doors.size == 1) "Look at it" else "Look at them"; Fix.SITE -> "Decide"; Fix.WORKSHOP -> "Open the workshop"; Fix.PRICE -> "Give a price"; Fix.TERMS -> "Fill it in" }, { app.fix(i) }, active = i == issues.first() && sure < 2)
        }
    }
}

/** The order, its money and its papers. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun OrderPage(app: App) {
    val p = app.project ?: return; val o = p.order; val price = { s: String -> if (s.isEmpty() || Money.parse(s) != null) null else "Type rupees, such as 9500 or 9500.50." }
    Scrolled {
        Title(if (o.quantity == 1) "1 door" else "${o.quantity} doors", size = 24)
        for (l in o.lines) key(l.key) { Card {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                DoorPicture(l.kind, if (l.clockwise >= l.anticlockwise) Closing.CLOCKWISE else Closing.ANTICLOCKWISE, Modifier.size(44.dp)); TagChip(l.name)
                Column(Modifier.weight(1f)) { Words("${l.quantity} x ${l.kind.title.lowercase()}", color = ink.strong, weight = FontWeight.SemiBold); Figure(l.size, size = 15) }
            }
            if (!l.boughtIn) Fact("Leaf", Papers.leaf(l, p.rules))
            if (l.kind == Kind.SINGLE || l.kind == Kind.UNEQUAL) { if (l.clockwise > 0) Fact(p.hand(Closing.CLOCKWISE).capital(), "${l.clockwise}"); if (l.anticlockwise > 0) Fact(p.hand(Closing.ANTICLOCKWISE).capital(), "${l.anticlockwise}") }
            Field("Price of one, in rupees", p.prices[l.key]?.text(true)?.removePrefix("₹") ?: "", l.atRates(p.rules)?.let { "${it.text(true)} at your rates" } ?: if (l.boughtIn) "its supplier's price" else "no rates set", KeyboardType.Decimal, fault = price) { s -> app.price(l, Money.parse(s)) }
            o.amount(l)?.let { Fact("Amount", it.text()) }
        } }
        Card {
            Title("Quotation", size = 20)
            Field("From, your firm", p.firm, "its name as on your letterhead") { s -> app.settle("Firm") { it.copy(firm = s) } }
            Field("For, your client", p.client, "who the quotation is for") { s -> app.change("Client") { it.copy(client = s) } }
            val percent = { s: String -> if (app.percent(s) != null) null else "Type a percentage from 0 to 100." }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Field("Discount %", p.discount.toPlainString(), "0", KeyboardType.Decimal, Modifier.weight(1f), percent) { s -> app.change("Discount") { it.copy(discount = app.percent(s) ?: BigDecimal.ZERO) } }
                Field("GST %", p.gst.toPlainString(), "18", KeyboardType.Decimal, Modifier.weight(1f), percent) { s -> app.settle("GST") { it.copy(gst = app.percent(s) ?: it.gst, gstConfirmed = false) } }
            }
            Tick("This is the GST rate for these goods", p.gstConfirmed) { on -> app.change("GST rate") { it.copy(gstConfirmed = on) } }
            o.sum(p.discount, p.gst)?.let { s ->
                if (s.discount > Money.ZERO) Fact("Discount", s.discount.text()); Fact("Before tax", s.net.text()); Fact("GST", s.tax.text())
                Fact(if (s.missing == 0) "Total" else "So far", s.payable.text(), strong = true); if (s.missing > 0) Words("${s.missing} ${if (s.missing == 1) "line has" else "lines have"} no price yet.", color = ink.redText, size = 15)
            }
        }
        if (o.cutting.bars.isNotEmpty()) Card { Title("Timber for the frames", size = 20); for ((stock, n) in o.cutting.bars.groupingBy { it.stock }.eachCount().toSortedMap()) Fact("${stock.whole()} mm lengths", "$n"); Fact("Left over", "%.1f%%".format(o.cutting.waste * 100)) }
        Title("Papers", size = 20)
        val lost = Papers.lost(p); if (lost.isNotEmpty()) Words("The PDFs can't show these letters, and print ? for each: $lost. The plain rows keep them.", color = ink.redText, size = 15)
        for (d in Document.entries) Card {
            val left = p.blocking(d).size
            Words(d.title, color = ink.strong, size = 17, weight = FontWeight.SemiBold); Status(left == 0, if (left == 0) "Ready" else "Draft, $left to settle")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { Plain(if (left == 0) "Share" else "Share the draft", { app.share(d) }, sign = Sign.SHARE); if (d != Document.ROWS) Plain("Print", { app.print(d) }, sign = Sign.PRINT) }
        }
    }
}

/** The theme, the workshop and the supplier. */
@Composable
fun SettingsPage(app: App) {
    val p = app.project ?: app.habit; val r = p.rules
    fun rules(name: String, f: (Rules) -> Rules) = app.settle(name) { it.copy(rules = f(it.rules)) }
    @Composable fun number(name: String, now: Double, range: ClosedRange<Double>, modifier: Modifier, set: (Rules, Double) -> Rules) = Field(name, now.whole(), "", KeyboardType.Number, modifier, { s -> if (s.isEmpty()) "Type a number." else size(range)(s) }) { s -> Typed.length(s, range)?.let { v -> rules(name) { set(it, v).copy(confirmed = false) } } }
    @Composable fun rate(name: String, now: Money?, modifier: Modifier, set: (Rules, Money?) -> Rules) = Field(name, now?.text(true)?.removePrefix("₹") ?: "", "not set", KeyboardType.Decimal, modifier, { s -> if (s.isEmpty() || Money.parse(s) != null) null else "Type rupees." }) { s -> rules(name) { set(it, Money.parse(s)) } }
    @Composable fun pair(a: @Composable (Modifier) -> Unit, b: @Composable (Modifier) -> Unit) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { a(Modifier.weight(1f)); b(Modifier.weight(1f)) }
    Scrolled {
        Card { Title("Light or dark", size = 20); Choice(Theme.entries, app.theme, { it.title }, app::wear) }
        Card {
            Title("Your workshop", size = 20); Words("Leaves and frames are worked out from these. They are common sizes until you say that they are yours. In millimetres.")
            pair({ number("Frame face", r.frameFace, 20.0..200.0, it) { q, v -> q.copy(frameFace = v) } }, { number("Rebate", r.rebate, 0.0..40.0, it) { q, v -> q.copy(rebate = v) } })
            pair({ number("Gap round the leaf", r.gap, 0.0..12.0, it) { q, v -> q.copy(gap = v) } }, { number("Gap at the floor", r.floorGap, 0.0..40.0, it) { q, v -> q.copy(floorGap = v) } })
            pair({ number("Usual opening height", r.usualHeight, 1500.0..4000.0, it) { q, v -> q.copy(usualHeight = v) } }, { number("Round widths to", r.widthStep, 0.0..100.0, it) { q, v -> q.copy(widthStep = v) } })
            pair({ number("Post into the floor", r.postExtra, 0.0..300.0, it) { q, v -> q.copy(postExtra = v) } }, { number("Saw cut", r.kerf, 0.0..10.0, it) { q, v -> q.copy(kerf = v) } })
            Tick("These are my workshop's sizes", r.confirmed) { on -> rules("Workshop") { it.copy(confirmed = on) } }
        }
        Card {
            Title("Your rates", size = 20); Words("In rupees. A door is priced from its leaf, its frame and its hinges.")
            rate("Leaf, a square foot", r.leafRate, Modifier) { q, m -> q.copy(leafRate = m) }
            pair({ rate("Frame, a foot", r.frameRate, it) { q, m -> q.copy(frameRate = m) } }, { rate("Hinge, each", r.hingeRate, it) { q, m -> q.copy(hingeRate = m) } })
        }
        Card {
            val s = p.supplier; val any = s != Supplier()
            Title("Your supplier's words", size = 20); Words("Suppliers call the two hands by different names, and the same word can mean either door. Ask yours what they call these two, and type it. Their words then stand on every paper.")
            Field("Supplier", s.name, "their name") { t -> app.settle("Supplier") { it.copy(supplier = it.supplier.copy(name = t)) } }
            for ((c, word) in listOf(Closing.CLOCKWISE to s.clockwise, Closing.ANTICLOCKWISE to s.anticlockwise)) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                DoorPicture(Kind.SINGLE, c, Modifier.size(64.dp)); Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Words(c.plain, size = 15); Field(if (c == Closing.CLOCKWISE) "They call the first one" else "They call the second one", word, "") { t -> app.settle("Supplier's word") { it.copy(supplier = if (c == Closing.CLOCKWISE) it.supplier.copy(clockwise = t) else it.supplier.copy(anticlockwise = t)) } } }
            }
            if (any) Status(s.fault == null, s.fault ?: "Their words are used on every paper")
        }
        Card { Title("What Lintel can't do", size = 20); Words("It reads drawings as pictures and can miss a door or take something else for one. It doesn't read door marks or written sizes on Android yet. Measure on site before anything is cut.") }
        Card { Title("Parts by others", size = 20); Words("Jetpack Compose, AndroidX and Kotlin, under the Apache License 2.0. Chakra Petch, IBM Plex Sans and JetBrains Mono, under the SIL Open Font License 1.1.") }
    }
}
