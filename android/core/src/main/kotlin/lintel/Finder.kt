package lintel

import kotlin.math.*

/** Which way a leaf turns as it closes, seen from above. IS 4043 calls them 5 and 6. */
enum class Closing(val symbol: Int) { CLOCKWISE(5), ANTICLOCKWISE(6);
    val reversed get() = if (this == CLOCKWISE) ANTICLOCKWISE else CLOCKWISE
    /** A sentence a carpenter can check at the opening. */
    val plain get() = if (this == CLOCKWISE) "Push it open: the hinges are on your left." else "Push it open: the hinges are on your right."
}

data class Leaf(val hinge: Point, val latch: Point, val tip: Point) {
    val width get() = hinge.distance(latch)
    val closing get() = if (Angle.wrap((latch - hinge).angle - (tip - hinge).angle) < 0) Closing.CLOCKWISE else Closing.ANTICLOCKWISE
}

enum class Kind(val title: String) { SINGLE("Single"), DOUBLE("Double"), UNEQUAL("Unequal double"), SLIDING("Sliding"), LIFT("Lift door");
    val swings get() = this == SINGLE || this == DOUBLE || this == UNEQUAL }

data class Evidence(val text: String, val supports: Boolean)

data class Door(val kind: Kind, val leaves: List<Leaf>, val opening: Segment, val confidence: Double, val evidence: List<Evidence> = emptyList(), val bothWays: Boolean = false) {
    val hand: Closing? get() = if (bothWays) null else when (kind) { Kind.SINGLE -> leaves.firstOrNull()?.closing; Kind.UNEQUAL -> leaves.maxByOrNull { it.width }?.closing; else -> null }
    val box get() = Box.of(leaves.flatMap { listOf(it.hinge, it.latch, it.tip) } + opening.a + opening.b)
    val width get() = opening.length
}

class Drawing(val lines: List<Segment>, val arcs: List<Arc>, val box: Box, /** Rebuilt from a picture, so places are only good to about a pixel. */ val isTraced: Boolean = false) {
    companion object {
        /** The doors on a picture. Hinged ones that only show when near-touching lines are taken as one are added to what the first look found. */
        fun doors(t: Traced, box: Box, millimetresPerPixel: Double): List<Door> {
            val out = Finder(Drawing(t.lines, t.arcs, box, true), millimetresPerPixel).doors().toMutableList(); val bold = t.bold ?: return out
            for (s in Finder(Drawing(bold.lines, bold.arcs, box, true), millimetresPerPixel).doors()) {
                if (!s.kind.swings || s.confidence < 0.75) continue
                val there = out.filter { d -> d.opening.midpoint.distance(s.opening.midpoint) < 0.6 * max(d.width, s.width) || d.leaves.any { a -> s.leaves.any { b -> a.hinge.distance(b.hinge) < 0.25 * s.width && a.tip.distance(b.tip) < 0.35 * s.width } } }
                // Whatever the first look was sure of stands.
                if (there.any { it.confidence >= 0.75 || it.confidence >= s.confidence }) continue
                out.removeAll(there); out.add(s)
            }
            return out
        }
    }
}

/** What is measured about an arc that may be a door swing. The names are those of the iPhone app. */
class Swing(val leaf: Leaf, val radius: Double, val arc: Int, val own: Set<Int>) {
    var sweep = 0.0; var width = 0.0; var leafShare = 0.0; var panel = 0.0; var threshold = 0.0; var hingeJamb = 0.0; var latchJamb = 0.0; var wallAtHinge = 0.0; var wallAtLatch = 0.0
    var concentric = 0.0; var clutter = 0.0; var offSquare = 0.0; var meetsTip = 0.0; var sill = 0.0; var offCentre = 0.0; var score = 0.0; var bothWays = false; var couldTurn = false; var others = listOf<Swing>()

    /** Rules written by hand, not fitted to anybody's drawings. */
    fun judge(): Double {
        val tooSmall = max(0.0, 575 - width) / 70; val tooLarge = max(0.0, width - 1300) / 200
        val shape = 3.0 * leafShare + 0.6 * panel + 1.6 * meetsTip - 1.6 * min(60.0, offSquare) / 45 - 0.8 * offCentre
        val place = 1.2 * (hingeJamb + latchJamb) + 0.9 * (wallAtHinge + wallAtLatch) + 0.5 * sill
        return 1 / (1 + exp(-(-4.2 + shape + place - 1.6 * min(1.0, concentric / 3) - 1.8 * min(1.0, clutter / 6) - tooSmall - tooLarge)))
    }
    val rank get() = leafShare * 1.6 + meetsTip * 0.5 + panel * 0.5 + (wallAtHinge + wallAtLatch) * 0.7 + latchJamb * 0.6 - threshold * 0.15
    val isLoose get() = wallAtHinge + wallAtLatch < 0.15 && latchJamb < 0.5
    val isOpenEnded get() = wallAtLatch < 0.1 && latchJamb < 0.3
}

