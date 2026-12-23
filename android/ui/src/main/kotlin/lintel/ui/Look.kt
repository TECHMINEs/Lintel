package lintel.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import lintel.Closing
import lintel.Kind
import kotlin.math.*

/**
 * TECHMINES colours for light and dark. Black, white and greys, with one red.
 *
 * Lettering keeps a contrast of at least 4.5 to 1 against what it stands on. The brand's red is too light for small letters on white,
 * so [redText] is a deeper one there.
 */
@Immutable
class Ink(
    val floor: Color, val panel: Color, val raised: Color, val line: Color, val stroke: Color,
    /** The strongest lettering: black on white, white on black. */
    val strong: Color, val body: Color, val dim: Color, val redText: Color, val good: Color, val isDark: Boolean,
) {
    val red = Color(0xFFFF2626)

    companion object {
        val light = Ink(Color(0xFFF1F1F1), Color.White, Color(0xFFE7E7E7), Color(0xFFD6D6D6), Color(0xFF767676), Color(0xFF0A0A0A), Color(0xFF262626), Color(0xFF575757), Color(0xFFC40D16), Color(0xFF12780A), false)
        val dark = Ink(Color.Black, Color(0xFF141414), Color(0xFF232323), Color(0xFF303030), Color(0xFF757575), Color.White, Color(0xFFE2E2E2), Color(0xFFABABAB), Color(0xFFFF5A5A), Color(0xFF39FF14), true)
    }
}

/** Chakra Petch for headings, IBM Plex Sans for reading, JetBrains Mono for figures. The app and the computer load them their own way. */
class Faces(val display: FontFamily, val text: FontFamily, val figure: FontFamily)

val LocalInk = staticCompositionLocalOf { Ink.light }
val LocalFaces = staticCompositionLocalOf { Faces(FontFamily.SansSerif, FontFamily.SansSerif, FontFamily.Monospace) }

val ink: Ink @Composable @ReadOnlyComposable get() = LocalInk.current

@Composable
fun Title(text: String, modifier: Modifier = Modifier, size: Int = 22, color: Color = ink.strong) =
    BasicText(text, modifier.semantics { heading() }, TextStyle(color, size.sp, FontWeight.Bold, fontFamily = LocalFaces.current.display, lineHeight = (size * 1.2).sp))

@Composable
fun Words(text: String, modifier: Modifier = Modifier, color: Color = ink.body, size: Int = 16, weight: FontWeight = FontWeight.Normal, lines: Int = Int.MAX_VALUE, align: TextAlign = TextAlign.Start) =
    BasicText(text, modifier, TextStyle(color, size.sp, weight, fontFamily = LocalFaces.current.text, lineHeight = (size * 1.4).sp, textAlign = align), maxLines = lines, overflow = TextOverflow.Ellipsis)

@Composable
fun Figure(text: String, modifier: Modifier = Modifier, color: Color = ink.strong, size: Int = 16, weight: FontWeight = FontWeight.Medium) =
    BasicText(text, modifier, TextStyle(color, size.sp, weight, fontFamily = LocalFaces.current.figure, lineHeight = (size * 1.35).sp))

/** A rectangle with two corners cut at 45 degrees. */
class Chamfer(private val cut: Dp = 10.dp) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val c = min(with(density) { cut.toPx() }, size.minDimension / 2)
        return Outline.Generic(Path().apply {
            moveTo(c, 0f); lineTo(size.width, 0f); lineTo(size.width, size.height - c); lineTo(size.width - c, size.height); lineTo(0f, size.height); lineTo(0f, c); close()
        })
    }
}

private val cut10 = Chamfer()
private val cut8 = Chamfer(8.dp)

/** Something to press. It is at least 48 dp high, which is what Android asks for, and shows where the keyboard's focus is. */
@Composable
fun Press(onClick: () -> Unit, fill: Color, edge: Color, modifier: Modifier = Modifier, enabled: Boolean = true, shape: Shape = cut8, name: String? = null, chosen: Boolean? = null, content: @Composable RowScope.() -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val focused by source.collectIsFocusedAsState()
    val fade by animateFloatAsState(if (!enabled) 0.4f else if (pressed) 0.7f else 1f)
    Row(
        modifier.defaultMinSize(minHeight = 48.dp).alpha(fade).background(fill, shape).border(if (focused) 3.dp else 1.dp, if (focused) ink.strong else edge, shape)
            .clickable(source, null, enabled, role = Role.Button, onClick = onClick)
            .semantics { if (name != null) contentDescription = name; if (chosen != null) selected = chosen }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically, content = content,
    )
}

