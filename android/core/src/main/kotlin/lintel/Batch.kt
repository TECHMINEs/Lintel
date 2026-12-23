package lintel

import kotlin.math.*

/**
 * Doors that ought to look alike, to be looked over together. Side by side and turned the same way up, the one that is hung the other way,
 * or is no door at all, stands out among a dozen that are right.
 */
data class Batch(val tag: String, val kind: Kind, val width: Double, val height: Double, val hand: Closing?, /** Finds that might not be doors. They come first. */ val isDoubtful: Boolean, /** The least certain first. */ val doors: List<Int>)

/** Every door nobody has checked yet, a dozen or so to a page. Small groups share a page. */
fun Project.pages(most: Int = 12): List<List<Batch>> {
    val todo = openings.filter { (it.isOrdered && it.review != Review.ACCEPTED) || it.isUnsure }
    val groups = todo.groupBy { o -> if (o.isUnsure) listOf("?", o.door.kind) else listOf(o.tag, o.door.kind, o.widthBy(rules).roundToInt(), o.heightBy(rules).roundToInt(), o.hand) }.values.map { g ->
        val o = g[0]; Batch(if (o.isUnsure) "" else o.tag, o.door.kind, o.widthBy(rules), o.heightBy(rules), if (o.isUnsure) null else o.hand, o.isUnsure, g.sortedBy { it.read.confidence }.map { it.id })
    }.sortedWith(compareBy({ !it.isDoubtful }, { it.tag.isNotEmpty() }, { it.tag }, { -it.width }))
    val out = ArrayList<MutableList<Batch>>()
    for (g in groups) { val n = ceil(g.doors.size / most.toDouble()).toInt()
        for (i in 0 until n) { val b = g.copy(doors = g.doors.subList(g.doors.size * i / n, g.doors.size * (i + 1) / n)); val last = out.lastOrNull()
            if (last != null && !last[0].isDoubtful && !b.isDoubtful && last.sumOf { it.doors.size } + b.doors.size <= most) last.add(b) else out.add(mutableListOf(b)) } }
    return out
}