/** Finds the doors on a drawing of known scale. It follows the iPhone app's finder step by step, and is marked by the same examiner. */
class Finder(drawing: Drawing, millimetresPerUnit: Double) {
    private val lines = drawing.lines; private val arcs = drawing.arcs; private val traced = drawing.isTraced
    private val index = SpatialIndex(lines.map(::boxOf)); private val arcIndex = SpatialIndex(arcs.map { it.box }); private val mm = 1 / millimetresPerUnit
    private fun deg(d: Double) = Angle.radians(d)

    fun doors(): List<Door> {
        val all = arcs.indices.mapNotNull { read(it) }; val used = HashSet<Int>(); val usedLines = HashSet<Int>(); val doors = ArrayList<Door>()
        // Two mirrored arcs meeting at their latches are seldom anything but a door.
        class Pair(val a: Int, val b: Int, val left: Swing, val right: Swing, val cost: Double)
        val pairs = ArrayList<Pair>()
        for (i in all.indices) for (j in i + 1 until all.size) {
            if (all[i].leaf.hinge.distance(all[j].leaf.hinge) > all[i].radius + all[j].radius + 400 * mm) continue
            if (1 - (1 - all[i].score) * (1 - all[j].score) <= 0.5 || min(all[i].score, all[j].score) <= 0.02) continue
            var best: Pair? = null
            for (a in listOf(all[i]) + all[i].others) for (b in listOf(all[j]) + all[j].others) {
                fun overlooks(r: Swing, s: Swing) = r.leafShare < 0.5 && s.leafShare > 0.9 && s.meetsTip == 1.0 && s.score > 0.8
                if (overlooks(a, all[i]) || overlooks(b, all[j])) continue
                val c = pairCost(a, b) ?: continue
                if (c < (best?.cost ?: 1e9)) best = Pair(i, j, a, b, c)
            }
            best?.let { pairs.add(it) }
        }
        for (c in pairs.sortedBy { it.cost }) {
            if (c.a in used || c.b in used) continue
            val a = c.left; val b = c.right; used.add(c.a); used.add(c.b)
            val mid = Point.midpoint(a.leaf.hinge, b.leaf.hinge); val wide = a.leaf.hinge.distance(b.leaf.hinge)
            if (traced && doors.any { it.leaves.size == 2 && it.opening.midpoint.distance(mid) < 0.25 * wide }) continue
            usedLines += a.own; usedLines += b.own; usedLines += sills(a.leaf.hinge, b.leaf.hinge)
            val equal = abs(a.radius - b.radius) < (if (traced) 0.14 else 0.06) * max(a.radius, b.radius)
            doors.add(Door(if (equal) Kind.DOUBLE else Kind.UNEQUAL, listOf(a.leaf, b.leaf), opening(a.leaf.hinge, b.leaf.hinge, a.own + b.own), 1 - (1 - all[c.a].score) * (1 - all[c.b].score), listOf(Evidence("Two swings meet in the middle", true)) + explain(a), a.bothWays && b.bothWays))
        }
        for (i in all.indices.sortedByDescending { all[it].score }) {
            val s = all[i]
            if (i in used || s.score <= 0.5 || s.radius <= 420 * mm) continue
            usedLines += s.own
            val o = Segment(s.leaf.hinge, s.leaf.latch); val tol = 0.15 * s.radius + 60 * mm
            val twin = doors.indexOfFirst { d -> (d.opening.a.distance(o.a) < tol && d.opening.b.distance(o.b) < tol) || (d.opening.a.distance(o.b) < tol && d.opening.b.distance(o.a) < tol) }
            if (twin >= 0) {
                val d = doors[twin]; val l = d.leaves.first()
                if (d.kind == Kind.SINGLE && l.hinge.distance(s.leaf.hinge) < 0.15 * s.radius && (l.latch - l.hinge).cross(l.tip - l.hinge) * (s.leaf.latch - s.leaf.hinge).cross(s.leaf.tip - s.leaf.hinge) < 0) doors[twin] = d.copy(bothWays = true)
                continue
            }
            if (traced && doors.any { d -> d.leaves.any { l -> l.hinge.distance(s.leaf.hinge) < 0.3 * s.radius && l.tip.distance(s.leaf.tip) < 0.35 * s.radius && (l.latch.distance(s.leaf.latch) < 0.35 * s.radius || (l.closing == s.leaf.closing && l.tip.distance(s.leaf.tip) < 0.15 * s.radius)) } }) continue
            val doubtful = s.isLoose || s.isOpenEnded || s.couldTurn
            val why = explain(s) + (if (s.isOpenEnded && !s.isLoose) listOf(Evidence("Nothing to close against. It may be one leaf of a pair", false)) else emptyList()) + (if (s.couldTurn) listOf(Evidence("It could also shut the other way round, along the line drawn as its open leaf", false)) else emptyList())
            doors.add(Door(Kind.SINGLE, listOf(s.leaf), opening(s.leaf.hinge, s.leaf.latch, s.own), if (doubtful) min(0.7, s.score) else s.score, why, s.bothWays))
        }
        doors += slidingDoors(usedLines).filter { it.confidence > 0.5 }
        // A door in a building has the rest of the building joined on to it. One by itself explains a symbol.
        for (i in doors.indices) if (doors[i].confidence > 0.7 && standsAlone(doors[i], doors)) doors[i] = doors[i].copy(confidence = 0.7, evidence = doors[i].evidence + Evidence("No building round it", false))
        return doors
    }

