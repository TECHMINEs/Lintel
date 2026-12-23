package lintel.ui

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import lintel.*
import kotlin.math.*

/** Where the window stands over the plan. The plan's own places have y pointing up, and the screen's point down. */
@Stable
class View {
    var zoom by mutableDoubleStateOf(1.0)
    var middle by mutableStateOf(Point(0.0, 0.0))
    var size by mutableStateOf(IntSize.Zero)
    /** How much of the window a panel covers from below. What is looked at is kept clear of it. */
    var covered by mutableFloatStateOf(0f)
    private var whole = 1.0
    /** The whole plan is in sight, as it is when it has just been opened. */
    val isWhole get() = abs(zoom / whole - 1) < 0.01

    fun toScreen(p: Point) = Offset(((p.x - middle.x) * zoom + size.width / 2.0).toFloat(), ((size.height - covered) / 2.0 - (p.y - middle.y) * zoom).toFloat())
    fun toPlan(o: Offset) = Point(middle.x + (o.x - size.width / 2.0) / zoom, middle.y - (o.y - (size.height - covered) / 2.0) / zoom)

    fun fit(b: Box) {
        if (size.width == 0) return
        whole = min(size.width / b.width, (size.height - covered).coerceAtLeast(200f) / b.height) * 0.96
        zoom = whole; middle = Point((b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2)
    }
    fun pan(by: Offset) { middle = Point(middle.x - by.x / zoom, middle.y + by.y / zoom) }
    /** Closer or further, with the place under the fingers staying under them. */
    fun zoom(by: Float, around: Offset) { val p = toPlan(around); zoom = (zoom * by).coerceIn(whole * 0.5, max(whole * 40, 12.0)); val q = toPlan(around); middle = Point(middle.x + p.x - q.x, middle.y + p.y - q.y) }
}

/** The plan, its doors, and whatever tool is in the hand. */
@Composable
fun PlanCanvas(app: App, view: View, modifier: Modifier = Modifier) {
    val project = app.project ?: return
    val look = ink; val words = rememberTextMeasurer(200); val face = LocalFaces.current.figure; val near = with(LocalDensity.current) { 26.dp.toPx() }
    val paper = if (look.isDark) Color.Black else Color.White; val pen = if (look.isDark) Color.White else Color.Black

    // A line crosses the sheet, and each door swings open as it passes.
    val sweep = remember(app.pictures) { Animatable(if (app.isNew) 0f else 2f) }
    LaunchedEffect(app.pictures) { if (app.isNew) { sweep.animateTo(2f, tween(1900, easing = LinearEasing)); app.isNew = false } }

    // A chosen door is brought into sight, and close enough to be judged.
    val chosen = project.openings.firstOrNull { it.id == app.selected }
    LaunchedEffect(app.selected, view.covered, view.size) {
        val o = chosen ?: return@LaunchedEffect; val from = view.middle; val start = view.zoom; val b = o.door.box; val room = min(view.size.width.toFloat(), view.size.height - view.covered)
        if (room <= 0) return@LaunchedEffect
        val to = Point((b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2); val far = view.toScreen(to); val close = room * 0.22 / max(b.width, b.height)
        val end = if (start < close) close else start; val inSight = Rect(room * 0.15f, room * 0.15f, view.size.width - room * 0.15f, view.size.height - view.covered - room * 0.15f).contains(far)
        if (inSight && end == start) return@LaunchedEffect
        animate(0f, 1f, animationSpec = tween(320)) { t, _ -> view.zoom = start * (end / start).pow(t.toDouble()); view.middle = from + (to - from) * t.toDouble() }
    }

    Box(modifier.background(paper).clipToBounds().onSizeChanged { val was = view.size; view.size = it; if (was.width == 0 || (was != it && app.selected == null && view.isWhole)) view.fit(app.sheet) }) {
        Canvas(
            Modifier.fillMaxSize().testTag("plan")
                .pointerInput(app, view) { touches(app, view, near) }
                .pointerInput(view) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(); if (e.type == PointerEventType.Scroll) e.changes.first().let { view.zoom(1.1f.pow(-it.scrollDelta.y), it.position); it.consume() } } } },
        ) {
            sheet(app, view, pen)
            val front = app.sheet.minX + app.sheet.width * min(1f, sweep.value); val seen = project.openings.filter { sweep.value >= 1.9f || it.door.opening.midpoint.x < front }
            fun open(o: Opening): Double = if (sweep.value >= 2f) 1.0 else (((sweep.value * app.sheet.width) - (o.door.opening.midpoint.x - app.sheet.minX)) / (0.35 * app.sheet.width)).coerceIn(0.0, 1.0)
            for (o in seen.sortedBy { it.id == app.selected }) door(o, view, open(o), look, o.id == app.selected)
            names(seen, app, view, words, face, look)
            if (sweep.value < 1f) { val x = view.toScreen(Point(front, 0.0)).x; drawRect(Brush.horizontalGradient(listOf(Color.Transparent, look.red.copy(alpha = 0.3f)), x - 130.dp.toPx(), x), Offset(x - 130.dp.toPx(), 0f), Size(130.dp.toPx(), size.height)); drawLine(look.red, Offset(x, 0f), Offset(x, size.height), 2.dp.toPx()) }
            if (chosen != null) corners(chosen, view, look)
            tool(app, view, look, words, face)
            app.aim?.let { magnify(app, view, it, paper, pen, look) }
        }
        // For screen readers and keyboards, each door is a thing of its own.
        val half = with(LocalDensity.current) { 24.dp.roundToPx() }
        if (app.tool == Tool.LOOK) for (o in project.openings) key(o.id) {
            Box(Modifier.offset { val at = view.toScreen(o.door.box.let { b -> Point((b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2) }); IntOffset(at.x.roundToInt() - half, at.y.roundToInt() - half) }.size(48.dp)
                .semantics { contentDescription = app.say(o); role = Role.Button; selected = o.id == app.selected; onClick("Look at this door") { app.selected = o.id; true } })
        }
    }
}