/** The one thing to do next on a screen. */
@Composable
fun Solid(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, sign: Sign? = null, enabled: Boolean = true) =
    Press(onClick, ink.red, ink.red, modifier.fillMaxWidth(), enabled, cut10) {
        if (sign != null) Icon(sign, Color.Black)
        Words(text, color = Color.Black, size = 17, weight = FontWeight.SemiBold, align = TextAlign.Center)
    }

@Composable
fun Plain(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, sign: Sign? = null, active: Boolean = false, enabled: Boolean = true, chosen: Boolean? = null) =
    Press(onClick, if (active) ink.red else ink.raised, if (active) ink.red else ink.stroke.copy(alpha = 0.6f), modifier, enabled, chosen = chosen) {
        if (sign != null) Icon(sign, if (active) Color.Black else ink.strong)
        Words(text, color = if (active) Color.Black else ink.strong, weight = FontWeight.Medium, align = TextAlign.Center)
    }

/** A picture to press, with a name for those who can't see it. */
@Composable
fun SignButton(sign: Sign, name: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, active: Boolean = false) =
    Press(onClick, if (active) ink.red else Color.Transparent, if (active) ink.red else Color.Transparent, modifier.size(48.dp), enabled, name = name) { Icon(sign, if (active) Color.Black else ink.strong) }

/** One picture of each kind, drawn on a grid of 24 with square ends, so that none has to be fetched from anywhere. */
enum class Sign(val path: String) {
    BACK("M15 4L7 12L15 20"), CLOSE("M5 5L19 19M19 5L5 19"), UNDO("M9 5L4 10L9 15M4 10H15V19H9"), REDO("M15 5L20 10L15 15M20 10H9V19H15"),
    PLUS("M12 4V20M4 12H20"), TICK("M4 13L9.5 18.5L20 6"), RULER("M3 8H21V16H3ZM7 8V11.5M11 8V13M15 8V11.5M19 8V11.5"), FIT("M4 9V4H9M15 4H20V9M20 15V20H15M9 20H4V15"),
    FILE("M6 3H14L19 8V21H6ZM14 3V8H19"), PHOTO("M3 5H21V19H3ZM3 16L9 10L14 15L17 12L21 16M15.5 8.5H16.5"), CAMERA("M3 7H8L10 4H14L16 7H21V19H3ZM12 9.5L15.5 13L12 16.5L8.5 13Z"), SAMPLE("M4 4H20V20H4ZM4 12H9M13 12H20M9 12V7"),
    SHARE("M12 15V3M7.5 7.5L12 3L16.5 7.5M5 12V21H19V12"), PRINT("M7 8V3H17V8M7 17H3V8H21V17H17M7 14H17V21H7Z"), SETTINGS("M3 7H12M18 7H21M12 4H18V10H12ZM3 17H6M12 17H21M6 14H12V20H6Z"),
    PLAN("M4 4H20V20H4ZM4 12H9M13 12H20M9 12V7"), LIST("M4 6H6M10 6H20M4 12H6M10 12H20M4 18H6M10 18H20"), CHECK("M4 4H20V20H4ZM8 12L11 15L16 9"), BIN("M4 6H20M9 6V3H15V6M6 6L7 21H17L18 6M10 10V17M14 10V17"), NEXT("M9 4L17 12L9 20"), WARN("M12 4L21 20H3ZM12 10V14M12 16.5V17.5"),
}

@Composable
fun Icon(sign: Sign, color: Color = ink.strong, modifier: Modifier = Modifier, size: Dp = 22.dp) {
    val path = remember(sign) { PathParser().parsePathString(sign.path).toPath() }
    Canvas(modifier.size(size)) { scale(this.size.width / 24f, Offset.Zero) { drawPath(path, color, style = Stroke(2f, cap = StrokeCap.Square, miter = 6f)) } }
}

/** A door mark as drawn on plans. */
@Composable
fun TagChip(text: String, filled: Boolean = false) = Box(
    Modifier.background(if (filled) ink.red else ink.raised, Chamfer(6.dp)).border(1.dp, if (filled) ink.red else ink.stroke, Chamfer(6.dp)).padding(horizontal = 12.dp, vertical = 4.dp),
) { Figure(text, color = if (filled) Color.Black else ink.strong, size = 15, weight = FontWeight.Bold) }