    private fun pairCost(a: Swing, b: Swing): Double? {
        val big = max(a.radius, b.radius); val small = min(a.radius, b.radius); val both = a.radius + b.radius
        if (small <= 0.25 * big) return null
        val meet = a.leaf.latch.distance(b.leaf.latch); val span = a.leaf.hinge.distance(b.leaf.hinge)
        if (meet >= min((if (traced) 170 else 120) * mm, 0.3 * small) || abs(span - both) >= (if (traced) 0.17 else 0.1) * both) return null
        val u = (b.leaf.hinge - a.leaf.hinge).unit
        if (u.cross(a.leaf.tip - a.leaf.hinge) * u.cross(b.leaf.tip - b.leaf.hinge) <= 0) return null
        // Both shut in one straight line. Two half-open doors in a corner nearly touch at their tips and shut at right angles.
        if (listOf(a, b).any { Angle.betweenLines((it.leaf.latch - it.leaf.hinge).angle, u.angle) >= deg(13.0) }) return null
        return meet / small + abs(span - both) / span
    }

    private fun explain(s: Swing) = listOfNotNull(
        Evidence("${s.sweep.roundToInt()}° swing arc", s.offSquare < 20),
        if (s.leafShare > 0.6) Evidence(if (s.panel > 0.6) "Leaf drawn as a panel" else "Leaf drawn along the open edge", true) else Evidence("No clear leaf line", false),
        if (s.hingeJamb > 0.6 && s.latchJamb > 0.6) Evidence("Jambs on both sides", true) else Evidence("A jamb is missing", false),
        if (s.wallAtHinge + s.wallAtLatch > 1) Evidence("Sits in line with a wall", true) else if (s.isLoose) Evidence("Stands in no wall", false) else null,
        if (s.clutter > 1) Evidence("Lines cross the swing", false) else null)

    private fun standsAlone(d: Door, doors: List<Door>): Boolean {
        val near = 0.35 * d.width; val most = 3 * d.width; var area = d.box; val seen = HashSet<Int>(); val passed = HashSet<Int>(); var grew = true
        fun add(b: Box) { area = Box(min(area.minX, b.minX), min(area.minY, b.minY), max(area.maxX, b.maxX), max(area.maxY, b.maxY)) }
        while (grew) {
            grew = false; val reach = area.inset(-near)
            for (i in index.query(reach)) if (seen.add(i)) { add(boxOf(lines[i])); grew = true; if (max(area.width, area.height) > most || seen.size > 400) return false }
            doors.forEachIndexed { n, o -> if (n !in passed && o.box.intersects(reach)) { passed.add(n); add(o.box); grew = true } }
        }
        return max(area.width, area.height) <= most
    }

    // Swings

    private fun upToLeaf(arc: Arc): Arc {
        val r = arc.radius
        if (r <= 220 * mm || r >= 2300 * mm || arc.sweep >= 3) return arc
        fun more(end: Point, out: Double): Double {
            var best = 0.0; val from = (end - arc.center).angle
            for (j in index.query(end, 0.14 * r)) { val l = lines[j]
                if (l.length <= 0.6 * r || l.length >= 1.3 * r || l.lineDistance(arc.center) >= 0.05 * r) continue
                for (p in listOf(l.a, l.b)) if (abs(p.distance(arc.center) - r) < 0.04 * r) { val t = Angle.wrap((p - arc.center).angle - from) * out; if (t > deg(0.7) && t < deg(7.0) && (best == 0.0 || t < best)) best = t } }
            return best
        }
        val after = more(arc.endPoint, 1.0); val before = more(arc.startPoint, -1.0)
        return if (after + before == 0.0) arc else Arc(arc.center, r, arc.start - before, arc.sweep + after + before)
    }