/** One finger moves the plan or aims a tool, two move and zoom, and a tap picks a door. */
private suspend fun PointerInputScope.touches(app: App, view: View, near: Float) {
    var lastTap = 0L; var lastAt = Offset.Zero
    awaitEachGesture {
        val first = awaitFirstDown(requireUnconsumed = false); val start = first.position; var moved = false; var many = false
        val aiming = app.tool != Tool.LOOK
        fun aim(at: Offset) { app.aim = app.snap(view.toPlan(at), near / view.zoom) }
        if (aiming) aim(start)
        while (true) {
            val e = awaitPointerEvent(); val down = e.changes.filter { it.pressed }
            if (down.size >= 2) {
                // A second finger means that the plan is to be moved, not measured.
                many = true; app.aim = null
                val by = e.calculateZoom(); val at = e.calculateCentroid(useCurrent = false)
                if (at != Offset.Unspecified) { view.zoom(by, at); view.pan(e.calculatePan()) }
                e.changes.forEach { it.consume() }
            } else if (down.size == 1) {
                val c = down[0]
                if (!moved && (c.position - start).getDistance() > viewConfiguration.touchSlop) moved = true
                if (moved) { if (aiming && !many) aim(c.position) else view.pan(c.positionChange()); c.consume() }
            } else {
                val at = app.aim; app.aim = null
                if (!many && aiming) at?.let(app::place)
                else if (!many && !moved) {
                    val now = first.uptimeMillis
                    if (now - lastTap < viewConfiguration.doubleTapTimeoutMillis && (start - lastAt).getDistance() < near) { view.zoom(2f, start); lastTap = 0 }
                    else { pick(app, view.toPlan(start), near / view.zoom); lastTap = now; lastAt = start }
                }
                break
            }
        }
    }
}

