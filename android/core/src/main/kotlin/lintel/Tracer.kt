package lintel

import kotlin.math.*

/** A picture in greys, 0 for black, row by row from the top. */
class Grey(val width: Int, val height: Int, val pixels: ByteArray) {
    /** Half the size. It leans towards the darkest of each four pixels, so that thin lines stay in sight. */
    fun half(): Grey {
        val w = max(1, width / 2); val h = max(1, height / 2); val out = ByteArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            val i = min(2 * y, height - 1) * width + min(2 * x, width - 1); val right = if (2 * x + 1 < width) 1 else 0; val down = if (2 * y + 1 < height) width else 0
            val a = pixels[i].toInt() and 255; val b = pixels[i + right].toInt() and 255; val c = pixels[i + down].toInt() and 255; val d = pixels[i + right + down].toInt() and 255
            out[y * w + x] = ((min(min(a, b), min(c, d)) * 6 + a + b + c + d) / 10).toByte()
        }
        return Grey(w, h, out)
    }

    /** The picture at [k] times its size. Each new pixel is the average of what it covers, or lies between its neighbours. */
    fun scaled(k: Double): Grey {
        if (k == 1.0) return this
        val w = max(1, (width * k).toInt()); val h = max(1, (height * k).toInt()); val out = ByteArray(w * h)
        if (k < 1) {
            for (y in 0 until h) { val y0 = (y / k).toInt(); val y1 = max(y0 + 1, min(height, ((y + 1) / k).toInt()))
                for (x in 0 until w) { val x0 = (x / k).toInt(); val x1 = max(x0 + 1, min(width, ((x + 1) / k).toInt())); var sum = 0
                    for (v in y0 until y1) for (u in x0 until x1) sum += pixels[v * width + u].toInt() and 255
                    out[y * w + x] = (sum / ((y1 - y0) * (x1 - x0))).toByte() } }
        } else {
            for (y in 0 until h) { val fy = ((y + 0.5) / k - 0.5).coerceIn(0.0, height - 1.0); val y0 = fy.toInt(); val y1 = min(height - 1, y0 + 1); val b = fy - y0
                for (x in 0 until w) { val fx = ((x + 0.5) / k - 0.5).coerceIn(0.0, width - 1.0); val x0 = fx.toInt(); val x1 = min(width - 1, x0 + 1); val a = fx - x0
                    fun p(u: Int, v: Int) = (pixels[v * width + u].toInt() and 255).toDouble()
                    out[y * w + x] = ((p(x0, y0) * (1 - a) + p(x1, y0) * a) * (1 - b) + (p(x0, y1) * (1 - a) + p(x1, y1) * a) * b).roundToInt().toByte() } }
        }
        return Grey(w, h, out)
    }
}

class Traced(val lines: List<Segment>, val arcs: List<Arc>, /** Picture pixels to one pixel that was traced. */ val scale: Double,
             /** The same picture with lines that nearly touch taken as one. A leaf drawn as two fine lines may only show here. */ val bold: Traced? = null)

/**
 * Turns a scanned plan back into lines and arcs, so that the door finder can read it.
 *
 * Four steps: decide which pixels are ink, thin every stroke to one pixel, follow the strokes from junction to junction, then
 * replace each path with the straight lines and circles it was drawn from. It does what the iPhone app's tracer does.
 */
class Tracer private constructor(private val w: Int, private val h: Int, private val ink: ByteArray, private val scale: Double, /** The widest gap that is narrower than the pen, in pixels. */ private val slit: Int) {
    /** Traces the picture, and once more with the slits closed when there are enough of them to matter. */
    fun trace(): Traced { val first = follow(); return Traced(first.lines, first.arcs, first.scale, bolder()?.follow()) }

    private fun bolder(): Tracer? {
        val s = ink.copyOf(); val filled = closeSlits(s, w, h, slit)
        return if (filled * 400L > ink.count { it == ONE }) Tracer(w, h, s, scale, slit) else null
    }