/** "Ready", or how much a draft still needs. The words say it, and the colour only repeats them. */
@Composable
fun Status(isFinal: Boolean, text: String) = Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
    Icon(if (isFinal) Sign.CHECK else Sign.WARN, if (isFinal) ink.good else ink.redText, size = 18.dp)
    Words(text, color = ink.strong, size = 14, weight = FontWeight.Medium)
}

/** A name and a value on one line, or on two when the lettering is large. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Fact(name: String, value: String, strong: Boolean = false, warn: Boolean = false) = FlowRow(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.SpaceBetween) {
    Words(name, Modifier.padding(end = 12.dp), if (strong) ink.strong else ink.dim, if (strong) 18 else 16, if (strong) FontWeight.SemiBold else FontWeight.Normal)
    Figure(value, color = if (warn) ink.redText else ink.strong, size = if (strong) 20 else 16, weight = if (strong) FontWeight.Bold else FontWeight.Medium)
}

@Composable
fun Card(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) =
    Column(modifier.fillMaxWidth().background(ink.panel, cut10).border(1.dp, ink.line, cut10).padding(16.dp), Arrangement.spacedBy(12.dp), content = content)

/**
 * A line to type on. What is typed counts when it is finished with, not letter by letter, so that a width of 900 is never taken for
 * one of 9 on the way there.
 */
@Composable
fun Field(name: String, value: String, prompt: String = "", keyboard: KeyboardType = KeyboardType.Text, modifier: Modifier = Modifier, fault: (String) -> String? = { null }, typed: ((String) -> Unit)? = null, done: (String) -> Unit) {
    var text by remember(value) { mutableStateOf(value) }
    var focused by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    val wrong = fault(text.trim())
    fun finish() { val t = text.trim(); if (t != value && fault(t) == null) done(t) }
    Column(modifier, Arrangement.spacedBy(4.dp)) {
        Words(name, color = ink.dim, size = 14)
        BasicTextField(
            text, { text = it; typed?.invoke(it) },
            Modifier.fillMaxWidth().semantics { contentDescription = name }.onFocusChanged { if (focused && !it.isFocused) finish(); focused = it.isFocused },
            textStyle = TextStyle(ink.strong, 17.sp, FontWeight.Medium, fontFamily = LocalFaces.current.figure), cursorBrush = SolidColor(ink.red), singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = keyboard, imeAction = ImeAction.Done), keyboardActions = KeyboardActions { finish(); focus.clearFocus() },
            decorationBox = { inner ->
                Box(Modifier.defaultMinSize(minHeight = 48.dp).background(ink.floor, cut8).border(if (focused) 2.dp else 1.dp, if (wrong != null) ink.redText else if (focused) ink.strong else ink.stroke, cut8).padding(horizontal = 12.dp, vertical = 12.dp), Alignment.CenterStart) {
                    if (text.isEmpty()) Words(prompt, color = ink.dim)
                    inner()
                }
            },
        )
        if (wrong != null) Words(wrong, color = ink.redText, size = 14)
    }
}

/** A few words of which one is chosen. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun <T> Choice(all: List<T>, chosen: T, title: (T) -> String, onChoose: (T) -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
    for (x in all) Plain(title(x), { onChoose(x) }, active = x == chosen, chosen = x == chosen)
}

@Composable
fun Tick(text: String, on: Boolean, onChange: (Boolean) -> Unit) = Row(
    Modifier.fillMaxWidth().defaultMinSize(minHeight = 48.dp).clickable(remember { MutableInteractionSource() }, null, role = Role.Checkbox) { onChange(!on) }.semantics(mergeDescendants = true) { toggleableState = if (on) androidx.compose.ui.state.ToggleableState.On else androidx.compose.ui.state.ToggleableState.Off },
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    Box(Modifier.size(26.dp).background(if (on) ink.red else ink.floor, Chamfer(5.dp)).border(1.dp, if (on) ink.red else ink.stroke, Chamfer(5.dp)), Alignment.Center) { if (on) Icon(Sign.TICK, Color.Black, size = 18.dp) }
    Words(text, color = ink.strong)
}

/** A small plan of a door, open. */
@Composable
fun DoorPicture(kind: Kind, closing: Closing?, modifier: Modifier = Modifier, share: Float = 0.68f, color: Color = ink.red) {
    val wall = ink.dim
    Canvas(modifier.semantics { hideFromAccessibility() }) { door(kind, closing, share, color, wall) }
}