    private fun read(i: Int): Swing? {
        val arc = upToLeaf(arcs[i]); val sweep = Angle.degrees(arc.sweep); val r = arc.radius
        if (sweep <= 14 || sweep >= 185 || r <= 220 * mm || r >= 2300 * mm) return null
        val all = ArrayList<Swing>()
        if (sweep > 150) for (tip in listOf(arc.startPoint, arc.endPoint)) all.add(measure(i, arc, arc.center, tip, arc.at(0.5), sweep).also { it.bothWays = true })
        else {
            all.add(measure(i, arc, arc.center, arc.startPoint, arc.endPoint, sweep)); all.add(measure(i, arc, arc.center, arc.endPoint, arc.startPoint, sweep))
            if (sweep > 50 && all.none { it.meetsTip == 1.0 && it.latchJamb >= 0.5 && it.wallAtLatch > 0.3 }) for (tip in listOf(arc.startPoint, arc.endPoint)) {
                val s = measure(i, arc, arc.center, tip, arc.at(0.5), sweep / 2); s.bothWays = true
                if (s.meetsTip == 1.0 && s.latchJamb >= 0.75 && s.wallAtLatch > 0.3 && s.wallAtHinge > 0.3) all.add(s)
            }
        }
        if (all.all { it.leafShare < 0.6 || it.meetsTip == 0.0 }) for ((tip, latch) in listOf(arc.startPoint to arc.endPoint, arc.endPoint to arc.startPoint)) {
            val h = hinge(tip, latch, arc) ?: continue; val turn = abs(Angle.wrap((latch - h).angle - (tip - h).angle))
            if (turn > deg(14.0)) all.add(measure(i, arc, h, tip, latch, Angle.degrees(turn), true))
        }
        for (s in all) s.score = s.judge()
        val best = all.maxByOrNull { it.rank } ?: return null; val rest = all.filter { it !== best }
        best.couldTurn = !best.bothWays && rest.any { !it.bothWays && it.leaf.hinge.distance(best.leaf.hinge) < 0.1 * best.radius && it.leafShare > 0.9 && it.meetsTip == 1.0 && it.latchJamb > 0.5 && it.wallAtHinge > 0.5 && it.wallAtLatch > 0.5 && best.rank - it.rank < 0.3 }
        best.others = rest
        return best
    }

    private fun hinge(tip: Point, latch: Point, arc: Arc): Point? {
        val gap = tip.distance(latch); if (gap <= 120 * mm) return null
        var best = 1.0; var out: Point? = null
        for (j in index.query(tip, 60 * mm)) for ((near, far) in lines[j].let { listOf(it.a to it.b, it.b to it.a) }) {
            val r = far.distance(tip); if (near.distance(tip) >= 60 * mm || r <= 400 * mm || r >= 1500 * mm) continue
            val error = abs(far.distance(latch) - r) / r; val bulge = (arc.at(0.5) - far).length
            if (error < 0.12 && bulge > 0.85 * r && bulge < 1.2 * r && gap < 1.6 * r && error < best) { best = error; out = far }
        }
        return out
    }

    private class Cover(var share: Double, val lines: List<Int>, val offsets: List<Double>)

    /** How much of the way from [a] to [b] has lines drawn along it, no further than [lo] to [hi] to the side. */
    private fun coverage(a: Point, b: Point, lo: Double, hi: Double, angle: Double = 5.0): Cover {
        val length = a.distance(b); if (length <= 0) return Cover(0.0, emptyList(), emptyList())
        val u = (b - a).unit; val n = u.perpendicular; val spans = ArrayList<Pair<Double, Double>>(); val which = ArrayList<Int>(); val offsets = ArrayList<Double>()
        for (i in index.query(Box.of(a, b).inset(-max(abs(lo), abs(hi))))) {
            val s = lines[i]; if (s.length <= 12 * mm || Angle.betweenLines(s.angle, u.angle) >= deg(angle)) continue
            val o1 = (s.a - a).dot(n); val o2 = (s.b - a).dot(n); if (o1 !in lo..hi || o2 !in lo..hi) continue
            val t1 = (s.a - a).dot(u) / length; val t2 = (s.b - a).dot(u) / length; val x = max(0.0, min(t1, t2)); val y = min(1.0, max(t1, t2)); if (y - x <= 0.01) continue
            spans.add(x to y); which.add(i); offsets.add((o1 + o2) / 2)
        }
        var end = 0.0; var share = 0.0
        for ((x, y) in spans.sortedBy { it.first }) if (y > end) { share += y - max(x, end); end = y }
        return Cover(share, which, offsets)
    }

    private fun jamb(p: Point, own: Set<Int>): Double {
        val near = 45 * mm; val far = 160 * mm; var best = 1e18
        for (i in index.query(p, far)) if (i !in own && lines[i].length > 25 * mm) best = min(best, lines[i].distance(p))
        return if (best <= near) 1.0 else if (best >= far) 0.0 else 1 - (best - near) / (far - near)
    }