private fun pick(app: App, p: Point, reach: Double) {
    val all = app.project?.openings ?: return
    val hit = all.filter { it.door.box.inset(-reach * 0.6).contains(p) }.minByOrNull { val b = it.door.box; Point((b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2).distance(p) }
    if (hit != null) app.phone.feel(Touch.PICK)
    app.selected = hit?.id
}

/** The drawing itself, from the picture that is nearest in size to what is shown, so that thin lines don't vanish. */
private fun DrawScope.sheet(app: App, view: View, pen: Color) {
    if (app.pictures.isEmpty()) return
    val n = if (view.zoom >= 0.75) 0 else if (view.zoom >= 0.375) 1 else 2; val image = app.pictures[min(n, app.pictures.size - 1)]
    val a = view.toScreen(Point(app.sheet.minX, app.sheet.maxY)); val b = view.toScreen(Point(app.sheet.maxX, app.sheet.minY))
    drawImage(image, dstOffset = IntOffset(a.x.roundToInt(), a.y.roundToInt()), dstSize = IntSize((b.x - a.x).roundToInt().coerceAtLeast(1), (b.y - a.y).roundToInt().coerceAtLeast(1)), colorFilter = ColorFilter.tint(pen), filterQuality = FilterQuality.Medium)
    drawRect(pen.copy(alpha = 0.25f), a, Size(b.x - a.x, b.y - a.y), style = Stroke(1.dp.toPx()))
}

private fun shade(o: Opening, look: Ink) = if (o.review == Review.REJECTED || o.door.kind == Kind.LIFT) Color(if (look.isDark) 0xFF999999 else 0xFF737373) else look.red

private fun DrawScope.door(o: Opening, view: View, open: Double, look: Ink, chosen: Boolean) {
    val c = shade(o, look); val muted = o.review == Review.REJECTED; val line = 1.dp.toPx(); val dash = if (o.isUnsure || muted) PathEffect.dashPathEffect(floatArrayOf(5 * line, 4 * line)) else null
    val fill = if (muted) 0f else if (chosen) 0.38f else if (o.review == Review.ACCEPTED) 0.26f else 0.13f
    for (l in o.door.leaves) if (o.door.kind.swings) {
        val h = view.toScreen(l.hinge); val r = (l.width * view.zoom).toFloat(); val shut = (l.latch - l.hinge).angle; val turn = Angle.wrap((l.tip - l.hinge).angle - shut) * open
        // The screen's y points down, so angles run the other way round.
        val from = -Angle.degrees(shut).toFloat(); val by = -Angle.degrees(turn).toFloat(); val corner = Offset(h.x - r, h.y - r); val box = Size(2 * r, 2 * r)
        drawArc(c.copy(alpha = fill), from, by, true, corner, box); drawArc(c.copy(alpha = 0.85f), from, by, false, corner, box, style = Stroke(1.5f * line, pathEffect = dash))
        drawLine(c, h, h + Offset((r * cos(shut + turn)).toFloat(), -(r * sin(shut + turn)).toFloat()), (if (chosen) 3.5f else 2.5f) * line, pathEffect = dash)
        drawCircle(c, 2.5f * line, h)
    } else drawLine(c, view.toScreen(l.hinge), view.toScreen(l.latch), 4 * line, pathEffect = dash)
    drawLine(c.copy(alpha = 0.9f), view.toScreen(o.door.opening.a), view.toScreen(o.door.opening.b), line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(3 * line, 3 * line)))
}

/** Marks beside the doors. One that would cover another waits until there is room. */
private fun DrawScope.names(all: List<Opening>, app: App, view: View, words: TextMeasurer, face: androidx.compose.ui.text.font.FontFamily, look: Ink) {
    val taken = ArrayList<Rect>(); val pad = 5.dp.toPx()
    fun weight(o: Opening) = if (o.id == app.selected) 0 else if (o.isUnsure) 1 else if (o.review == Review.REJECTED) 3 else 2
    for (o in all.sortedBy(::weight)) {
        val text = words.measure(AnnotatedString(o.tag.ifEmpty { if (o.isUnsure) "?" else "${o.id}" }), TextStyle(if (weight(o) == 0) Color.Black else look.strong, 12.sp, FontWeight.Bold, fontFamily = face), maxLines = 1)
        val mid = view.toScreen(o.door.opening.midpoint); val away = o.door.leaves.firstOrNull()?.let { val t = view.toScreen(it.tip) - view.toScreen(it.hinge); val n = t.getDistance(); if (o.door.kind.swings && n > 0) t / -n else Offset(0f, 1f) } ?: Offset(0f, 1f)
        val w = text.size.width + 2 * pad; val h = text.size.height + pad; val c = mid + Offset(away.x * (w / 2 + 2 * pad), away.y * (h / 2 + 2 * pad)); val r = Rect(c.x - w / 2, c.y - h / 2, c.x + w / 2, c.y + h / 2)
        if (r.right < 0 || r.left > size.width || r.bottom < 0 || r.top > size.height || (o.id != app.selected && taken.any { it.overlaps(r) })) continue
        taken.add(r); val back = if (o.id == app.selected) look.red else look.raised
        drawRect(back, r.topLeft, r.size); drawRect(shade(o, look), r.topLeft, r.size, style = Stroke(1.dp.toPx(), pathEffect = if (o.isUnsure) PathEffect.dashPathEffect(floatArrayOf(6f, 5f)) else null))
        if (o.review == Review.ACCEPTED) drawRect(look.red, r.topLeft, Size(3.dp.toPx(), r.height))
        drawText(text, topLeft = Offset(r.left + pad, r.top + pad / 2))
    }
}

