package lintel.ui

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import lintel.*

/** The whole app. On a wide window the pages stand in a column at the left and a chosen door at the right. */
@Composable
fun LintelScreen(app: App, faces: Faces, modifier: Modifier = Modifier) {
    val dark = when (app.theme) { Theme.SYSTEM -> isSystemInDarkTheme(); Theme.LIGHT -> false; Theme.DARK -> true }
    CompositionLocalProvider(LocalInk provides if (dark) Ink.dark else Ink.light, LocalFaces provides faces) {
        BoxWithConstraints(Modifier.fillMaxSize().background(ink.panel).then(modifier)) {
            val wide = maxWidth >= 720.dp; val low = maxHeight < 480.dp; val open = app.project != null
            Column(Modifier.fillMaxSize()) {
                if (app.page != Page.HOME) TopBar(app)
                Row(Modifier.weight(1f)) {
                    if (open && (wide || low)) Tabs(app, true)
                    Box(Modifier.weight(1f).fillMaxHeight()) {
                        when (app.page) { Page.HOME -> HomePage(app); Page.PAGES -> PagesPage(app); Page.CORNERS -> CornersPage(app); Page.LIST -> ListPage(app); Page.SIDE -> SidePage(app); Page.PLAN -> PlanPage(app, wide || low); Page.CHECK -> CheckPage(app); Page.ORDER -> OrderPage(app); Page.SETTINGS -> SettingsPage(app) }
                    }
                }
                if (open && !wide && !low) Tabs(app, false)
            }
            app.busy?.let { Busy(it) }
            app.problem?.let { why ->
                Box(Modifier.fillMaxSize().padding(16.dp), Alignment.BottomCenter) {
                    Column(Modifier.widthIn(max = 560.dp).background(ink.panel, Chamfer()).border(2.dp, ink.redText, Chamfer()).padding(16.dp).semantics { liveRegion = LiveRegionMode.Assertive }, Arrangement.spacedBy(12.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Icon(Sign.WARN, ink.redText); Words(why, color = ink.strong) }
                        Plain("All right", { app.problem = null })
                    }
                }
            }
        }
    }
}