    private fun wall(p: Point, u: Point, own: Set<Int>): Double {
        val run = 320 * mm; val n = u.perpendicular; val spans = ArrayList<Pair<Double, Double>>()
        for (i in index.query(Box.of(p, p + u * run).inset(-run))) { if (i in own) continue
            val s = lines[i]; if (s.length <= 60 * mm || Angle.betweenLines(s.angle, u.angle) >= deg(5.0) || abs((s.midpoint - p).dot(n)) >= run) continue
            val t1 = (s.a - p).dot(u) / run; val t2 = (s.b - p).dot(u) / run; val x = max(0.0, min(t1, t2)); val y = min(1.0, max(t1, t2)); if (y > x) spans.add(x to y) }
        var end = 0.0; var total = 0.0
        for ((x, y) in spans.sortedBy { it.first }) if (y > end) { total += y - max(x, end); end = y }
        return total
    }

    private fun sills(a: Point, b: Point): List<Int> {
        val gap = a.distance(b); if (gap <= 0) return emptyList(); val w = (b - a).unit; val depth = 420 * mm
        val found = index.query(Box.of(a, b).inset(-depth)).filter { j -> val s = lines[j]; val t1 = (s.a - a).dot(w); val t2 = (s.b - a).dot(w)
            s.length > 0.8 * gap && s.length < 1.25 * gap && Angle.betweenLines(s.angle, w.angle) < deg(3.0) && abs((s.midpoint - a).dot(w.perpendicular)) < depth && abs(min(t1, t2)) < 0.13 * gap && abs(max(t1, t2) - gap) < 0.13 * gap }
        return if (found.size > 2) emptyList() else found
    }

    private fun measure(i: Int, arc: Arc, hinge: Point, tip: Point, latch: Point, sweep: Double, offCentre: Boolean = false): Swing {
        val r = if (offCentre) hinge.distance(tip) else arc.radius; val thick = min(85 * mm, 0.16 * r); val u = (tip - hinge).unit; val n = u.perpendicular
        val cover = coverage(hinge, tip, -thick, thick); fun along(p: Point) = (p - hinge).dot(u) / r
        val inside = cover.lines.indices.filter { k -> val s = lines[cover.lines[k]]; val lo = min(along(s.a), along(s.b)); val hi = max(along(s.a), along(s.b)); lo > -0.09 && hi < 1.09 && hi > 0.2 }
        val own = HashSet(inside.map { cover.lines[it] })
        for (end in listOf(hinge, tip)) for (j in index.query(end, thick * 1.3)) { val s = lines[j]
            if (j !in own && s.length < thick * 1.3 && Angle.betweenLines(s.angle, n.angle) < deg(8.0) && abs((s.a - end).dot(n)) < thick * 1.2 && abs((s.b - end).dot(n)) < thick * 1.2 && abs((s.midpoint - end).dot(u)) < 40 * mm) own.add(j) }
        val s = Swing(Leaf(hinge, latch, tip), r, i, own)
        s.offCentre = if (offCentre) 1.0 else 0.0; s.sweep = sweep; s.width = r / mm; s.offSquare = if (sweep > 150) abs(sweep - 180) else abs(sweep - 90); s.leafShare = cover.share
        for (k in inside) { val l = lines[cover.lines[k]]; if (l.length > 0.4 * r && abs(max(along(l.a), along(l.b)) - 1) < 0.05) s.meetsTip = 1.0 }
        if (traced && s.meetsTip == 0.0 && cover.share > 0.9 && coverage(hinge + u * (1.07 * r), hinge + u * (1.3 * r), -thick, thick).share < 0.35) s.meetsTip = 1.0
        if (inside.isNotEmpty()) { val lo = inside.minOf { cover.offsets[it] }; val hi = inside.maxOf { cover.offsets[it] }
            if (hi - lo > 12 * mm) s.panel = min(1.0, min(inside.filter { cover.offsets[it] < lo + 8 * mm }.maxOf { lines[cover.lines[it]].length }, inside.filter { cover.offsets[it] > hi - 8 * mm }.maxOf { lines[cover.lines[it]].length }) / r) }
        for (j in sills(hinge, latch)) if (own.add(j)) s.sill = 1.0
        s.threshold = coverage(hinge, latch, -60 * mm, 60 * mm, 3.0).share; s.hingeJamb = jamb(hinge, own); s.latchJamb = jamb(latch, own)
        val line = (latch - hinge).unit; s.wallAtLatch = wall(latch, line, own); s.wallAtHinge = wall(hinge, line * -1.0, own)
        for (j in arcIndex.query(hinge, r)) if (j != i) { val o = arcs[j]; if (o.center.distance(hinge) < 0.05 * r && o.radius > 0.1 * r && abs(o.radius - r) > 0.03 * r) s.concentric += 1 }
        val mid = (arc.at(0.5) - hinge).angle; val probe = listOf(0.35, 0.6, 0.85).map { hinge + Point.polar(r * it, mid) }; val cut = HashSet<Int>()
        for (k in 0..1) for (j in index.query(Box.of(probe[k], probe[k + 1]))) if (j !in own && cross(lines[j], Segment(probe[k], probe[k + 1]))) cut.add(j)
        s.clutter = cut.size.toDouble()
        return s
    }