    private fun follow(): Traced {
        val s = ink.copyOf(); thin(s)
        // How wide the pen is. Where two lines cross, both are lost for about as far as that.
        val pen = min(12.0, ink.count { it == ONE }.toDouble() / max(1, s.count { it == ONE }))
        val straight = ArrayList<Segment>(); val seeds = ArrayList<List<Point>>()
        for (p in paths(s)) {
            val c = corners(p, 1.6)
            for (k in 0 until c.size - 1) straight.add(Segment(p[c[k]], p[c[k + 1]]))
            // Runs of short pieces that keep turning the same way are where an arc may be.
            var i = 0
            while (i < c.size - 2) {
                var j = i + 1; var way = 0.0
                while (j < c.size - 1) {
                    val t = Angle.wrap((p[c[j + 1]] - p[c[j]]).angle - (p[c[j]] - p[c[j - 1]]).angle)
                    if (abs(t) > Angle.radians(48.0) || t == 0.0 || (way != 0.0 && (t > 0) != (way > 0))) break
                    way = t; j += 1
                }
                val longest = (i until j).maxOf { c[it + 1] - c[it] }
                if (j > i + 1 && c[j] - c[i] >= 14 && longest < 0.72 * (c[j] - c[i])) seeds.add(p.subList(c[i], c[j] + 1))
                i = max(j, i + 1)
            }
        }
        val whole = mend(straight, pen); val arcs = settle(arcs(seeds, whole, s, pen), whole)
        // Drop the straight pieces that an arc already explains.
        val index = SpatialIndex(arcs.map { it.box.inset(-3.0) })
        val rest = straight.filter { l -> index.query(l.midpoint, 1.0).none { k ->
            val a = arcs[k]
            l.length < a.radius * 0.75 && l.length * l.length < 8 * a.radius * 2.4 && listOf(l.a, l.midpoint, l.b).all { q ->
                val t = Angle.wrap((q - a.center).angle - a.start)
                abs(q.distance(a.center) - a.radius) < 2.6 && (if (t >= -0.03) t else t + 2 * PI) < a.sweep + 0.03
            }
        } }
        val half = Point(0.5, 0.5)
        return Traced(mend(rest, pen).map { Segment((it.a + half) * scale, (it.b + half) * scale) }, arcs.map { Arc((it.center + half) * scale, it.radius * scale, it.start, it.sweep) }, scale)
    }

    // Thinning (Zhang and Suen, 1984, as corrected by Lü and Wang, 1986)

    private fun thin(p: ByteArray) {
        val ring = intArrayOf(-w, -w + 1, 1, w + 1, w, w - 1, -1, -w - 1)
        var live = p.indices.filter { p[it] == ONE }.toIntArray(); var changed = true
        while (changed) {
            changed = false
            for (pass in 0..1) {
                val go = MAY_GO[pass]; val drop = ArrayList<Int>()
                for (i in live) { var around = 0; for (k in 0..7) around = around or (p[i + ring[k]].toInt() shl k); if (go[around]) drop.add(i) }
                if (drop.isNotEmpty()) { for (i in drop) p[i] = 0; changed = true; live = live.filter { p[it] == ONE }.toIntArray() }
            }
        }
    }

    /** Paths between junctions and ends, with y pointing up. */
    private fun paths(s: ByteArray): List<List<Point>> {
        val around = intArrayOf(1, -1, w, -w, w + 1, w - 1, -w + 1, -w - 1); val ring = intArrayOf(-w, -w + 1, 1, w + 1, w, w - 1, -1, -w - 1)
        val on = s.indices.filter { s[it] == ONE }; val degree = ByteArray(s.size)
        for (i in on) { var turns = 0; for (k in 0..7) if (s[i + ring[k]].toInt() == 0 && s[i + ring[(k + 1) % 8]] == ONE) turns += 1; degree[i] = turns.toByte() }
        val seen = BooleanArray(s.size); val out = ArrayList<List<Point>>(); val two = 2.toByte()
        fun place(i: Int) = Point((i % w).toDouble(), (h - 1 - i / w).toDouble())
        fun follow(start: Int, first: Int) {
            val path = arrayListOf(start, first); var prev = start; var cur = first
            while (degree[cur] == two && !seen[cur]) {
                seen[cur] = true
                val next = around.map { cur + it }.firstOrNull { n -> s[n] == ONE && n != prev && !seen[n] && n !in path.takeLast(3) } ?: break
                path.add(next); prev = cur; cur = next
            }
            if (path.size >= 4) out.add(path.map(::place))
        }
        for (i in on) if (degree[i] != two) for (d in around) { val n = i + d; if (s[n] == ONE && !seen[n] && (degree[n] == two || n > i)) follow(i, n) }
        for (i in on) if (degree[i] == two && !seen[i]) { seen[i] = true; around.map { i + it }.firstOrNull { s[it] == ONE && !seen[it] }?.let { follow(i, it) } }
        return out
    }