@Composable
private fun TopBar(app: App) = Row(Modifier.fillMaxWidth().background(ink.panel).padding(horizontal = 4.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
    val open = app.project; val inPlan = app.page == Page.PLAN
    SignButton(Sign.BACK, if (inPlan || open == null) "All plans" else if (app.page == Page.SIDE) "Back to the checks" else "Back to the plan", { if (inPlan) app.close() else app.back() })
    Title(if (app.page == Page.SETTINGS) "Settings" else if (app.page == Page.LIST) "From a list" else open?.name ?: app.snap?.name ?: app.pages?.name ?: "", Modifier.weight(1f).padding(horizontal = 6.dp), 18)
    if (open != null) {
        SignButton(Sign.UNDO, app.undoName?.let { "Undo: $it" } ?: "Nothing to undo", app::undo, enabled = app.undoName != null)
        SignButton(Sign.REDO, app.redoName?.let { "Do again: $it" } ?: "Nothing to do again", app::redo, enabled = app.redoName != null)
        SignButton(Sign.SETTINGS, "Settings", { app.page = Page.SETTINGS }, active = app.page == Page.SETTINGS)
    }
}

@Composable
private fun Tabs(app: App, upright: Boolean) {
    val p = app.project ?: return; val left = p.issues.count { it.holdsUp.isNotEmpty() }
    val all = listOf(Triple(Page.PLAN, Sign.PLAN, "Plan"), Triple(Page.CHECK, Sign.CHECK, if (left == 0) "Check" else "Check $left"), Triple(Page.ORDER, Sign.LIST, "Order"))
    @Composable fun one(t: Triple<Page, Sign, String>, m: Modifier) {
        val on = app.page == t.first; val source = remember { MutableInteractionSource() }
        Column(m.clickable(source, null, role = Role.Tab) { app.page = t.first }.semantics(mergeDescendants = true) { selected = on }.padding(vertical = 8.dp), Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally) {
            Box(Modifier.width(52.dp).height(3.dp).background(if (on) ink.red else Color.Transparent)); Spacer(Modifier.height(3.dp))
            Icon(t.second, if (on) ink.strong else ink.dim); Words(t.third, color = if (on) ink.strong else ink.dim, size = 13, weight = if (on) FontWeight.SemiBold else FontWeight.Medium, align = TextAlign.Center)
        }
    }
    if (upright) Column(Modifier.width(84.dp).fillMaxHeight().background(ink.panel)) { for (t in all) one(t, Modifier.fillMaxWidth()) }
    else Row(Modifier.fillMaxWidth().background(ink.panel)) { for (t in all) one(t, Modifier.weight(1f)) }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PlanPage(app: App, beside: Boolean) {
    val p = app.project ?: return; val view = app.view; val chosen = p.openings.firstOrNull { it.id == app.selected }; val density = LocalDensity.current
    val below = !beside && chosen != null && app.tool == Tool.LOOK
    LaunchedEffect(below) { if (!below) view.covered = 0f }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val half = maxHeight * 0.55f
        Row(Modifier.fillMaxSize()) {
            Box(Modifier.weight(1f).fillMaxHeight()) {
                PlanCanvas(app, view, Modifier.fillMaxSize())
                if (p.list != null && app.tool == Tool.LOOK && chosen == null) Row(Modifier.align(Alignment.TopCenter).padding(12.dp).widthIn(max = 520.dp).background(ink.panel, Chamfer()).border(1.dp, ink.stroke, Chamfer()).padding(12.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    Words("Drawn from your list, so that hands and sizes can be checked by eye", Modifier.weight(1f), ink.strong, 14, FontWeight.Medium); Plain("Change it", app::startList)
                }
                if (p.scaleFrom != ScaleFrom.PERSON && app.tool == Tool.LOOK && chosen == null) Column(Modifier.align(Alignment.TopCenter).padding(12.dp).widthIn(max = 520.dp).background(ink.panel, Chamfer()).border(1.dp, ink.redText, Chamfer()).padding(14.dp), Arrangement.spacedBy(10.dp)) {
                    Words(if (p.scaleFrom == ScaleFrom.DOORS) "These sizes are a guess from the doors themselves. Measure something whose length you know." else "Lintel can't tell how large this plan is. Measure something whose length you know.", color = ink.strong, weight = FontWeight.Medium)
                    Plain("Measure", { app.use(Tool.MEASURE) }, sign = Sign.RULER, active = true)
                }
                if (app.tool == Tool.LOOK && chosen == null) Column(Modifier.align(Alignment.BottomEnd).padding(12.dp), Arrangement.spacedBy(8.dp)) {
                    for ((sign, name, act) in listOfNotNull(Triple(Sign.FIT, "Show the whole plan") { view.fit(app.sheet) }, Triple(Sign.RULER, "Measure") { app.use(Tool.MEASURE) }.takeIf { p.list == null }, Triple(Sign.PLUS, "Add a door") { app.use(Tool.ADD) }))
                        Press(act, ink.raised, ink.stroke, Modifier.size(52.dp), name = name) { Icon(sign) }
                }
                // What covers the plan from below. The view keeps what is being looked at clear of it.
                if (!beside || app.tool != Tool.LOOK) Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().onSizeChanged { view.covered = if (app.tool == Tool.LOOK && chosen != null) it.height.toFloat() else 0f }) {
                    if (app.tool != Tool.LOOK) Box(Modifier.fillMaxWidth().background(ink.panel).border(1.dp, ink.line)) { ToolCard(app) }
                    else if (chosen != null) Box(Modifier.fillMaxWidth().background(ink.panel).border(1.dp, ink.line)) { key(chosen.id) { DoorPanel(app, chosen, Modifier.heightIn(max = half)) } }
                }
            }
            if (beside && chosen != null && app.tool == Tool.LOOK) Row(Modifier.width(372.dp).fillMaxHeight().background(ink.panel)) { Box(Modifier.width(1.dp).fillMaxHeight().background(ink.line)); key(chosen.id) { DoorPanel(app, chosen, Modifier.fillMaxHeight()) } }
        }
    }
}

@Composable
private fun Busy(what: String) = Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)).clickable(remember { MutableInteractionSource() }, null) {}, Alignment.Center) {
    val run = rememberInfiniteTransition(); val x by run.animateFloat(0f, 1f, infiniteRepeatable(tween(1100, easing = LinearEasing), RepeatMode.Reverse))
    Column(Modifier.width(260.dp).background(ink.panel, Chamfer()).border(1.dp, ink.line, Chamfer()).padding(20.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(14.dp)) {
        Title(what, size = 18)
        Box(Modifier.fillMaxWidth().height(4.dp).background(ink.raised)) { Box(Modifier.fillMaxWidth(0.3f).fillMaxHeight().offset(x = (154 * x).dp).background(ink.red)) }
    }
}
