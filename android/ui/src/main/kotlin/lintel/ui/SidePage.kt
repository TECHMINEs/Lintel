package lintel.ui

import androidx.compose.foundation.*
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
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import kotlinx.coroutines.launch
import lintel.*
import kotlin.math.*

/** Doors that should look alike, side by side. Whatever doesn't belong is marked, and the rest are accepted together. */
@Composable
fun SidePage(app: App) = BoxWithConstraints(Modifier.fillMaxSize().background(ink.floor)) {
    val most = if (maxWidth >= 720.dp) 20 else 12; val pages = remember { app.project?.pages(most).orEmpty() }; var at by remember { mutableIntStateOf(0) }; var odd by remember { mutableStateOf(setOf<Int>()) }; var checked by remember { mutableIntStateOf(0) }
    val page = pages.getOrNull(at)
    if (page == null) Column(Modifier.align(Alignment.Center).widthIn(max = 460.dp).padding(24.dp), Arrangement.spacedBy(14.dp)) {
        Title(if (pages.isEmpty()) "There is nothing left to check" else "$checked ${if (checked == 1) "door" else "doors"} checked", size = 26)
        Words(if (odd.isNotEmpty()) "${odd.size} stayed open for you to look at on the plan." else if (pages.isEmpty()) "Every door has been looked at." else "None looked out of place.")
        Solid(if (odd.isEmpty()) "Back" else if (odd.size == 1) "Look at it" else "Look at them", { app.finishSide(odd) })
    } else Column(Modifier.fillMaxSize()) {
        val all = page.flatMap { it.doors }; val wrong = all.count { it in odd }; val right = all.size - wrong; val grid = remember(at) { LazyGridState() }; val go = rememberCoroutineScope()
        // Before the last door of the page has been on the screen, nobody can say that all of them are right.
        var seen by remember(at) { mutableStateOf(false) }
        LaunchedEffect(at) { snapshotFlow { grid.layoutInfo.let { i -> i.totalItemsCount > 0 && i.visibleItemsInfo.lastOrNull()?.let { it.index == i.totalItemsCount - 1 && it.offset.y + it.size.height <= i.viewportEndOffset + 4 } == true } }.collect { if (it) seen = true } }
        Column(Modifier.fillMaxWidth().background(ink.panel).padding(16.dp), Arrangement.spacedBy(8.dp)) {
            Title(if (page[0].isDoubtful) "Are these doors?" else "Do these look right?", size = 24); Words(if (page[0].isDoubtful) "Lintel isn't sure of them. Mark whatever isn't one." else "Mark any door that looks different from the others, or wrong.", color = ink.dim, size = 14)
            Box(Modifier.fillMaxWidth().height(4.dp).background(ink.raised).semantics { contentDescription = "Page ${at + 1} of ${pages.size}" }) { Box(Modifier.fillMaxWidth(at / pages.size.toFloat()).fillMaxHeight().background(ink.red)) }
        }
        LazyVerticalGrid(GridCells.Adaptive(106.dp), Modifier.weight(1f).fillMaxWidth(), grid, PaddingValues(16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            for (b in page) {
                if (!b.isDoubtful) item(span = { GridItemSpan(maxLineSpan) }) {
                    Row(Modifier.semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                        b.hand?.let { DoorPicture(b.kind, it, Modifier.size(34.dp)) }
                        Column { Words("${b.tag.ifEmpty { "No mark" }}, ${b.kind.title.lowercase()} ${b.width.roundToInt()} x ${b.height.roundToInt()}", color = ink.strong, weight = FontWeight.SemiBold); b.hand?.let { Words(it.plain, color = ink.dim, size = 13) } }
                    }
                }
                items(b.doors.size, { b.doors[it] }) { i -> val id = b.doors[i]; Cut(app, id, id in odd) { odd = if (id in odd) odd - id else odd + id; app.phone.feel(Touch.PICK) } }
            }
        }
        Column(Modifier.fillMaxWidth().background(ink.panel).padding(16.dp), Arrangement.spacedBy(8.dp)) {
            Solid(if (!seen) "See the rest" else if (right == 0) "None of these" else if (wrong > 0) "The other $right ${if (right == 1) "is" else "are"} right" else if (right == 1) "It is right" else "All $right are right", {
                if (!seen) go.launch { grid.animateScrollToItem(max(0, grid.layoutInfo.totalItemsCount - 1)); seen = true } else { app.acceptDoors(all.filter { it !in odd }); checked += right; at++ }
            })
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { Plain("Later", { at++ }); Plain("Finish", { app.finishSide(odd) }) }
        }
    }
}

/** A door cut out of the drawing with what is round it, turned so that it opens upwards. */
@Composable
private fun Cut(app: App, id: Int, isOdd: Boolean, onMark: () -> Unit) {
    val o = app.project?.openings?.firstOrNull { it.id == id } ?: return; val look = ink; val d = o.door; val paper = if (look.isDark) Color.Black else Color.White; val pen = if (look.isDark) Color.White else Color.Black
    val leaf = d.leaves.firstOrNull()?.takeIf { d.kind.swings }; val up = leaf?.let { (it.tip - it.hinge).unit } ?: d.opening.direction.perpendicular; val across = d.width * 1.75; val middle = d.opening.midpoint + d.opening.direction.perpendicular * ((if (d.opening.direction.perpendicular.dot(up) >= 0) 1.0 else -1.0) * (leaf?.width ?: 0.0) * 0.42)
    val side = d.opening.direction.perpendicular.let { if (it.dot(up) >= 0) it else it * -1.0 }
    Column(Modifier.clickable(remember { MutableInteractionSource() }, null, role = Role.Checkbox, onClick = onMark).semantics(mergeDescendants = true) { contentDescription = app.say(o); selected = isOdd }, Arrangement.spacedBy(4.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f).background(paper).border(if (isOdd) 4.dp else 1.dp, if (isOdd) look.red else look.line).clipToBounds()) {
            Canvas(Modifier.fillMaxSize()) {
                val k = (size.width / across).toFloat(); val image = app.pictures.firstOrNull() ?: return@Canvas; val turn = (Math.toDegrees(side.angle) - 90).toFloat()
                fun at(p: Point) = Offset((p.x - app.sheet.minX).toFloat(), (app.sheet.maxY - p.y).toFloat())
                val m = at(middle)
                withTransform({ translate(size.width / 2, size.height / 2); rotate(turn, Offset.Zero); scale(k, k, Offset.Zero); translate(-m.x, -m.y) }) {
                    drawImage(image, dstSize = IntSize(app.sheet.width.roundToInt(), app.sheet.height.roundToInt()), colorFilter = ColorFilter.tint(pen), filterQuality = FilterQuality.Medium)
                    for (l in d.leaves) { val h = at(l.hinge); val r = l.width.toFloat(); val line = 1.6f.dp.toPx() / k
                        if (d.kind.swings) { val from = -Math.toDegrees((l.latch - l.hinge).angle).toFloat(); val by = -Math.toDegrees(Angle.wrap((l.tip - l.hinge).angle - (l.latch - l.hinge).angle)).toFloat(); drawArc(look.red.copy(alpha = 0.2f), from, by, true, h - Offset(r, r), Size(2 * r, 2 * r)); drawArc(look.red, from, by, false, h - Offset(r, r), Size(2 * r, 2 * r), style = Stroke(line * 0.5f)); drawLine(look.red, h, at(l.tip), line * 1.4f) }
                        else drawLine(look.red, h, at(l.latch), line * 1.6f) }
                }
            }
            if (isOdd) Box(Modifier.align(Alignment.TopEnd).size(28.dp).background(look.red), Alignment.Center) { Icon(Sign.CLOSE, Color.Black, size = 16.dp) }
        }
        Words("Door $id", color = look.dim, size = 12, lines = 1)
    }
}