    /** Splits a path into straight pieces, each within [slack] pixels of the ink. */
    private fun corners(p: List<Point>, slack: Double): List<Int> {
        val keep = arrayListOf(0, p.size - 1); val stack = arrayListOf(0 to p.size - 1)
        while (stack.isNotEmpty()) {
            val (a, b) = stack.removeAt(stack.size - 1)
            if (b - a <= 1) continue
            val s = Segment(p[a], p[b]); var worst = slack; var at = -1
            for (i in a + 1 until b) { val d = if (s.length > 0) s.distance(p[i]) else p[i].distance(p[a]); if (d > worst) { worst = d; at = i } }
            if (at > 0) { keep.add(at); stack.add(a to at); stack.add(at to b) }
        }
        return keep.sorted()
    }

    // Lines and arcs

    private fun arcs(seeds: List<List<Point>>, leaves: List<Segment>, s: ByteArray, pen: Double): List<Arc> {
        fun isInk(q: Point, reach: Int = 1): Boolean {
            val x = q.x.roundToInt(); val y = h - 1 - q.y.roundToInt()
            if (x <= reach || y <= reach || x >= w - reach - 1 || y >= h - reach - 1) return false
            for (dy in -reach..reach) for (dx in -reach..reach) if (s[(y + dy) * w + x + dx] == ONE) return true
            return false
        }
        val out = ArrayList<Arc>(); val odds = ArrayList<Double>()
        fun same(o: Arc, a: Arc) = o.center.distance(a.center) < max(3.0, 0.08 * a.radius) && abs(o.radius - a.radius) < max(2.5, 0.07 * a.radius) && abs(Angle.wrap(o.start + o.sweep / 2 - a.start - a.sweep / 2)) < (o.sweep + a.sweep) / 2
        fun sharesInk(a: Arc, b: Arc): Boolean {
            if (abs(ln(a.radius / b.radius)) >= 0.3 || a.center.distance(b.center) >= 0.3 * a.radius) return false
            val short = if (a.sweep < b.sweep) a else b; val long = if (a.sweep < b.sweep) b else a
            return listOf(0.2, 0.4, 0.6, 0.8).all { t -> val p = short.at(t); val at = Angle.wrap((p - long.center).angle - long.start); abs(p.distance(long.center) - long.radius) < 3 && (if (at >= -0.1) at else at + 2 * PI) < long.sweep + 0.1 }
        }
        // A leaf's tip sweeps a circle round its hinge. If ink follows that circle, this is a swing, however many lines cross it.
        for (l in leaves) {
            if (l.length <= 22 || l.length >= max(w, h) / 5.0) continue
            val shorts = listOf(0.0, max(1.5, pen / 2), max(3.0, pen))
            fun toCorner(p: Point, u: Point): List<Double> {
                val most = max(6.0, 0.16 * l.length); var on = 0.0
                while (on < most) { val q = p + u * (on + 1); val x = q.x.roundToInt(); val y = h - 1 - q.y.roundToInt(); if (x <= 0 || y <= 0 || x >= w || y >= h || ink[y * w + x] != ONE) break; on += 1 }
                return if (on < most && on - pen / 2 > shorts[2] + 1) listOf(on - pen / 2, on) else emptyList()
            }
            val tips = (shorts + toCorner(l.b, l.direction)).map { l.a to l.b + l.direction * it } + (shorts + toCorner(l.a, l.direction * -1.0)).map { l.b to l.a - l.direction * it }
            for ((end, tip) in tips) for (way in listOf(1.0, -1.0)) {
                val at = (tip - end).angle; var bestSweep = 0.0; var bestRadius = 0.0
                var r = l.length * 0.72 - 1
                while (r <= l.length * 1.15 + 3) {
                    val hinge = tip - Point.polar(r, at)
                    if (QUICK.count { isInk(hinge + Point.polar(r, at + way * it)) } >= 2) {
                        val step = 0.9 / r; val gap = max(3 / r, Angle.radians(2.5)); var a = Angle.radians(6.0); var last = a; var hits = 0; var tried = 0
                        while (a < Angle.radians(100.0) && a - last <= gap) { tried += 1; if (isInk(hinge + Point.polar(r, at + way * a), if (a > 0.7) 2 else 1)) { last = a; hits += 1 }; a += step }
                        if (last > bestSweep + 0.02 && hits > 0.9 * tried) { bestSweep = last; bestRadius = r }
                    }
                    r += 1
                }
                if (bestSweep <= Angle.radians(24.0)) continue
                val hinge = tip - Point.polar(bestRadius, at)
                if (bestSweep < Angle.radians(84.0)) { var hits = 0; var tried = 0; var a = bestSweep; while (a <= PI / 2) { tried += 1; if (isInk(hinge + Point.polar(bestRadius, at + way * a), 2)) hits += 1; a += 1 / bestRadius }; if (hits > 0.7 * tried) bestSweep = PI / 2 }
                // Ink on the circle but not beside it. In dense hatching there is ink everywhere, which proves nothing.
                var beside = 0; var tried = 0; var b = 0.12
                while (b <= bestSweep) { for (d in listOf(-5.0, 5.0)) { tried += 1; if (isInk(hinge + Point.polar(bestRadius + d, at + way * b))) beside += 1 }; b += 2.5 / bestRadius }
                if (beside >= 0.42 * tried) continue
                val arc = Arc(hinge, bestRadius, if (way > 0) at else at - bestSweep, bestSweep); val pts = ArrayList<Point>(); var t = 0.08
                while (t <= 0.96) {
                    val q = arc.at(t); val x = q.x.roundToInt(); val y = h - 1 - q.y.roundToInt(); var near = 2.3; var hit: Point? = null
                    for (dy in -2..2) for (dx in -2..2) if (x + dx > 0 && y + dy > 0 && x + dx < w && y + dy < h && s[(y + dy) * w + x + dx] == ONE) { val p = Point((x + dx).toDouble(), (h - 1 - y - dy).toDouble()); val e = p.distance(q); if (e < near) { near = e; hit = p } }
                    hit?.let { pts.add(it) }; t += 1 / (bestRadius * bestSweep)
                }
                val fit = fit(pts, bestSweep, bestRadius, hinge, tip, end, l, ::isInk) ?: continue
                val from = (tip - fit.first).angle; var a = Angle.radians(5.0); var last = a
                while (a < Angle.radians(97.0) && a - last <= max(4 / fit.second, Angle.radians(3.0))) { if (isInk(fit.first + Point.polar(fit.second, from + way * a), if (a > 0.7) 2 else 1)) last = a; a += 0.9 / fit.second }
                val turn = max(last, bestSweep); val found = Arc(fit.first, fit.second, if (way > 0) from else from - turn, turn); val odd = abs(ln(found.radius / l.length))
                if (out.any { same(it, found) }) continue
                val k = out.indexOfFirst { sharesInk(it, found) }
                if (k >= 0) { if (odd < odds[k] - 0.01) { out[k] = found; odds[k] = odd } } else { out.add(found); odds.add(odd) }
            }
        }
        // What no leaf explains: each curved piece, grown round its circle a little at a time.
        fun covered(p: Point) = out.any { o -> val t = Angle.wrap((p - o.center).angle - o.start); abs(p.distance(o.center) - o.radius) < 2.6 && (if (t >= -0.08) t else t + 2 * PI) < o.sweep + 0.08 }
        for (seed in seeds.sortedByDescending { it.size }) {
            if (covered(seed[seed.size / 4]) && covered(seed[seed.size / 2]) && covered(seed[seed.size * 3 / 4])) continue
            var fit = Arc.fit(seed) ?: continue
            if (fit.radius <= 9 || fit.radius >= max(w, h) / 3.0 || fit.worst >= max(1.7, 0.02 * fit.radius)) continue
            var arc = Arc.through(seed.first(), seed[seed.size / 2], seed.last(), fit.center, fit.radius)
            if (abs(arc.sweep) <= Angle.radians(13.0)) continue
            for (n in 0 until 6) {
                val before = abs(arc.sweep); val r = fit.radius; val step = 0.8 / r; val gap = max(3.5 / r, Angle.radians(3.0)); val c = fit.center
                fun reach(from: Double, way: Double): Double { var a = from; var last = from; while (abs(a - from) < min(2 * PI, before * 0.95 + 0.1) && abs(a - last) <= gap) { a += way * step; if (isInk(c + Point.polar(r, a))) last = a }; return last }
                val mid = arc.start + arc.sweep / 2; val hi = reach(mid, 1.0); val lo = reach(mid, -1.0); val pts = ArrayList<Point>(); var a = lo
                while (a <= hi) {
                    for (d in listOf(0.0, -0.7, 0.7, -1.4, 1.4)) { val q = c + Point.polar(r + d, a); val x = q.x.roundToInt(); val y = h - 1 - q.y.roundToInt(); if (x > 0 && y > 0 && x < w - 1 && y < h - 1 && s[y * w + x] == ONE) { pts.add(Point(x.toDouble(), (h - 1 - y).toDouble())); break } }
                    a += 1 / r
                }
                val better = if (pts.size > 8) Arc.fit(pts) else null
                if (better == null || abs(better.radius - r) >= 0.2 * r) break
                fit = better; arc = Arc(fit.center, fit.radius, lo, min(hi - lo, 2 * PI))
                if (arc.sweep < before * 1.03) break
            }
            if (arc.sweep < 0) arc = Arc(arc.center, arc.radius, arc.end, -arc.sweep)
            if (out.none { same(it, arc) } && arc.sweep > Angle.radians(13.0)) out.add(arc)
        }
        return out
    }