private fun DrawScope.door(kind: Kind, closing: Closing?, share: Float, color: Color, wall: Color) {
    val jamb = size.width * 0.13f; val base = size.height * 0.86f; val line = max(1.5f, size.width * 0.045f); val left = jamb; val right = size.width - jamb; val span = right - left
    fun leaf(hinge: Float, way: Int, r: Float) {
        val box = Rect(hinge - r, base - r, hinge + r, base + r)
        val start = if (way > 0) 270f else 180f
        drawArc(color.copy(alpha = 0.18f), start, 90f, true, box.topLeft, box.size)
        drawArc(color.copy(alpha = 0.75f), start, 90f, false, box.topLeft, box.size, style = Stroke(line / 2))
        drawLine(color, Offset(hinge, base), Offset(hinge, base - r), line)
    }
    val first = closing != Closing.ANTICLOCKWISE
    when (kind) {
        Kind.SINGLE -> leaf(if (first) left else right, if (first) 1 else -1, min(span, size.height * 0.78f))
        Kind.DOUBLE -> { leaf(left, 1, span / 2); leaf(right, -1, span / 2) }
        Kind.UNEQUAL -> { val wide = share.coerceIn(0.55f, 0.85f); val a = if (first) wide else 1 - wide; leaf(left, 1, span * a); leaf(right, -1, span * (1 - a)) }
        Kind.SLIDING, Kind.LIFT -> {
            val part = if (kind == Kind.LIFT) 0.48f else 0.54f; val thick = line * 1.2f
            drawRect(color, Offset(left, base - thick), Size(span * part, thick)); drawRect(color.copy(alpha = 0.7f), Offset(right - span * part, if (kind == Kind.LIFT) base - thick else base + line * 0.3f), Size(span * part, thick))
        }
    }
    for (x in listOf(0f, size.width - jamb)) drawRect(wall, Offset(x, base - line), Size(jamb, line * 2))
}

/** A door as it lies on the plan, with a little of the wall on either side. */
@Composable
fun DoorSketch(d: lintel.Door, modifier: Modifier = Modifier, color: Color = ink.red) {
    val wall = ink.dim
    Canvas(modifier.semantics { hideFromAccessibility() }) {
        val u = d.opening.direction; val stub = d.width * 0.22; val a = d.opening.a - u * stub; val b = d.opening.b + u * stub
        val all = lintel.Box.of(d.leaves.flatMap { listOf(it.hinge, it.latch, it.tip) } + a + b); val k = min(size.width / all.width.coerceAtLeast(1.0), size.height / all.height.coerceAtLeast(1.0)) * 0.94
        fun at(p: lintel.Point) = Offset((size.width / 2 + (p.x - (all.minX + all.maxX) / 2) * k).toFloat(), (size.height / 2 - (p.y - (all.minY + all.maxY) / 2) * k).toFloat())
        val line = max(1.5f, size.minDimension * 0.05f)
        drawLine(wall, at(a), at(d.opening.a), line * 2); drawLine(wall, at(d.opening.b), at(b), line * 2)
        for (l in d.leaves) if (d.kind.swings) {
            val h = at(l.hinge); val r = (l.width * k).toFloat(); val shut = (l.latch - l.hinge).angle; val turn = lintel.Angle.wrap((l.tip - l.hinge).angle - shut); val from = -Math.toDegrees(shut).toFloat(); val by = -Math.toDegrees(turn).toFloat()
            drawArc(color.copy(alpha = 0.18f), from, by, true, h - Offset(r, r), Size(2 * r, 2 * r)); drawArc(color.copy(alpha = 0.75f), from, by, false, h - Offset(r, r), Size(2 * r, 2 * r), style = Stroke(line / 2)); drawLine(color, h, at(l.tip), line)
        } else drawLine(color, at(l.hinge), at(l.latch), line)
    }
}

/** The Lintel mark: a door ajar under its beam. */
@Composable
fun Mark(modifier: Modifier = Modifier) {
    val beam = ink.strong; val red = ink.red
    Canvas(modifier.semantics { hideFromAccessibility() }) {
        scale(size.width / 64f, Offset.Zero) {
            fun box(x: Float, y: Float, w: Float, h: Float, c: Color) = drawRect(c, Offset(x, y), Size(w, h))
            drawRect(red, Offset(1.5f, 1.5f), Size(61f, 61f), style = Stroke(3f))
            box(9f, 10f, 46f, 8f, beam); box(14f, 18f, 4f, 37f, beam); box(46f, 18f, 4f, 37f, beam)
            drawPath(Path().apply { moveTo(20.5f, 22f); lineTo(37f, 28f); lineTo(37f, 56f); lineTo(20.5f, 50f); close() }, red)
            box(31f, 40f, 3f, 5f, Color.Black)
        }
    }
}
