package lintel

import java.io.File
import java.math.BigDecimal

/** Just enough JSON to keep a project in, so that the engine needs nothing from anybody else. */
object Json {
    fun write(v: Any?): String = StringBuilder().also { put(v, it) }.toString()
    private fun put(v: Any?, o: StringBuilder) { when (v) {
        null -> o.append("null")
        is String -> { o.append('"'); for (c in v) when { c == '"' -> o.append("\\\""); c == '\\' -> o.append("\\\\"); c == '\n' -> o.append("\\n"); c < ' ' -> o.append("\\u%04x".format(c.code)); else -> o.append(c) }; o.append('"') }
        is Double -> { require(v.isFinite()) { "A size isn't a number." }; o.append(if (v == Math.rint(v) && Math.abs(v) < 1e15 && !(v == 0.0 && 1 / v < 0)) v.toLong().toString() else v.toString()) }
        is Map<*, *> -> { o.append('{'); v.entries.filter { it.value != null }.forEachIndexed { i, (k, x) -> if (i > 0) o.append(','); put(k.toString(), o); o.append(':'); put(x, o) }; o.append('}') }
        is Iterable<*> -> { o.append('['); v.forEachIndexed { i, x -> if (i > 0) o.append(','); put(x, o) }; o.append(']') }
        else -> o.append(v.toString()) } }

    fun read(s: String): Any? = Reader(s).run { val v = value(0); space(); if (at != s.length) fail(); v }
    private class Reader(val s: String) {
        var at = 0
        fun fail(): Nothing = throw IllegalArgumentException("The file is damaged at character $at.")
        fun space() { while (at < s.length && s[at].isWhitespace()) at++ }
        fun value(deep: Int): Any? {
            if (deep > 40) fail(); space(); if (at >= s.length) fail()
            return when (s[at]) {
                '{' -> { at++; val m = LinkedHashMap<String, Any?>(); space(); if (s.getOrNull(at) == '}') { at++; return m }
                    while (true) { space(); val k = text(); space(); if (s.getOrNull(at) != ':') fail(); at++; m[k] = value(deep + 1); space(); when (s.getOrNull(at++)) { ',' -> continue; '}' -> return m; else -> fail() } }; @Suppress("UNREACHABLE_CODE") m }
                '[' -> { at++; val l = ArrayList<Any?>(); space(); if (s.getOrNull(at) == ']') { at++; return l }
                    while (true) { l.add(value(deep + 1)); space(); when (s.getOrNull(at++)) { ',' -> continue; ']' -> return l; else -> fail() } }; @Suppress("UNREACHABLE_CODE") l }
                '"' -> text()
                else -> { val m = Regex("""-?\d+(\.\d+)?([eE][+-]?\d+)?|true|false|null""").matchAt(s, at) ?: fail(); at += m.value.length; when (m.value) { "true" -> true; "false" -> false; "null" -> null; else -> m.value.toDouble() } }
            }
        }
        fun text(): String {
            if (s.getOrNull(at) != '"') fail(); at++; val o = StringBuilder()
            while (true) { val c = s.getOrNull(at++) ?: fail(); if (c == '"') return o.toString()
                if (c != '\\') { o.append(c); continue }
                when (val e = s.getOrNull(at++) ?: fail()) { 'n' -> o.append('\n'); 't' -> o.append('\t'); 'r' -> o.append('\r'); 'b' -> o.append('\b'); 'u' -> { if (at + 4 > s.length) fail(); o.append((s.substring(at, at + 4).toIntOrNull(16) ?: fail()).toChar()); at += 4 }; else -> o.append(e) } }
        }
    }
}

/** Projects on disk. A new one is written beside the old and then takes its place, so a phone that dies halfway loses nothing. */
class Store(private val folder: File) {
    init { folder.mkdirs() }
    private fun file(id: String) = File(folder, "$id.json"); private fun earlier(id: String) = File(folder, "$id.earlier.json")

    fun save(id: String, p: Project) {
        val f = file(id); val part = File(folder, "$id.part")
        part.outputStream().use { it.write(encode(p).toByteArray()); it.fd.sync() }
        if (f.exists()) f.copyTo(earlier(id), overwrite = true)
        if (!part.renameTo(f)) { f.delete(); check(part.renameTo(f)) { "The project couldn't be saved." } }
    }
    /** The project, or the version before it when the last one is damaged. The flag says which. */
    fun load(id: String): Pair<Project, Boolean>? {
        val f = file(id); if (!f.exists()) return null
        return try { decode(f.readText()) to false } catch (e: Exception) { try { decode(earlier(id).readText()) to true } catch (_: Exception) { throw e } }
    }
    fun ids(): List<String> = folder.listFiles { f -> f.name.endsWith(".json") && !f.name.endsWith(".earlier.json") }.orEmpty().sortedByDescending { it.lastModified() }.map { it.name.removeSuffix(".json") }
    fun remove(id: String) { file(id).delete(); earlier(id).delete() }

