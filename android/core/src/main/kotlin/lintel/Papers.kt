package lintel

import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.*

/** The documents. Each says that it is a draft until everything it depends on has been settled. */
object Papers {
    fun fileName(p: Project, d: Document) = "${p.name.replace(Regex("""[/\\:*?"<>|\u0000-\u001f]"""), " ").trim().ifEmpty { "Plan" }} ${d.title.lowercase()}${if (p.isFinal(d)) "" else " DRAFT"}.${if (d == Document.ROWS) "csv" else "pdf"}"
    fun make(p: Project, d: Document, on: LocalDate = LocalDate.now()): ByteArray = if (d == Document.ROWS) csv(p).toByteArray() else pdf(p, d, on)

    /** Rows for any other program. A cell that a spreadsheet would take for a formula is made harmless. */
    fun csv(p: Project): String {
        fun cell(s: String): String { val t = if (s.firstOrNull() in listOf('=', '+', '-', '@', '\t')) "'$s" else s; return if (t.any { it in ",\"\n\r" }) "\"${t.replace("\"", "\"\"")}\"" else t }
        val rows = ArrayList<List<String>>(); rows.add(listOf("Lintel, ${p.name}", if (p.isFinal(Document.ROWS)) "ready" else "draft"))
        rows.add(listOf("Tag", "Type", "Opening W (mm)", "Opening H (mm)", "Leaf (mm)", p.hand(Closing.CLOCKWISE), p.hand(Closing.ANTICLOCKWISE), "Without a hand", "Quantity", "Made of", "Each (Rs)", "Amount (Rs)"))
        for (l in p.order.lines) rows.add(listOf(l.tag, l.kind.title, "${l.width.roundToInt()}", "${l.height.roundToInt()}", leaf(l, p.rules), "${l.clockwise}", "${l.anticlockwise}", l.withoutHand ?: "", "${l.quantity}", l.make, plain(p.order.price(l)), plain(p.order.amount(l))))
        return "\uFEFF" + rows.joinToString("\r\n") { r -> r.joinToString(",") { cell(it) } } + "\r\n"
    }
    private fun plain(m: Money?) = m?.let { "%d.%02d".format(Locale.ROOT, it.paise / 100, it.paise % 100) } ?: ""
    fun leaf(l: Line, r: Rules): String {
        if (l.boughtIn) return "by supplier"
        val all = l.leaves(r); val tall = all[0].second.toInt()
        return if (l.kind == Kind.DOUBLE) "2 of ${all[0].first.toInt()} x $tall" else all.joinToString(" + ") { "${it.first.toInt()}" } + " x $tall"
    }
    private fun headed(s: String) = s.replaceFirstChar { it.uppercase() }

    /** Letters the PDF can't show, because the typefaces every reader has only know Latin ones. The rows keep them all. */
    fun lost(p: Project): String = (listOf(p.name, p.firm, p.client, p.supplier.name, p.supplier.clockwise, p.supplier.anticlockwise) + p.openings.flatMap { listOf(it.tag, it.make) }).joinToString("").filter { it.code !in 32..126 && it !in "–−×’" }.toSet().joinToString("")

    private fun pdf(p: Project, d: Document, on: LocalDate): ByteArray {
        val s = Sheets(if (p.isFinal(d)) null else "DRAFT: ${p.blocking(d).size} to settle", "${d.title}, ${p.name}", on.format(DateTimeFormatter.ofPattern("d MMMM yyyy", Locale.ENGLISH))); val o = p.order
        fun rs(m: Money) = m.text().replace("₹", "Rs ").replace("−", "-")
        when (d) {
            Document.CUTTING -> { s.line("${o.cutting.bars.size} lengths, ${"%.1f".format(Locale.ROOT, o.cutting.waste * 100)}% left over", 12.0, true); s.gap(8.0)
                for ((bar, n) in o.cutting.bars.groupingBy { it }.eachCount().entries.sortedByDescending { it.value }) { s.need(42.0); s.line("$n x ${bar.stock.roundToInt()} mm: ${bar.pieces.joinToString(", ") { "${it.roundToInt()}" }}. ${bar.left.roundToInt()} mm left.", 10.0); s.bar(bar) } }
            else -> {
                val money = d == Document.QUOTATION
                if (money) { s.line("From: ${p.firm.ifBlank { "(not given)" }}", 11.0, true); s.line("For: ${p.client.ifBlank { "(not given)" }}", 11.0); s.gap(6.0) }
                val head = if (money) listOf("Tag", "Type", "Opening", "Quantity", "Each", "Amount") else listOf("Tag", "Type", "Opening", "Leaf", headed(p.hand(Closing.CLOCKWISE)), headed(p.hand(Closing.ANTICLOCKWISE)), "Quantity"); val at = if (money) listOf(0.0, 60.0, 160.0, 260.0, 330.0, 420.0) else listOf(0.0, 50.0, 130.0, 205.0, 303.0, 378.0, 459.0)
                s.row(head, at, true)
                for (l in o.lines) { s.need(20.0) { s.row(head, at, true) }
                    s.row(if (money) listOf(l.name, l.kind.title, l.size, "${l.quantity}", o.price(l)?.let(::rs) ?: "no price", o.amount(l)?.let(::rs) ?: "") else listOf(l.name, l.kind.title, l.size, leaf(l, p.rules), if (l.boughtIn || l.kind == Kind.DOUBLE) "no hand" else if (l.unhanded == l.quantity) l.withoutHand ?: "no hand" else "${l.clockwise}", if (l.boughtIn || l.kind == Kind.DOUBLE || l.unhanded == l.quantity) "" else "${l.anticlockwise}", "${l.quantity}"), at)
                    // Doors without a hand are never the reason to leave out those that have one.
                    val below = listOfNotNull(l.make.ifEmpty { null }, l.withoutHand.takeIf { l.unhanded < l.quantity }).joinToString(", "); if (below.isNotEmpty()) s.under(below, 50.0) }
                s.gap(10.0)
                if (money) o.sum(p.discount, p.gst)?.let { t -> s.need(90.0)
                    if (t.discount > Money.ZERO) s.line("Discount of ${p.discount.toPlainString()}%: ${rs(t.discount)}", 10.0); s.line("Before tax: ${rs(t.net)}", 10.0); s.line("GST at ${p.gst.toPlainString()}%: ${rs(t.tax)}", 10.0); s.line("${if (t.missing == 0) "Total" else "So far, ${t.missing} without a price"}: ${rs(t.payable)}", 14.0, true) }
                else { s.need(110.0); s.line("Which way it hangs", 11.0, true); s.swing(true, "${headed(p.hand(Closing.CLOCKWISE))}${if (p.supplier.fault == null) " at ${p.supplier.name}" else ""}", Closing.CLOCKWISE.plain, 0.0); s.swing(false, "${headed(p.hand(Closing.ANTICLOCKWISE))}${if (p.supplier.fault == null) " at ${p.supplier.name}" else ""}", Closing.ANTICLOCKWISE.plain, 260.0); s.gap(74.0) }
            }
        }
        val open = p.blocking(d); if (open.isNotEmpty()) { s.gap(10.0); s.need(40.0); s.line("Settle these first", 11.0, true); for (i in open) { s.need(16.0); s.line("${i.title}. ${i.detail}", 9.0) } }
        return s.done()
    }

    /** A4 pages in the PDF format's own typefaces. Small enough to write by hand, so nothing has to be fetched. */
    private class Sheets(val draft: String?, val title: String, val date: String) {
        private val pages = ArrayList<StringBuilder>(); private var y = 0.0; private val left = 48.0
        private val o get() = pages.last()
        init { page() }
        private fun f(v: Double) = "%.2f".format(Locale.ROOT, v)
        private fun put(s: String, x: Double, y: Double, size: Double, bold: Boolean = false, ink: String = "0 0 0") {
            // Only letters these typefaces have. Anything else would print as nothing at all.
            val t = s.map { c -> when { c == '–' || c == '−' -> '-'; c == '×' -> 'x'; c == '’' -> '\''; c.code in 32..126 -> c; else -> '?' } }.joinToString("").replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
            o.append("BT $ink rg /${if (bold) "B" else "R"} ${f(size)} Tf ${f(x)} ${f(y)} Td ($t) Tj ET\n")
        }
        fun page() {
            pages.add(StringBuilder()); o.append("0 0 0 rg 0 772 595 70 re f 1 0.149 0.149 rg 0 769 595 3 re f\n"); put(title, left, 800.0, 17.0, true, "1 1 1"); put(date, 440.0, 800.0, 9.0, false, "0.8 0.8 0.8")
            if (draft != null) { put(draft, left, 782.0, 9.0, true, "1 0.4 0.4"); o.append("q 0.92 0.92 0.92 rg BT 0.707 0.707 -0.707 0.707 150 260 Tm /B 110 Tf (DRAFT) Tj ET Q\n") }
            put("Sizes in millimetres. Read from the drawing by Lintel and to be checked on site before cutting.", left, 30.0, 7.5, false, "0.4 0.4 0.4"); y = 742.0
        }
        fun need(h: Double, again: () -> Unit = {}) { if (y - h < 52) { page(); again() } }
        fun gap(h: Double) { y -= h }
        fun line(s: String, size: Double, bold: Boolean = false) {
            val fit = (500 / (size * 0.5)).toInt(); var rest = s
            while (rest.isNotEmpty()) { val cut = if (rest.length <= fit) rest.length else rest.lastIndexOf(' ', fit).takeIf { it > 0 } ?: fit; put(rest.take(cut), left, y - size, size, bold); y -= size * 1.45; rest = rest.drop(cut).trimStart() }
        }
        fun row(c: List<String>, at: List<Double>, head: Boolean = false) { c.forEachIndexed { i, s -> put(s, left + at[i], y - 11, if (head) 8.5 else 9.5, head || i == 0) }; o.append("0.8 0.8 0.8 RG 0.5 w $left ${f(y - 17)} m 547 ${f(y - 17)} l S\n"); y -= 21 }
        /** A few small words below the row that was just written. */
        fun under(s: String, dx: Double) { put(s.take(90), left + dx, y - 5, 7.5, false, "0.4 0.4 0.4"); y -= 12 }
        fun bar(b: CutList.Bar) { val k = 499 / 4300.0; var x = left; for (p in b.pieces) { o.append("0.9 0.9 0.9 rg 0 0 0 RG 0.6 w ${f(x)} ${f(y - 16)} ${f(p * k)} 14 re B\n"); put("${p.roundToInt()}", x + 3, y - 12, 8.0); x += p * k + 1 }; o.append("[2 2] 0 d ${f(left)} ${f(y - 16)} ${f(b.stock * k)} 14 re S [] 0 d\n"); y -= 24 }
        fun swing(clockwise: Boolean, name: String, plain: String, dx: Double) {
            val r = 38.0; val x = left + dx; val b = y - 56; val k = 0.5523 * r; val h = if (clockwise) x + 6 else x + 6 + r; val s = if (clockwise) 1 else -1
            o.append("1 0.149 0.149 RG 1.6 w ${f(h)} ${f(b)} m ${f(h)} ${f(b + r)} l S 0.6 w ${f(h)} ${f(b + r)} m ${f(h + s * k)} ${f(b + r)} ${f(h + s * r)} ${f(b + k)} ${f(h + s * r)} ${f(b)} c S 0 0 0 RG 2.5 w ${f(x)} ${f(b)} m ${f(x + 6)} ${f(b)} l ${f(x + 6 + r)} ${f(b)} m ${f(x + 12 + r)} ${f(b)} l S\n")
            put(name, x + 60, b + 26, 10.0, true); put(plain, x + 60, b + 13, 7.5, false, "0.35 0.35 0.35")
        }
        fun done(): ByteArray {
            val out = ByteArrayOutputStream(); val at = ArrayList<Int>()
            fun w(s: String) = out.write(s.toByteArray(Charsets.ISO_8859_1))
            fun obj(s: String) { at.add(out.size()); w("${at.size} 0 obj\n$s\nendobj\n") }
            w("%PDF-1.4\n%\u00e2\u00e3\u00cf\u00d3\n"); obj("<< /Type /Catalog /Pages 2 0 R >>"); obj("<< /Type /Pages /Count ${pages.size} /Kids [${pages.indices.joinToString(" ") { "${5 + 2 * it} 0 R" }}] >>")
            obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"); obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
            pages.forEachIndexed { i, p -> p.append("BT 0.4 0.4 0.4 rg /R 7.5 Tf 505 30 Td (Page ${i + 1} of ${pages.size}) Tj ET\n"); obj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /R 3 0 R /B 4 0 R >> >> /Contents ${6 + 2 * i} 0 R >>"); obj("<< /Length ${p.length} >>\nstream\n$p\nendstream") }
            val x = out.size(); w("xref\n0 ${at.size + 1}\n0000000000 65535 f \n"); for (a in at) w("%010d 00000 n \n".format(Locale.ROOT, a)); w("trailer\n<< /Size ${at.size + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n"); return out.toByteArray()
        }
    }
}