    private fun cross(s: Segment, t: Segment): Boolean { val d = s.b - s.a; val e = t.b - t.a; val k = d.cross(e); if (abs(k) < 1e-12) return false; val a = (t.a - s.a).cross(e) / k; val b = (t.a - s.a).cross(d) / k; return a in 0.0..1.0 && b in 0.0..1.0 }

    /** The opening between the walls, which is what a frame has to fit. The leaf is drawn a little narrower. */
    private fun opening(a: Point, b: Point, own: Set<Int>): Segment { val axis = (b - a).unit; return Segment(face(a, axis * -1.0, axis, own), face(b, axis, axis, own)) }

    private fun face(p: Point, out: Point, axis: Point, own: Set<Int>): Point {
        val far = if (traced) 175.0 else 125.0; val faces = ArrayList<Double>()
        for (i in index.query(Box.of(p + out * (-15 * mm), p + out * (175 * mm)).inset(-260 * mm))) { if (i in own) continue
            val s = lines[i]; if (s.length <= 45 * mm || Angle.betweenLines(s.angle, axis.perpendicular.angle) >= deg(if (traced && s.length < 350 * mm) 10.0 else 4.0)) continue
            val t = (s.midpoint - p).dot(out); val c1 = (s.a - p).cross(out); val c2 = (s.b - p).cross(out)
            if (t > -12 * mm && t < far * mm && min(c1, c2) < 240 * mm && max(c1, c2) > -240 * mm && abs(s.midpoint.x - p.x) + abs(s.midpoint.y - p.y) < 420 * mm) faces.add(t) }
        val near = faces.minOrNull()
        if (near == null) {
            // The end of a wall isn't always drawn, or traced. Its two sides still stop there, both at the same place.
            val starts = index.query(Box.of(p + out * (-15 * mm), p + out * (125 * mm)).inset(-260 * mm)).filter { it !in own }.map { lines[it] }.filter { it.length > 180 * mm && Angle.betweenLines(it.angle, axis.angle) < deg(3.0) && abs((it.midpoint - p).cross(out)) < 260 * mm }.map { min((it.a - p).dot(out), (it.b - p).dot(out)) }.filter { it > -12 * mm && it < 125 * mm }.sorted()
            for (k in 0 until starts.size - 1) if (starts[k + 1] - starts[k] < 15 * mm) return p + out * starts[k]
            return p
        }
        // Some plans draw the frame too: a small box between the leaf and the wall. The wall is its far side.
        for (t in faces.filter { it > near + 24 * mm && it < near + 95 * mm }.sorted()) {
            val from = p + out * near; val depth = t - near
            val framed = index.query(Box.of(from, p + out * t).inset(-260 * mm)).any { val s = lines[it]; abs(s.length - depth) < (if (traced) 16 else 8) * mm && Angle.betweenLines(s.angle, axis.angle) < deg(if (traced) 18.0 else 4.0) && abs((s.midpoint - from).dot(out) - depth / 2) < (if (traced) 13 else 6) * mm }
            if (framed || (traced && flushFrame(p, out, near, t))) return p + out * t
        }
        return p + out * near
    }

    private fun flushFrame(p: Point, out: Point, near: Double, back: Double) = index.query(Box.of(p + out * back).inset(-260 * mm)).any { i ->
        val s = lines[i]
        s.length > 60 * mm && s.length < 420 * mm && Angle.betweenLines(s.angle, out.perpendicular.angle) < deg(8.0) && abs((s.midpoint - p).dot(out) - back) < 5 * mm && listOf(s.a, s.b).all { end ->
            index.query(end, 16 * mm).any { j -> val f = lines[j]; val t1 = (f.a - p).dot(out); val t2 = (f.b - p).dot(out); j != i && Angle.betweenLines(f.angle, out.angle) < deg(3.0) && f.distance(end) < 16 * mm && min(t1, t2) < near + 14 * mm && max(t1, t2) > back + 60 * mm } } }

    // Doors that slide

    private class Panel(val axis: Segment, val thick: Double, val lines: List<Int>, val closed: Int)