    private fun fit(pts: List<Point>, sweep: Double, radius: Double, hinge: Point, tip: Point, end: Point, l: Segment, isInk: (Point, Int) -> Boolean): Pair<Point, Double>? {
        if (sweep >= Angle.radians(80.0)) {
            val free = steadyCircle(pts) ?: return null
            return if (free.center.distance(hinge) < 0.1 * radius + 2 && abs(free.radius - radius) < 0.08 * radius + 2 && free.worst < 2.6) free.center to free.radius else null
        }
        // A short swing says little about where its centre is. The leaf does say, because the hinge is where its ink stops.
        if (pts.isEmpty()) return null
        val u = (tip - end).unit; var on = 0.0
        while (on < 9 && (isInk(end - u * (on + 1), 0) || isInk(end - u * (on + 2), 0))) on += 1
        val at = if (on < 9) end - u * on else end; val away = pts.map { it.distance(at) }.sorted(); val mean = away[away.size / 2]; val off = away.map { abs(it - mean) }.sorted()
        if (mean > 0.9 * l.length && mean < 1.2 * l.length + 3 && off[off.size * 9 / 10] < 1.6 && off.last() < 4) return at to mean
        fun error(r: Double): Double { val c = tip - u * r; return sqrt(pts.sumOf { val e = it.distance(c) - r; e * e } / pts.size) }
        val sizes = generateSequence(l.length * 0.72) { it + 1 }.takeWhile { it <= l.length * 1.15 + 3 }.toList() + l.length; val errors = sizes.map(::error); val least = errors.min()
        if (least >= 0.75) return null
        val r = sizes.indices.filter { errors[it] < least + 0.3 }.minByOrNull { abs(sizes[it] - l.length) }?.let { sizes[it] } ?: return null
        return if (pts.all { abs(it.distance(tip - u * r) - r) < 2.2 }) (tip - u * r) to r else null
    }

