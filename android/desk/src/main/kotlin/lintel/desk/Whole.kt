package lintel.desk

import lintel.*
import java.io.File
import java.math.BigDecimal
import java.time.LocalDate

/**
 * `whole a.png --calibrate x1,y1,x2,y2,mm --out folder`: the whole job without a screen. Reads a picture, sets the scale, accepts what is sure,
 * saves it, opens it again, and writes every document from the reopened project.
 */
object Whole {
    @JvmStatic fun main(a: Array<String>) {
        val c = a[a.indexOf("--calibrate") + 1].split(",").map { it.toDouble() }; val out = File(a[a.indexOf("--out") + 1]).also { it.mkdirs() }; val g = grey(File(a[0]))
        val t = Tracer.of(g)!!.trace(); val k = c[4] / Point(c[0], c[1]).distance(Point(c[2], c[3])); val box = Box(0.0, 0.0, g.width.toDouble(), g.height.toDouble())
        println("guess from the doors: ${Project.guess(t)} mm per pixel; measured: $k")
        var p = Project(File(a[0]).nameWithoutExtension, a[0]).read(t, box, k, ScaleFrom.PERSON).copy(scaleChecked = true)
        println("${p.openings.size} doors, ${p.openings.count { it.isUnsure }} of them unsure, ${p.issues.size} things to settle: ${p.issues.joinToString("; ") { it.title }}")
        p = p.acceptAll().copy(rules = Rules(leafRate = Money.parse("420"), frameRate = Money.parse("160"), hingeRate = Money.parse("85"), confirmed = true), firm = "Example Doors", client = "Example Homes", gst = BigDecimal(18), gstConfirmed = true)
        val s = Store(File(out, "store")); s.save("one", p); val q = s.load("one")!!.first; check(p == q) { "The project came back different." }
        for (d in Document.entries) File(out, Papers.fileName(q, d)).also { it.writeBytes(Papers.make(q, d, LocalDate.of(2026, 12, 23))); println("${it.name}: ${it.length()} bytes") }
        println(q.order.lines.joinToString("\n") { "${it.name} ${it.kind.title} ${it.size} x${it.quantity} (${it.clockwise} cw, ${it.anticlockwise} acw) ${q.order.price(it)?.text()}" }); println("payable ${q.order.sum(q.discount, q.gst)!!.payable.text()}")
    }
}
