package lintel.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import lintel.*
import kotlin.math.roundToInt

private const val EXAMPLE = "D1 3'-6\" x 7'-0\" 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 2.6 x 7 6 nos bathroom"

/** An order without a drawing: a list of sizes, typed or pasted from a message, and under it what Lintel makes of it. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ListPage(app: App) {
    val list = app.list ?: return
    Column(Modifier.fillMaxSize().background(ink.floor), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.weight(1f).widthIn(max = 720.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp), Arrangement.spacedBy(14.dp)) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Plain("Paste", { app.phone.pasted()?.let { s -> app.list = DoorList(if (list.text.isBlank()) s else list.text.trimEnd('\n') + "\n" + s) } }, active = list.text.isBlank())
                if (list.text.isBlank()) Plain("Try an example", { app.list = DoorList(EXAMPLE) })
            }
            BasicTextField(
                list.text, { app.list = DoorList(it) }, Modifier.fillMaxWidth().heightIn(min = 130.dp).semantics { contentDescription = "The list, one size to a line" }.background(ink.panel).border(1.dp, ink.stroke).padding(12.dp),
                textStyle = TextStyle(ink.strong, 15.sp, FontWeight.Normal, fontFamily = LocalFaces.current.figure, lineHeight = 22.sp), cursorBrush = SolidColor(ink.red), keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false),
            )
            if (list.lines.isEmpty() && list.unread.isEmpty()) Card {
                Title("One size to a line", size = 20); Words("Write it as you would in a message: feet and inches or millimetres, how many, and the hand if you know it. Where a line can mean two things, Lintel asks.")
                for (s in EXAMPLE.split("\n")) Figure(s, color = ink.dim, size = 14)
            } else Understood(app, list)
        }
        Column(Modifier.fillMaxWidth().background(ink.panel).padding(16.dp), Arrangement.spacedBy(8.dp)) {
            val open = list.open
            if (list.lines.isNotEmpty()) { Field("Name", app.listName, "a name for this order") { app.listName = it }; if (open.isNotEmpty()) Words(if (open.size == 1) open[0] else "${open.size} things to settle. ${open[0]}", color = ink.redText, size = 14, weight = FontWeight.Medium) }
            Solid(if (list.quantity == 0) "Make the order" else "Make the order: ${list.quantity} ${if (list.quantity == 1) "door" else "doors"}", app::makeList, enabled = open.isEmpty())
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Understood(app: App, list: DoorList) {
    Title("What Lintel understood", size = 20)
    if (list.usesLeftAndRight) Card {
        Words("Which door does this list call left?", color = ink.strong, size = 17, weight = FontWeight.SemiBold); Words("People mean opposite doors by that word. Ask whoever wrote the list if you aren't sure.", color = ink.dim, size = 14)
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(8.dp)) {
            for (c in Closing.entries) { val on = list.left == c
                Press({ app.list = list.calling(c); app.phone.feel(Touch.PICK) }, ink.raised, if (on) ink.red else ink.stroke.copy(alpha = 0.6f), Modifier.weight(1f).fillMaxHeight(), name = "Left is ${c.name.lowercase()}", chosen = on) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) { DoorPicture(Kind.SINGLE, c, Modifier.size(58.dp)); Words(c.plain, color = ink.strong, size = 14, weight = if (on) FontWeight.SemiBold else FontWeight.Normal); if (on) Icon(Sign.TICK, ink.redText) }
                }
            }
        }
    }
    if (list.unhanded > 0) Tick("${list.unhanded} ${if (list.unhanded == 1) "door has" else "doors have"} no hand. That is settled on site", list.handsLater) { app.list = list.leavingHands(it) }
    list.statedTotal?.takeIf { it != list.quantity }?.let { Card { Words("The list says $it doors in all, and its lines come to ${list.quantity}. Correct whichever is wrong.", color = ink.redText) } }
    for (l in list.lines) key(l.id) { Card {
        val cw = (0 until l.quantity).count { list.hand(l, it) == Closing.CLOCKWISE }; val shown = if (cw * 2 >= l.quantity - (0 until l.quantity).count { list.hand(l, it) == null }) Closing.CLOCKWISE else Closing.ANTICLOCKWISE
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            DoorPicture(l.kind, shown, Modifier.size(40.dp), color = if (l.question == null) ink.red else ink.dim); l.tag?.let { TagChip(it) }
            Figure("${l.width.roundToInt()} x ${l.height.roundToInt()}", Modifier.weight(1f), size = 17, weight = FontWeight.Bold); Title("x ${l.quantity}", size = 20, color = if (l.quantityIsGiven) ink.strong else ink.dim)
        }
        val hands = listOf(l.left to "left", l.right to "right", l.clockwise to "clockwise", l.anticlockwise to "anticlockwise").filter { it.first > 0 }.joinToString(" ") { "${it.first} ${it.second}" }
        Words(listOfNotNull("${DoorList.feetText(l.width)} x ${DoorList.feetText(l.height)}", if (l.kind == Kind.SINGLE) null else l.kind.title.lowercase(), hands.ifEmpty { null }, l.make).joinToString(", "), color = ink.dim, size = 14)
        l.question?.let { q -> Words(q.text, color = ink.redText, weight = FontWeight.SemiBold)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { for (a in q.answers) Plain(a.title, { app.list = list.replacing(l.id, a.line); app.phone.feel(Touch.PICK) }) } }
    } }
    for ((n, s) in list.unread) key("unread $n") { Card { Words("Not understood", color = ink.redText, weight = FontWeight.SemiBold); Figure(s, size = 14); Plain("Leave this line out", { app.list = list.replacing(n, "") }) } }
}