    private fun panels(used: Set<Int>): List<Panel> {
        val out = ArrayList<Panel>(); val work = lines.indices.filter { it !in used }.map { lines[it] to it }.toMutableList(); val whole = work.size
        if (traced) for (i in lines.indices) { val l = lines[i]; if (i in used || l.length <= 500 * mm) continue
            // On a scan, the edge of a leaf that lies flush with the wall becomes one line with it. It is cut where something stops against it.
            val u = l.direction; val cuts = arrayListOf(0.0, l.length)
            for (j in index.query(boxOf(l).inset(-20 * mm))) { val c = lines[j]; if (j == i || c.length >= 420 * mm || c.length <= 22 * mm || Angle.betweenLines(c.angle, u.perpendicular.angle) >= deg(18.0)) continue
                for (end in listOf(c.a, c.b)) if (l.lineDistance(end) < 20 * mm) { val t = (end - l.a).dot(u); if (t > 40 * mm && t < l.length - 40 * mm) cuts.add(t) } }
            cuts.sort(); if (cuts.size > 2) for (k in 0 until cuts.size - 1) if (cuts[k + 1] - cuts[k] > 330 * mm && cuts[k + 1] - cuts[k] < 2600 * mm) work.add(Segment(l.a + u * cuts[k], l.a + u * cuts[k + 1]) to i) }
        for ((k, item) in work.withIndex()) {
            val (raw, i) = item; val length = raw.length; if (length <= 330 * mm || length >= 2600 * mm) continue
            val s = if (raw.b.x - raw.a.x > 1e-6 * length || (abs(raw.b.x - raw.a.x) <= 1e-6 * length && raw.b.y > raw.a.y)) raw else raw.reversed(); val u = s.direction; val n = u.perpendicular
            var offset = 1e18; var j = -1
            for (c in index.query(s.midpoint, 95 * mm)) { if (c == i || c in used) continue
                val t = lines[c]
                if (traced && t.length > length + max(45 * mm, 0.05 * length) && t.length < 9000 * mm && Angle.betweenLines(t.angle, s.angle) < deg(2.5)) {
                    val o = (s.midpoint - t.a).cross(t.direction) * (if (u.dot(t.direction) >= 0) 1 else -1); val e1 = (s.a - t.a).dot(t.direction); val e2 = (s.b - t.a).dot(t.direction)
                    if (abs(o) > 14 * mm && abs(o) < 75 * mm && min(e1, e2) > -40 * mm && max(e1, e2) < t.length + 40 * mm && abs(o) < abs(offset)) { offset = o; j = c }
                    continue
                }
                if (abs(t.length - length) >= max(45 * mm, 0.05 * length) || Angle.betweenLines(t.angle, s.angle) >= deg(1.5)) continue
                val o = (t.midpoint - s.midpoint).dot(n); if (o > 8 * mm && o < 90 * mm && abs((t.midpoint - s.midpoint).dot(u)) < 30 * mm && o < abs(offset)) { offset = o; j = c } }
            if (j < 0) continue
            val wide = abs(offset); val caps = ArrayList<Int>(); var closed = 0; var walls = 0
            for (end in listOf(s.a, s.b)) { val mid = end + n * (offset / 2)
                val cap = index.query(mid, 14 * mm).firstOrNull { val c = lines[it]; c.length > 0.7 * wide && c.length < 1.5 * wide && Angle.betweenLines(c.angle, n.angle) < deg(12.0) && c.midpoint.distance(mid) < 16 * mm }
                if (cap != null) { caps.add(cap); closed += 1 } else if (traced && jamb(mid, setOf(i, j)) > 0.5) { closed += 1
                    if (index.query(mid, 22 * mm).any { val c = lines[it]; c.length > 1.9 * wide && c.length < 500 * mm && Angle.betweenLines(c.angle, n.angle) < deg(8.0) && c.distance(mid) < 22 * mm }) walls += 1 } }
            // Glass runs from wall to wall. A leaf has an end of its own.
            if (walls == 2) continue
            val axis = Segment(s.a + n * (offset / 2), s.b + n * (offset / 2)); val cut = k >= whole
            if (cut && out.any { o -> val t1 = (o.axis.a - s.a).dot(u); val t2 = (o.axis.b - s.a).dot(u); Angle.betweenLines(o.axis.angle, axis.angle) < deg(3.0) && abs((o.axis.midpoint - axis.midpoint).dot(n)) < 14 * mm && min(t1, t2) < length - 60 * mm && max(t1, t2) > 60 * mm }) continue
            out.add(Panel(axis, wide, (if (cut) listOf(j) else listOf(i, j)) + caps, closed))
        }
        return out
    }

