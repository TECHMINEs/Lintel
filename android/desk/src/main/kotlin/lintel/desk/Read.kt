package lintel.desk

import lintel.*
import java.io.File
import java.util.stream.IntStream
import javax.imageio.ImageIO

/** A picture from disk in greys. */
fun grey(f: File): Grey {
    val i = ImageIO.read(f); val w = i.width; val h = i.height; val row = IntArray(w); val out = ByteArray(w * h)
    val raster = i.raster; val plain = raster.numBands == 1
    for (y in 0 until h) { if (plain) raster.getSamples(0, y, w, 1, 0, row) else i.getRGB(0, y, w, 1, row, 0, w)
        for (x in 0 until w) { val c = row[x]; out[y * w + x] = (if (plain) c else ((c shr 16 and 255) * 30 + (c shr 8 and 255) * 59 + (c and 255) * 11) / 100).toByte() } }
    return Grey(w, h, out)
}

/**
 * `read a.png b.png --json --calibrate x1,y1,x2,y2,mm`: what the Android engine finds, in the form `Scripts/exam.py` reads, so that it
 * is marked on the same drawings and by the same examiner as the iPhone and Mac apps.
 */
fun main(a: Array<String>) {
    val files = a.filter { it.endsWith(".png") || it.endsWith(".jpg") }.drop(0); val c = a[a.indexOf("--calibrate") + 1].split(",").map { it.toDouble() }
    val k = c[4] / Point(c[0], c[1]).distance(Point(c[2], c[3])); val out = arrayOfNulls<String>(files.size)
    IntStream.range(0, files.size).parallel().forEach { n ->
        val g = grey(File(files[n])); val t = Tracer.of(g)!!.trace()
        val doors = Finder(Drawing(t.lines, t.arcs, Box(0.0, 0.0, g.width.toDouble(), g.height.toDouble()), true), k).doors()
        fun p(q: Point) = """{"x":${q.x},"y":${q.y}}"""
        out[n] = doors.joinToString(",", """{"sheets":[{"scale":{"millimetresPerUnit":$k,"isTrusted":true,"because":"told"},"doors":[""", "]}]}") { d ->
            val left = if (d.confidence < 0.75 || d.kind == Kind.LIFT) ""","leftOut":"doubtful"""" else ""
            """{"kind":"${d.kind.name.lowercase()}","opening":{"a":${p(d.opening.a)},"b":${p(d.opening.b)}},"leaves":[${d.leaves.joinToString(",") { """{"hinge":${p(it.hinge)},"latch":${p(it.latch)},"tip":${p(it.tip)}}""" }}],"measuredWidth":${d.opening.length * k},"confidence":${d.confidence}${d.hand?.let { h -> ""","hand":"${h.name.lowercase()}"""" } ?: ""}$left}"""
        }
    }
    println(if (out.size == 1) out[0] else out.joinToString(",", "[", "]"))
}
