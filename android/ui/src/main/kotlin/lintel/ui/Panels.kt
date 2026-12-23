package lintel.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import lintel.*
import kotlin.math.roundToInt

internal fun String.capital() = replaceFirstChar { it.uppercase() }
internal fun Double.whole() = "${roundToInt()}"
internal fun size(range: ClosedRange<Double>): (String) -> String? = { s -> if (s.isEmpty() || Typed.length(s, range) != null) null else if (Typed.length(s) == null) "Type millimetres, or feet and inches such as 3'-6\"." else "It has to be between ${range.start.whole()} and ${range.endInclusive.whole()} mm." }

/** Everything about one door: what was read, which way it hangs, and what a person says about it. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun DoorPanel(app: App, o: Opening, modifier: Modifier = Modifier) {
    val p = app.project ?: return; val d = o.door; val rules = p.rules
    Column(modifier) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 4.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            TagChip(o.tag.ifEmpty { if (o.isUnsure) "?" else "${o.id}" }, filled = true)
            Words("${d.kind.title}, ${o.widthBy(rules).whole()} x ${o.heightBy(rules).whole()}", Modifier.weight(1f), ink.strong, 17, FontWeight.SemiBold, lines = 2)
            SignButton(Sign.CLOSE, "Close", { app.selected = null })
        }
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 20.dp), Arrangement.spacedBy(14.dp)) {
            d.hand?.let { hand ->
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    DoorPicture(d.kind, hand, Modifier.size(64.dp))
                    Column(Modifier.weight(1f)) { Words(p.hand(hand).capital(), color = ink.strong, size = 17, weight = FontWeight.SemiBold); Words(hand.plain, size = 15) }
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val on = o.review == Review.ACCEPTED; val off = o.review == Review.REJECTED
                Plain(if (on) "Accepted" else "Accept", { app.edit(if (on) "Take back" else "Accept", o.id) { it.copy(review = if (on) Review.PENDING else Review.ACCEPTED) }; app.phone.feel(Touch.DONE) }, sign = Sign.TICK, active = !off, chosen = on)
                Plain(if (off) "Left out" else "Not a door", { app.edit(if (off) "Bring back" else "Leave out", o.id) { it.copy(review = if (off) Review.PENDING else Review.REJECTED) } }, chosen = off)
                app.next()?.let { n -> Plain("Next", { app.selected = n }, sign = Sign.NEXT) }
            }
            if (d.kind == Kind.SINGLE || d.kind == Kind.UNEQUAL) Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(8.dp)) {
                for ((name, change) in listOf<Pair<String, (Opening) -> Opening>>("Hinge on the other side" to Opening::swapHinge, "Open the other way" to Opening::openOtherWay)) {
                    // The picture shows what the door would become, not what it is.
                    Press({ app.edit(name, o.id, change); app.phone.feel(Touch.PICK) }, ink.raised, ink.stroke.copy(alpha = 0.6f), Modifier.weight(1f).fillMaxHeight()) {
                        DoorSketch(change(o).door, Modifier.size(40.dp), ink.strong); Words(name, Modifier.weight(1f), ink.strong, 15, FontWeight.Medium)
                    }
                }
            }
            Words("What kind of door", color = ink.dim, size = 14)
            Choice(Kind.entries, d.kind, { it.title }) { k -> if (k != d.kind) app.edit("Change the kind", o.id) { it.asKind(k) } }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Field("Opening width", o.width?.whole() ?: "", "${rules.stepped(o.drawnWidth).whole()} drawn", KeyboardType.Number, Modifier.weight(1f), size(300.0..8000.0)) { s -> app.edit("Width", o.id) { it.copy(width = Typed.length(s), siteKept = false) } }
                Field("Opening height", o.height?.whole() ?: "", "${rules.usualHeight.whole()} usual", KeyboardType.Number, Modifier.weight(1f), size(1200.0..6000.0)) { s -> app.edit("Height", o.id) { it.copy(height = Typed.length(s)) } }
            }
            Field("Width measured on site", o.site?.whole() ?: "", "not measured", KeyboardType.Number, fault = size(300.0..8000.0)) { s -> app.edit("On site", o.id) { it.copy(site = Typed.length(s), siteKept = false) } }
            o.siteGap(rules)?.let { gap ->
                Words("$gap.", color = ink.redText, size = 15)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Plain("Order what was measured", { app.edit("Order what was measured", o.id) { it.copy(width = it.site) } }, active = true)
                    Plain("Keep the size", { app.edit("Keep the size", o.id) { it.copy(siteKept = true) } })
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Field("Door mark", o.tag, "D1", modifier = Modifier.weight(1f)) { s -> app.edit("Door mark", o.id) { it.copy(tag = s) } }
                Field("Made of", o.make, "flush, teak veneer", modifier = Modifier.weight(1f)) { s -> app.edit("Made of", o.id) { it.copy(make = s) } }
            }
            Field("Note", o.note, "for whoever fits it") { s -> app.edit("Note", o.id) { it.copy(note = s) } }
            Fact("On the drawing", "${o.drawnWidth.whole()} mm")
            Words("Why Lintel took it for a door", color = ink.dim, size = 14)
            for (e in o.read.evidence) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Icon(if (e.supports) Sign.TICK else Sign.WARN, if (e.supports) ink.good else ink.redText, Modifier.padding(top = 3.dp), 16.dp); Words(e.text, size = 15) }
        }
    }
}

/** What to do with the tool in the hand, one step at a time. */
@Composable
fun ToolCard(app: App, modifier: Modifier = Modifier) {
    val p = app.project ?: return; val n = app.points.size
    Column(modifier.padding(16.dp), Arrangement.spacedBy(12.dp)) {
        val line = app.measured
        Row(verticalAlignment = Alignment.CenterVertically) {
            Words(
                if (app.tool == Tool.ADD) listOf("Touch the hinge side of the opening.", "Now the side it shuts against.", "Now anywhere on the side it opens to.")[n.coerceAtMost(2)]
                else if (n == 0) "Touch one end of something whose length you know." else if (n == 1) "Now its other end." else "How long is it really?",
                Modifier.weight(1f), ink.strong, 17, FontWeight.SemiBold,
            )
            SignButton(Sign.CLOSE, "Put the tool away", { app.use(Tool.LOOK) })
        }
        if (line == null) Words("Hold and slide to aim. Two fingers move the plan.${if (app.tool == Tool.MEASURE) " A long wall gives a better scale than a door." else ""}", size = 15)
        else {
            var text by remember(line) { mutableStateOf("") }
            val mm = Typed.length(text, 50.0..200_000.0); val agrees = mm != null && p.agrees(line, mm); val trial = if (mm != null && !agrees) Project.trial(p, mm / line.length) else null
            if (p.scaleFrom != ScaleFrom.NOTHING) Fact("At the present scale", "${(line.length * p.millimetresPerPixel).whole()} mm")
            Field("Its real length", text, "3600 or 11'-10\"", KeyboardType.Text, fault = size(50.0..200_000.0), typed = { text = it }) {}
            if (agrees) Words("That agrees with the present scale.", color = ink.good, size = 15)
            trial?.let { (sizes, doubt) -> Words(sizes, size = 15); if (doubt != null) Words(doubt, color = ink.redText, size = 15) }
            Solid(if (agrees) "It agrees. Keep the scale" else if (trial?.second != null) "Set it all the same" else "Set the scale", { mm?.let(app::measure) }, enabled = mm != null)
            Plain("Measure again", app::again)
        }
    }
}