    private fun slidingDoors(used: Set<Int>): List<Door> {
        val found = panels(used); if (found.size < 2) return emptyList()
        val parent = IntArray(found.size) { it }; fun root(i: Int): Int { var r = i; while (parent[r] != r) r = parent[r]; return r }
        for (i in found.indices) for (j in i + 1 until found.size) { val p = found[i].axis; val q = found[j].axis; val u = p.direction
            if (Angle.betweenLines(p.angle, q.angle) >= deg(1.5)) continue
            val aside = abs((q.midpoint - p.midpoint).dot(u.perpendicular)); if (aside >= 130 * mm) continue
            val t1 = (q.a - p.a).dot(u); val t2 = (q.b - p.a).dot(u); val gap = max(min(t1, t2) - p.length, -max(t1, t2)); val short = min(p.length, q.length)
            if (gap < (if (traced && aside > 25 * mm) max(140 * mm, 0.28 * short) else 140 * mm) && gap > -0.45 * short) parent[root(j)] = root(i) }
        val doors = ArrayList<Door>()
        for (members in found.indices.groupBy(::root).values) { if (members.size !in 2..8) continue
            val first = found[members[0]].axis; val u = first.direction; val n = u.perpendicular
            val spans = members.map { m -> listOf(found[m].axis.a, found[m].axis.b).map { (it - first.a).dot(u) }.sorted() }; val tracks = members.map { (found[it].axis.midpoint - first.a).dot(n) }; val lengths = members.map { found[it].axis.length }
            // The leaves of a door follow one another. Panes that stand side by side are a window with a bar across it.
            if (spans.indices.any { i -> spans.indices.any { j -> j > i && min(spans[i][1], spans[j][1]) - max(spans[i][0], spans[j][0]) > 0.55 * min(spans[i][1] - spans[i][0], spans[j][1] - spans[j][0]) } }) continue
            val mid = (tracks.min() + tracks.max()) / 2; val o = Segment(first.a + u * spans.minOf { it[0] } + n * mid, first.a + u * spans.maxOf { it[1] } + n * mid); if (o.length <= 700 * mm || o.length >= 8000 * mm) continue
            val staggered = tracks.max() - tracks.min() > 12 * mm
            if (staggered) { val order = members.indices.sortedBy { spans[it][0] + spans[it][1] }; val steps = (0 until order.size - 1).count { abs(tracks[order[it]] - tracks[order[it + 1]]) > 10 * mm }; if (steps < (members.size - 1) * 0.5 || lengths.min() <= 0.6 * lengths.max()) continue }
            else if (members.size != 2 || lengths.max() >= 1300 * mm || members.any { found[it].closed == 0 } || lengths.min() <= 0.95 * lengths.max() || o.length - lengths.sum() <= 8 * mm) continue
            val own = HashSet(members.flatMap { found[it].lines }); val reach = (tracks.max() - tracks.min()) / 2 + 110 * mm; val plain = own.size
            for (j in index.query(boxOf(o).inset(-reach))) { val s = lines[j]; if (j in own || j in used || s.length >= 0.5 * o.length || Angle.betweenLines(s.angle, u.angle) >= deg(35.0)) continue
                if (listOf(s.a, s.b).all { val t = (it - o.a).dot(u); t > 0.02 * o.length && t < 0.98 * o.length && abs((it - o.a).dot(n)) < reach }) own.add(j) }
            own += sills(o.a, o.b)
            val jambs = (jamb(o.a, own) + jamb(o.b, own)) / 2; val left = wall(o.a, u * -1.0, own); val right = wall(o.b, u, own)
            if (min(left, right) < 0.4 && isCupboard(o, n)) continue
            val closed = members.sumOf { found[it].closed } / (2.0 * members.size); if (closed < 0.5) continue
            val sure = min(0.97, 0.12 + 0.4 * closed + 0.18 * jambs + 0.24 * (left + right) / 2 + if (own.size > plain) 0.1 else 0.0)
            doors.add(Door(if (staggered) Kind.SLIDING else Kind.LIFT, members.map { found[it].axis }.map { Leaf(it.a, it.b, it.b) }, o, sure, listOf(Evidence(if (staggered) "${members.size} thin panels that slide past each other" else "Two panels that meet end to end", true), Evidence(if (jambs > 0.6) "Jambs on both sides" else "A jamb is missing", jambs > 0.6), Evidence(if (left + right > 1) "Sits in line with a wall" else "No wall in line with it", left + right > 1))))
        }
        return doors
    }

    /** Fronts of a wardrobe slide too. Behind them is a back as long as they are, at the depth of a cupboard. */
    private fun isCupboard(o: Segment, n: Point): Boolean { val u = o.direction
        return index.query(boxOf(o).inset(-780 * mm)).any { i -> val l = lines[i]; val away = (l.midpoint - o.midpoint).dot(n)
            abs(away) > 350 * mm && abs(away) < 750 * mm && abs(l.length - o.length) < 0.12 * o.length + 60 * mm && Angle.betweenLines(l.angle, u.angle) < deg(2.0) && abs((l.midpoint - o.midpoint).dot(u)) < 0.08 * o.length + 40 * mm &&
                listOf(l.a, l.b).any { end -> index.query(end, 20 * mm).any { j -> val s = lines[j]; Angle.betweenLines(s.angle, n.angle) < deg(3.0) && s.length > 0.6 * abs(away) && s.length < 1.6 * abs(away) } } } }
}