    private fun steadyCircle(pts: List<Point>): Arc.Fit? {
        var fit = Arc.fit(pts) ?: return null; var kept = pts
        for (limit in listOf(2.4, 1.6)) if (fit.worst > limit) { val f = fit; kept = kept.filter { abs(it.distance(f.center) - f.radius) < limit }; if (kept.size <= 0.75 * pts.size) return null; fit = Arc.fit(kept) ?: return null }
        return fit
    }

    /** Puts the ends of each arc back where they belong: at its leaf, at the wall it shuts against, or where another leaf meets it. */
    private fun settle(arcs: List<Arc>, lines: List<Segment>): List<Arc> {
        val index = SpatialIndex(lines.map(::boxOf)); val quarter = PI / 2
        return arcs.map { arc ->
            if (arc.sweep <= Angle.radians(22.0) || arc.sweep >= Angle.radians(125.0)) return@map arc
            val e = doubleArrayOf(arc.start, arc.start + arc.sweep); val fixed = booleanArrayOf(false, false)
            for (n in 0..1) {
                val a = e[n]; var best = Angle.radians(15.0)
                for (i in index.query(arc.center + Point.polar(arc.radius, a), arc.radius * 0.28 + 4)) {
                    val l = lines[i]
                    if (l.length <= 0.55 * arc.radius || l.lineDistance(arc.center) >= 0.07 * arc.radius + 2) continue
                    for ((far, near) in listOf(l.a to l.b, l.b to l.a)) {
                        if (near.distance(arc.center) >= 0.5 * arc.radius) continue
                        val off = Angle.wrap((far - arc.center).angle - a); val short = arc.radius - far.distance(arc.center)
                        if (!(abs(short) < 0.05 * arc.radius + 3 || (short > 0 && short < 0.14 * arc.radius && abs(off) < Angle.radians(3.0)))) continue
                        if (abs(off) < abs(best)) { best = off; fixed[n] = true; e[n] = a + off }
                    }
                }
            }
            for (n in 0..1) if (!fixed[n] && fixed[1 - n]) {
                val a = e[n]; val near = 0.2 * arc.radius + 8
                fun turn(l: Segment): Double { val t = Angle.wrap(l.angle - a); return if (t > quarter) t - PI else if (t < -quarter) t + PI else t }
                fun sides(p: Point) = index.query(p, near).map { lines[it] }.filter { it.length > 9 && it.distance(p) < near && abs(turn(it)) < Angle.radians(18.0) }
                val atHinge = sides(arc.center)
                val wall = sides(arc.center + Point.polar(arc.radius, a)).filter { l -> val t = turn(l) * (if (n == 0) 1 else -1); t > Angle.radians(1.5) && t < Angle.radians(17.0) && atHinge.any { abs(turn(it) - turn(l)) < Angle.radians(3.0) } }.maxByOrNull { it.length } ?: continue
                val to = a + turn(wall)
                if ((if (n == 0) e[1] - to else to - e[0]) > Angle.radians(22.0)) { e[n] = to; fixed[n] = true }
            }
            for (n in 0..1) if (!fixed[n] && fixed[1 - n]) {
                val way = if (n == 0) -1.0 else 1.0
                for (o in arcs) {
                    val d = o.center.distance(arc.center)
                    if (o.radius >= 1.05 * arc.radius || o.sweep <= Angle.radians(22.0) || d <= 1.2 * arc.radius || abs(d - o.radius - arc.radius) >= 0.04 * arc.radius + 2) continue
                    val meet = Angle.wrap((o.center - arc.center).angle - e[n]) * way
                    if (meet <= Angle.radians(2.0) || meet >= Angle.radians(24.0) || listOf(o.start, o.start + o.sweep).none { abs(Angle.wrap((arc.center - o.center).angle - it)) < Angle.radians(12.0) }) continue
                    e[n] += way * meet; fixed[n] = true; break
                }
            }
            if (abs(e[1] - e[0] - quarter) < Angle.radians(13.0)) {
                if (fixed[0] && !fixed[1]) e[1] = e[0] + quarter else if (fixed[1] && !fixed[0]) e[0] = e[1] - quarter
                else if (!fixed[0]) { val mid = (e[0] + e[1]) / 2; e[0] = mid - quarter / 2; e[1] = mid + quarter / 2 }
            }
            Arc(arc.center, arc.radius, e[0], max(0.05, e[1] - e[0]))
        }
    }