    companion object {
        const val VERSION = 1
        fun encode(p: Project): String {
            fun pt(q: Point) = listOf(q.x, q.y)
            fun door(d: Door) = mapOf("kind" to d.kind.name, "leaves" to d.leaves.map { listOf(pt(it.hinge), pt(it.latch), pt(it.tip)) }, "opening" to listOf(pt(d.opening.a), pt(d.opening.b)), "sure" to d.confidence, "why" to d.evidence.map { listOf(it.text, it.supports) }, "bothWays" to d.bothWays)
            val r = p.rules
            return Json.write(mapOf("lintel" to VERSION, "name" to p.name, "drawing" to p.drawing, "mmPerPixel" to p.millimetresPerPixel, "scaleFrom" to p.scaleFrom.name, "scaleChecked" to p.scaleChecked, "isPhoto" to p.isPhoto, "list" to p.list, "measured" to p.measured.map { listOf(pt(it.a), pt(it.b)) }, "firm" to p.firm, "client" to p.client, "discount" to p.discount.toPlainString(), "gst" to p.gst.toPlainString(), "gstConfirmed" to p.gstConfirmed,
                "supplier" to mapOf("name" to p.supplier.name, "clockwise" to p.supplier.clockwise, "anticlockwise" to p.supplier.anticlockwise), "prices" to p.prices.mapValues { it.value.paise },
                "rules" to mapOf("frameFace" to r.frameFace, "rebate" to r.rebate, "gap" to r.gap, "floorGap" to r.floorGap, "usualHeight" to r.usualHeight, "widthStep" to r.widthStep, "stock" to r.stock, "kerf" to r.kerf, "postExtra" to r.postExtra, "hinges" to r.hinges, "tallHinges" to r.tallHinges, "tallFrom" to r.tallFrom, "leafRate" to r.leafRate?.paise, "frameRate" to r.frameRate?.paise, "hingeRate" to r.hingeRate?.paise, "confirmed" to r.confirmed),
                "doors" to p.openings.map { o -> mapOf("id" to o.id, "read" to door(o.read), "drawnWidth" to o.drawnWidth, "byHand" to o.byHand, "review" to o.review.name, "changed" to o.changed?.let(::door), "tag" to o.tag, "into" to o.into, "make" to o.make, "width" to o.width, "height" to o.height, "site" to o.site, "siteKept" to o.siteKept, "hungOnSite" to o.hungOnSite, "note" to o.note) }))
        }

        @Suppress("UNCHECKED_CAST")
        fun decode(s: String): Project {
            val m = Json.read(s) as? Map<String, Any?> ?: throw IllegalArgumentException("This isn't a Lintel project.")
            val v = (m["lintel"] as? Double)?.toInt() ?: throw IllegalArgumentException("This isn't a Lintel project."); require(v <= VERSION) { "This project was made with a newer Lintel." }
            fun Map<String, Any?>.t(k: String) = this[k] as? String ?: ""
            fun Map<String, Any?>.n(k: String) = (this[k] as? Double)?.takeIf { it.isFinite() }
            fun Map<String, Any?>.b(k: String) = this[k] as? Boolean ?: false
            fun Map<String, Any?>.m(k: String) = this[k] as? Map<String, Any?> ?: emptyMap()
            fun pt(x: Any?): Point { val l = x as List<Double>; return Point(l[0], l[1]) }
            fun door(d: Map<String, Any?>): Door { val o = d["opening"] as List<Any?>; return Door(Kind.valueOf(d.t("kind")), (d["leaves"] as List<List<Any?>>).map { Leaf(pt(it[0]), pt(it[1]), pt(it[2])) }, Segment(pt(o[0]), pt(o[1])), d.n("sure") ?: 0.0, (d["why"] as? List<List<Any?>>).orEmpty().map { Evidence(it[0] as String, it[1] as Boolean) }, d.b("bothWays")) }
            val r = m.m("rules"); val u = Rules(); val c = m.m("supplier"); fun money(k: String) = r.n(k)?.let { Money(it.toLong()) }
            return Project(m.t("name"), m.t("drawing"), m.n("mmPerPixel") ?: 0.0, ScaleFrom.valueOf(m.t("scaleFrom").ifEmpty { "NOTHING" }), m.b("scaleChecked"), m.b("isPhoto"), m["list"] as? String, (m["measured"] as? List<List<Any?>>).orEmpty().map { Segment(pt(it[0]), pt(it[1])) },
                (m["doors"] as? List<Map<String, Any?>>).orEmpty().map { d -> Opening(d.n("id")!!.toInt(), door(d.m("read")), d.n("drawnWidth") ?: 0.0, d.b("byHand"), Review.valueOf(d.t("review").ifEmpty { "PENDING" }), (d["changed"] as? Map<String, Any?>)?.let(::door), d.t("tag"), d.t("into"), d.t("make"), d.n("width"), d.n("height"), d.n("site"), d.b("siteKept"), d.t("note"), d.b("hungOnSite")) },
                Rules(r.n("frameFace") ?: u.frameFace, r.n("rebate") ?: u.rebate, r.n("gap") ?: u.gap, r.n("floorGap") ?: u.floorGap, r.n("usualHeight") ?: u.usualHeight, r.n("widthStep") ?: u.widthStep, (r["stock"] as? List<Double>) ?: u.stock, r.n("kerf") ?: u.kerf, r.n("postExtra") ?: u.postExtra, r.n("hinges")?.toInt() ?: u.hinges, r.n("tallHinges")?.toInt() ?: u.tallHinges, r.n("tallFrom") ?: u.tallFrom, money("leafRate"), money("frameRate"), money("hingeRate"), r.b("confirmed")),
                m.m("prices").mapValues { Money((it.value as Double).toLong()) }, Supplier(c.t("name"), c.t("clockwise"), c.t("anticlockwise")), m.t("firm"), m.t("client"), BigDecimal(m.t("discount").ifEmpty { "0" }), BigDecimal(m.t("gst").ifEmpty { "18" }), m.b("gstConfirmed"))
        }
    }
}