private fun DrawScope.corners(o: Opening, view: View, look: Ink) {
    val b = o.door.box; val a = view.toScreen(Point(b.minX, b.maxY)) - Offset(10.dp.toPx(), 10.dp.toPx()); val c = view.toScreen(Point(b.maxX, b.minY)) + Offset(10.dp.toPx(), 10.dp.toPx()); val n = 14.dp.toPx(); val w = 2.dp.toPx()
    for ((x, dx) in listOf(a.x to n, c.x to -n)) for ((y, dy) in listOf(a.y to n, c.y to -n)) { drawLine(look.strong, Offset(x, y), Offset(x + dx, y), w); drawLine(look.strong, Offset(x, y), Offset(x, y + dy), w) }
}

private fun DrawScope.tool(app: App, view: View, look: Ink, words: TextMeasurer, face: androidx.compose.ui.text.font.FontFamily) {
    if (app.tool == Tool.LOOK) return
    val all = app.points + listOfNotNull(app.aim.takeIf { app.points.size < (if (app.tool == Tool.MEASURE) 2 else 3) }); val at = all.map(view::toScreen); val w = 2.dp.toPx()
    if (at.size >= 2) {
        drawLine(look.red, at[0], at[1], w)
        if (app.tool == Tool.MEASURE) {
            val n = (at[1] - at[0]).let { val d = max(1f, it.getDistance()); Offset(-it.y / d, it.x / d) } * 9.dp.toPx(); for (p in at) drawLine(look.red, p - n, p + n, w)
            val mm = all[0].distance(all[1]) * (app.project?.millimetresPerPixel ?: 0.0)
            if (mm > 0) { val t = words.measure(AnnotatedString("${mm.roundToInt()}"), TextStyle(Color.Black, 13.sp, FontWeight.Bold, fontFamily = face)); val m = (at[0] + at[1]) / 2f; drawRect(look.red, Offset(m.x - t.size.width / 2 - 8, m.y - t.size.height / 2 - 4), Size(t.size.width + 16f, t.size.height + 8f)); drawText(t, topLeft = Offset(m.x - t.size.width / 2, m.y - t.size.height / 2)) }
        }
    }
    if (at.size == 3) { val o = at[1] - at[0]; val r = o.getDistance(); val up = (o.x * (at[2].y - at[0].y) - o.y * (at[2].x - at[0].x)) > 0; drawArc(look.red.copy(alpha = 0.25f), Angle.degrees(atan2(o.y, o.x).toDouble()).toFloat(), if (up) 90f else -90f, true, at[0] - Offset(r, r), Size(2 * r, 2 * r)) }
    for (p in at) { drawCircle(look.red, 4.dp.toPx(), p); drawCircle(look.strong, 7.dp.toPx(), p, style = Stroke(1.dp.toPx())) }
}

/** What lies under the finger, larger and in the corner where the hand doesn't cover it. */
private fun DrawScope.magnify(app: App, view: View, p: Point, paper: Color, pen: Color, look: Ink) {
    val s = 132.dp.toPx(); val gap = 14.dp.toPx(); val at = view.toScreen(p); val left = if (at.x < s * 1.6f && at.y < s * 1.8f) size.width - s - gap else gap; val k = 3f; val image = app.pictures.firstOrNull() ?: return
    val frame = Rect(left, gap, left + s, gap + s)
    clipRect(frame.left, frame.top, frame.right, frame.bottom) {
        drawRect(paper, frame.topLeft, frame.size); val z = view.zoom * k; val x = frame.center.x - (p.x - app.sheet.minX) * z; val y = frame.center.y - (app.sheet.maxY - p.y) * z
        drawImage(image, dstOffset = IntOffset(x.roundToInt(), y.roundToInt()), dstSize = IntSize((app.sheet.width * z).roundToInt(), (app.sheet.height * z).roundToInt()), colorFilter = ColorFilter.tint(pen), filterQuality = FilterQuality.Medium)
        drawLine(look.red, frame.centerLeft, frame.centerRight, 1.dp.toPx()); drawLine(look.red, frame.topCenter, frame.bottomCenter, 1.dp.toPx())
    }
    drawRect(look.strong, frame.topLeft, frame.size, style = Stroke(2.dp.toPx()))
}