    /** Joins pieces of one straight line that were cut where something crossed it. A wider gap is only bridged over unbroken ink. */
    private fun mend(input: List<Segment>, pen: Double): List<Segment> {
        val most = max(5.0, 5 * pen); val aside = 1.8
        fun unbroken(a: Point, b: Point): Boolean { val n = max(2, (a.distance(b) * 2).toInt()); return (0..n).all { val q = a + (b - a) * (it.toDouble() / n); val x = q.x.roundToInt(); val y = h - 1 - q.y.roundToInt(); x in 0 until w && y in 0 until h && ink[y * w + x] == ONE } }
        val lines = input.filter { it.length >= 2.5 }.sortedByDescending { it.length }.toMutableList(); val index = SpatialIndex(lines.map { boxOf(it).inset(1 - most) }); val gone = BooleanArray(lines.size)
        for (i in lines.indices) {
            if (gone[i] || lines[i].length <= 7) continue
            var grew = true
            while (grew) {
                grew = false; val l = lines[i]; val u = l.direction
                search@ for (end in listOf(l.a, l.b)) for (j in index.query(end, most)) {
                    if (j == i || gone[j]) continue
                    val m = lines[j]
                    if (l.lineDistance(m.a) >= aside || l.lineDistance(m.b) >= aside || (m.length >= 7 && Angle.betweenLines(m.angle, l.angle) >= Angle.radians(4.0))) continue
                    val a = (m.a - l.a).dot(u); val b = (m.b - l.a).dot(u); val gap = max(min(a, b) - l.length, -max(a, b))
                    if (!(gap < 5 || (gap < most && m.length > gap && l.length > gap && unbroken(end, if (m.a.distance(end) < m.b.distance(end)) m.a else m.b)))) continue
                    lines[i] = Segment(l.a + u * min(0.0, min(a, b)), l.a + u * max(l.length, max(a, b))); gone[j] = true; grew = true
                    break@search
                }
            }
        }
        return lines.indices.filter { !gone[it] }.map { lines[it] }
    }

    companion object {
        private const val ONE: Byte = 1
        /** The longest side that is traced, and the most pixels. Phones have less memory than computers, so this is less than on a Mac. */
        private const val LONGEST = 8000
        private const val MOST = 24_000_000.0

        /**
         * Fills gaps in the ink that are narrower than the pen itself. A leaf drawn as two lines lies three pixels apart on an ordinary scan.
         * Grain bridges the gap here and there, and thinning then makes a chain of beads out of it, in which no leaf can be recognised.
         */
        private fun closeSlits(s: ByteArray, w: Int, h: Int, most: Int): Int {
            if (most <= 0) return 0
            val was = s.copyOf(); var filled = 0
            fun scan(lanes: Int, length: Int, lane: Int, step: Int) {
                for (y in 0 until lanes) { var last = -1
                    for (x in 0 until length) if (was[y * lane + x * step] == ONE) { if (last >= 0 && x - last > 1 && x - last - 1 <= most) for (g in last + 1 until x) { val i = y * lane + g * step; if (s[i] != ONE) { s[i] = ONE; filled++ } }; last = x } }
            }
            scan(h, w, w, 1); scan(w, h, 1, w)
            return filled
        }
        private val QUICK = doubleArrayOf(0.2, 0.32, 0.44)
        /** An end of a slanting line two pixels wide has two neighbours, so a pixel must have three before it may go. */
        private val MAY_GO = Array(2) { pass -> BooleanArray(256) { ring ->
            fun on(k: Int) = ring shr k and 1 == 1
            val inked = (0..7).count(::on); val turns = (0..7).count { !on(it) && on((it + 1) % 8) }
            if (inked !in 3..6 || turns != 1) false else if (pass == 0) !(on(0) && on(2) && on(4)) && !(on(2) && on(4) && on(6)) else !(on(0) && on(2) && on(6)) && !(on(0) && on(4) && on(6))
        } }

        fun of(picture: Grey): Tracer? {
            if (picture.width <= 40 || picture.height <= 40) return null
            val long = max(picture.width, picture.height).toDouble(); val most = min(LONGEST / long, sqrt(MOST / (picture.width.toDouble() * picture.height)))
            var g = picture.scaled(min(1.0, most)); var ink = look(g)
            // Everything works in pixels, and works when a thin line is two to five of them wide.
            val pen = pen(ink, g.width, g.height) ?: if (long < 2100) 1.0 else 3.0
            val k = if (pen < 1.9 || (pen < 2.5 && long < 1500)) 2.0 else if (pen > 5.5) 4 / pen else 1.0
            if (k != 1.0) { g = picture.scaled(min(min(1.0, most) * k, most)); ink = look(g) }
            return Tracer(g.width, g.height, ink, picture.width.toDouble() / g.width, (pen * k * 0.9).toInt())
        }

        private fun look(picture: Grey): ByteArray {
            var g = picture; var ink = threshold(g)
            for (n in 0..1) if (speckle(ink, g.width, g.height) > 0.03) { g = smoothed(g); ink = threshold(g) }
            return ink
        }

        /** Compares each pixel with the average around it, which copes with shadows and yellowed paper. */
        private fun threshold(g: Grey): ByteArray {
            val w = g.width; val h = g.height; val p = g.pixels; var total = 0L; for (b in p) total += b.toInt() and 255
            val flip = total / p.size < 110
            fun v(i: Int): Int { val x = p[i].toInt() and 255; return if (flip) 255 - x else x }
            // The sums may run over and wrap round. Their differences are right all the same, and take half the memory.
            val sum = IntArray((w + 1) * (h + 1))
            for (y in 0 until h) { var row = 0; for (x in 0 until w) { row += v(y * w + x); sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + row } }
            val r = max(12, max(w, h) / 90); val out = ByteArray(w * h)
            for (y in 1 until h - 1) { val y0 = max(0, y - r); val y1 = min(h, y + r + 1)
                for (x in 1 until w - 1) { val x0 = max(0, x - r); val x1 = min(w, x + r + 1); val s = sum[y1 * (w + 1) + x1] - sum[y0 * (w + 1) + x1] - sum[y1 * (w + 1) + x0] + sum[y0 * (w + 1) + x0]; val c = v(y * w + x)
                    if (c.toLong() * (y1 - y0) * (x1 - x0) * 100 < s * 88L && c < 215) out[y * w + x] = ONE } }
            return out
        }

        private fun speckle(s: ByteArray, w: Int, h: Int): Double {
            var alone = 0; var all = 0
            for (y in 1 until h - 1 step 2) for (x in 1 until w - 1) { val i = y * w + x; if (s[i] != ONE) continue; all += 1; val n = s[i - 1] + s[i + 1] + s[i - w] + s[i + w] + s[i - w - 1] + s[i - w + 1] + s[i + w - 1] + s[i + w + 1]; if (n <= 1) alone += 1 }
            return if (all > 200) alone.toDouble() / all else 0.0
        }

        private fun smoothed(g: Grey): Grey {
            val w = g.width; val h = g.height; val p = g.pixels; val out = p.copyOf(); fun v(i: Int) = p[i].toInt() and 255
            for (y in 1 until h - 1) for (x in 1 until w - 1) { val i = y * w + x; out[i] = ((4 * v(i) + 2 * (v(i - 1) + v(i + 1) + v(i - w) + v(i + w)) + v(i - w - 1) + v(i - w + 1) + v(i + w - 1) + v(i + w + 1) + 8) / 16).toByte() }
            return Grey(w, h, out)
        }

        /** How many pixels wide the thinner lines are, or null when too few run along or up the page to tell. */
        private fun pen(s: ByteArray, w: Int, h: Int): Double? {
            val widths = IntArray(41)
            fun scan(lanes: Int, length: Int, lane: Int, step: Int) {
                for (y in 2 until lanes - 2 step 4) { var x = 0
                    while (x < length) {
                        if (s[y * lane + x * step] != ONE) { x += 1; continue }
                        val from = x; while (x < length && s[y * lane + x * step] == ONE) x += 1
                        val wide = x - from; if (wide > 40) continue
                        val mid = (from + x) / 2; val need = max(14, 4 * wide); var on = 1; var up = y - 1; var down = y + 1
                        while (up >= 0 && on < need && s[up * lane + mid * step] == ONE) { on += 1; up -= 1 }
                        while (down < lanes && on < need && s[down * lane + mid * step] == ONE) { on += 1; down += 1 }
                        if (on >= need) widths[wide] += 1
                    } }
            }
            scan(h, w, w, 1); scan(w, h, 1, w)
            val all = widths.sum(); if (all <= 60) return null
            var left = all / 2.0; var total = 0.0
            for ((wide, n) in widths.withIndex()) { if (left <= 0) break; val take = min(left, n.toDouble()); total += take * wide; left -= take }
            return total / (all / 2.0)
        }
    }
}
