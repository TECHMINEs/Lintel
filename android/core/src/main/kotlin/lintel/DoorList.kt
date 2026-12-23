package lintel

import kotlin.math.*

/**
 * An order that arrives as a list of sizes, the way people write one in a message:
 *
 *     D1 - 3'-6" x 7'-0" - 5 nos, 3 left 2 right, teak
 *     900x2100 4 pcs flush
 *
 * Each line is read by itself. A line that can mean two things isn't guessed at: it carries a question with the possible answers, and
 * choosing one rewrites the line so that it can only mean that. It reads the same lines as the iPhone app and is tested with them.
 */
class DoorList(written: String) {
    /** [line] is the line as it should have been written. */
    data class Answer(val title: String, val line: String)
    data class Question(val text: String, val answers: List<Answer>)

    data class Line(
        /** Which line of the text it is, from 0. */ val id: Int = 0, val tag: String? = null, val kind: Kind = Kind.SINGLE,
        /** In millimetres. */ val width: Double = 0.0, val height: Double = 0.0, val quantity: Int = 1, val quantityIsGiven: Boolean = false,
        val clockwise: Int = 0, val anticlockwise: Int = 0, /** Hands in words that mean opposite doors to different people. */ val left: Int = 0, val right: Int = 0,
        val make: String? = null, val into: String? = null, val question: Question? = null, internal val isChecked: Boolean = false,
    ) {
        val handed get() = clockwise + anticlockwise + left + right
        val unhanded get() = if (kind == Kind.SINGLE || kind == Kind.UNEQUAL) max(0, quantity - handed) else 0
    }

    val text = written.replace("\r\n", "\n").replace("\r", "\n")
    val lines: List<Line>; val headings: Map<Int, String>; val unread: Map<Int, String>; val statedTotal: Int?
    /** The door this list means by "left". Null until somebody has said. */
    val left: Closing?
    /** The hinge side is settled on site, so no line needs one. */
    val handsLater: Boolean

    init {
        val lines = ArrayList<Line>(); val headings = LinkedHashMap<Int, String>(); val unread = LinkedHashMap<Int, String>(); var total: Int? = null; var left: Closing? = null; var later = false
        for ((n, raw) in text.split("\n").withIndex()) {
            val s = raw.trim(); if (s.isEmpty()) continue
            if (s.startsWith("#")) { val l = s.lowercase()
                if (l.startsWith("# left")) left = if ("anticlockwise" in l) Closing.ANTICLOCKWISE else if ("clockwise" in l) Closing.CLOCKWISE else null
                if (l.startsWith("# hands")) later = true
                continue }
            Regex("""^\s*(?:grand\s+)?total\b.*?(\d+)""", RegexOption.IGNORE_CASE).find(s)?.let { total = it.groupValues[1].toIntOrNull() } ?: run {
                val l = Reader(s).line()
                if (l != null) lines.add(l.copy(id = n))
                else if (s.any { it.isDigit() } && !Regex("""^\s*(floor|block|wing|tower|flat|date|order|site|phone|mob|no\.?)\b""", RegexOption.IGNORE_CASE).containsMatchIn(s)) unread[n] = s else headings[n] = s
            }
        }
        this.lines = lines; this.headings = headings; this.unread = unread; statedTotal = total; this.left = left; handsLater = later
    }

    val quantity get() = lines.sumOf { it.quantity }
    val usesLeftAndRight get() = lines.any { it.left + it.right > 0 }
    val unhanded get() = lines.sumOf { it.unhanded }

    /** What has to be answered before an order can be made of it. */
    val open: List<String> get() {
        if (lines.isEmpty()) return listOf("There is no size on this list yet.")
        return lines.mapNotNull { it.question?.text } + listOfNotNull(
            if (unread.isEmpty()) null else if (unread.size == 1) "One line wasn't understood." else "${unread.size} lines weren't understood.",
            if (usesLeftAndRight && left == null) "Say which door the list calls left." else null,
            statedTotal?.takeIf { it != quantity }?.let { "The list says $it in all, and its lines come to $quantity." },
            if (quantity > MOST) "$quantity doors are more than one list can hold." else null)
    }

    /** The list with one line written another way. An empty line takes it out. */
    fun replacing(line: Int, new: String): DoorList { val all = text.split("\n").toMutableList(); if (line !in all.indices) return this; if (new.isEmpty()) all.removeAt(line) else all[line] = new; return DoorList(all.joinToString("\n")) }
    fun calling(left: Closing) = noting("# left = ${left.name.lowercase()}", "# left")
    fun leavingHands(later: Boolean) = noting(if (later) "# hands on site" else null, "# hands")
    private fun noting(note: String?, start: String) = DoorList((listOfNotNull(note) + text.split("\n").filter { !it.lowercase().startsWith(start) }).joinToString("\n"))

    /** Every line written so that it can only be read one way, which is how a list is kept. */
    val settled: String get() { val by = lines.associateBy { it.id }
        return (listOfNotNull(left?.let { "# left = ${it.name.lowercase()}" }, if (handsLater) "# hands on site" else null) + text.split("\n").withIndex().filter { !it.value.startsWith("#") }.map { (n, raw) -> by[n]?.let(::write) ?: raw }).joinToString("\n") }

    /** Which way the nth door of a line hangs: those called clockwise first, then the others, then those nobody has spoken of. */
    fun hand(l: Line, n: Int): Closing? {
        if (l.kind != Kind.SINGLE && l.kind != Kind.UNEQUAL) return null
        val cw = l.clockwise + when (left) { Closing.CLOCKWISE -> l.left; Closing.ANTICLOCKWISE -> l.right; null -> 0 }; val acw = l.anticlockwise + when (left) { Closing.CLOCKWISE -> l.right; Closing.ANTICLOCKWISE -> l.left; null -> 0 }
        return if (n < cw) Closing.CLOCKWISE else if (n < cw + acw) Closing.ANTICLOCKWISE else null
    }

    /** One line, from which each thing that was understood is taken out until only the description is left. */
    private class Reader(raw: String) {
        private var s = tidy(raw).replace("\u00A0", " ").replace("\t", " ; ").replace(Regex("""^\s*(?:\(?\d{1,3}[).:]|[-•*·])\s+"""), "")
        private var tag: String? = null; private var kind = Kind.SINGLE; private var w = 0.0; private var h = 0.0; private var n = 1; private var given = false
        private var cw = 0; private var acw = 0; private var left = 0; private var right = 0; private var make: String? = null; private var checked = false
        private var all: String? = null; private var hanging: Int? = null; private var ask: Pair<String, List<Size>>? = null
        private class Size(val title: String, val w: Double, val h: Double, val checked: Boolean = false)

        private fun take(r: Regex): List<String>? { val m = r.find(s) ?: return null; s = s.replaceRange(m.range, " ; "); return m.groupValues }

        fun line(): Line? {
            if (take(CHECKED) != null) checked = true
            take(TAG)?.let { tag = it[1].uppercase().replace(" ", "") }
            take(PRICE)
            val pair = take(PAIR)
            val sized = if (pair != null) {
                if (pair[3].isNotEmpty()) make = "${pair[3]} mm thick"
                Regex("""'\s*-\s*([1-9]|1[01])$""").find(pair[2])?.let { hanging = it.groupValues[1].toInt() }
                size(pair[1], pair[2])
            } else take(COLUMNS)?.let { size(it[1], it[2]) } ?: false
            if (!sized) return null
            hands(); number(); kind()
            repeat(4) { take(FILLER) }
            val words = s.split(Regex("""[;,|()\[\]=:]""")).map { it.trim(' ', '.', '-', '–', '&', '+', '/') }.filter { it.isNotEmpty() }
            val rest = words.joinToString(", ") { if (it == it.uppercase()) it.lowercase() else it }
            make = listOfNotNull(make, rest.ifEmpty { null }).joinToString(", ").ifEmpty { null }?.replaceFirstChar { it.uppercase() }
            var into = words.firstOrNull { x -> x.uppercase().split(Regex("""[^\p{L}.]+""")).let { b -> b.size <= 4 && b.any { it in ROOMS } } }?.lowercase()?.replaceFirstChar { it.uppercase() }
            if (into == null && "main door" in rest.lowercase()) into = "Entrance"
            val l = Line(0, tag, kind, w, h, n, given, cw, acw, left, right, make, into, null, checked)
            return doubt(l)
        }

        private sealed interface Read { class Exact(val mm: Double) : Read; class Bare(val v: Double, val s: String) : Read }
        private fun read(raw: String): Read? {
            var t = raw.trim().lowercase()
            for ((a, b) in listOf("feet" to "'", "foot" to "'", "ft." to "'", "ft" to "'", "inches" to "\"", "inch" to "\"", "in." to "\"", "in" to "\"")) t = t.replace(a, b)
            if ('\'' in t || '"' in t) return feetAndInches(t)?.let { Read.Exact(it) }
            for ((unit, mm) in listOf("mm" to 1.0, "cm" to 10.0, "m" to 1000.0)) if (t.endsWith(unit)) return t.removeSuffix(unit).trim().replace(",", "").toDoubleOrNull()?.let { Read.Exact(it * mm) }
            return t.replace(",", "").toDoubleOrNull()?.let { Read.Bare(it, t) } ?: feetAndInches("$t\"")?.let { Read.Exact(it) }
        }

        private fun size(a: String, b: String): Boolean {
            val x = read(a) ?: return false; val y = read(b) ?: return false
            if (x is Read.Exact && y is Read.Exact) { w = x.mm; h = y.mm }
            else if (x is Read.Exact && y is Read.Bare) { val fit = UNITS.filter { isDoor(x.mm, y.v * it.second) || isDoor(y.v * it.second, x.mm) }; w = x.mm; h = y.v * (fit.firstOrNull()?.second ?: 1.0); if (fit.size != 1) { odd(); return true } }
            else if (x is Read.Bare && y is Read.Exact) { val fit = UNITS.filter { isDoor(x.v * it.second, y.mm) || isDoor(y.mm, x.v * it.second) }; w = x.v * (fit.firstOrNull()?.second ?: 1.0); h = y.mm; if (fit.size != 1) { odd(); return true } }
            else if (x is Read.Bare && y is Read.Bare) {
                val same = UNITS.filter { isDoor(x.v * it.second, y.v * it.second) || isDoor(y.v * it.second, x.v * it.second) }; val one = same.firstOrNull()
                if (one != null) {
                    w = x.v * one.second; h = y.v * one.second
                    val p = points(x); val q = points(y)
                    if (same.size > 1) ask = "“${x.s} x ${y.s}” could be in ${same.joinToString(" or ") { it.first }}." to same.map { Size("In ${it.first}", x.v * it.second, y.v * it.second) }
                    // 3.6 mostly means 3 feet 6 inches when doors are spoken of, and 3.6 feet when a calculator wrote it.
                    else if (one.first == "feet" && (p.size > 1 || q.size > 1)) { w = p[0]; h = q[0]; ask = "Does “${x.s} x ${y.s}” mean feet and inches?" to listOf(p[0] to q[0], x.v * 304.8 to y.v * 304.8).map { (a, b) -> Size("${feetText(a)} x ${feetText(b)}", a, b) } }
                } else {
                    val mixed = UNITS.flatMap { p -> UNITS.map { p to it } }.filter { (p, q) -> p.first != q.first && isDoor(x.v * p.second, y.v * q.second) }
                    if (mixed.isNotEmpty()) { val m = mixed[0]; w = x.v * m.first.second; h = y.v * m.second.second; ask = "“${x.s} x ${y.s}” fits no one unit." to mixed.take(3).map { (p, q) -> Size("${x.s} ${p.first} by ${y.s} ${q.first}", x.v * p.second, y.v * q.second) } }
                    else { val mm = if (min(x.v, y.v) >= 200) 1.0 else if (min(x.v, y.v) >= 12) 25.4 else 304.8; w = x.v * mm; h = y.v * mm }
                }
            }
            if (ask == null && !isDoor(w, h)) odd()
            return true
        }

        /** What a number with a point can mean in feet: 3.6 is 3 feet 6 inches or 3.6 feet, and 2.75 only the second. */
        private fun points(r: Read.Bare): List<Double> { val inches = r.s.substringAfter('.', "").takeWhile { it.isDigit() }.toIntOrNull() ?: 0; val feet = r.v * 304.8; return if (inches in 1..11) listOf(floor(r.v) * 304.8 + inches * 25.4, feet) else listOf(feet) }

        private fun odd() {
            if (checked || ask != null) return
            fun words(a: Double, b: Double) = "${a.roundToInt()} wide and ${b.roundToInt()} high"
            ask = if (isDoor(h, w)) "Is it ${words(h, w)}?" to listOf(Size("${h.roundToInt()} wide, ${w.roundToInt()} high", h, w), Size(words(w, h), w, h, true)) else "${w.roundToInt()} by ${h.roundToInt()} mm is an unusual size for a door." to listOf(Size("It is right", w, h, true))
        }

        private fun hands() {
            fun add(who: String, k: Int) { when (who) { "left" -> left += k; "right" -> right += k; "anti" -> acw += k; else -> cw += k } }
            for ((who, r) in BEFORE) while (true) add(who, (take(r) ?: break)[1].toInt())
            for ((who, r) in AFTER) while (true) add(who, (take(r) ?: break)[1].toInt())
            if (left + right + cw + acw == 0) for ((who, r) in ALONE) if (take(r) != null) { all = who; return }
        }

        private fun number() {
            (take(MANY) ?: take(QTY))?.let { n = it[1].toInt(); given = true }
            take(PAIRS)?.let { n = it[1].toInt(); given = true; kind = Kind.DOUBLE }
            take(THICK)?.let { make = listOfNotNull(make, "${it[1]} mm thick").joinToString(", ") }
            if (!given) { val loose = LOOSE.findAll(s).toList(); if (loose.size == 1) { n = loose[0].value.toInt(); given = true; s = s.replaceRange(loose[0].range, " ; ") } }
            when (all) { "left" -> left = n; "right" -> right = n; "anti" -> acw = n; "clock" -> cw = n }
        }

        private fun kind() {
            if (take(SLIDES) != null) kind = Kind.SLIDING else if (take(UNEVEN) != null) kind = Kind.UNEQUAL else if (take(TWO) != null) kind = Kind.DOUBLE else take(ONE)
        }

        /** Questions about the numbers, once everything else is known, and the lines that would answer them. */
        private fun doubt(l: Line): Line {
            ask?.let { (text, sizes) -> return l.copy(question = Question(text, sizes.map { Answer(it.title, write(l.copy(width = it.w, height = it.h, isChecked = it.checked))) })) }
            if (l.isChecked) return l
            val k = hanging
            if (k != null && !l.quantityIsGiven) { val many = l.copy(height = l.height - k * 25.4, quantity = k); val word = if (k == 1) "door" else "doors"
                return l.copy(question = Question("Is that ${feetText(l.height)} high, or $k $word?", listOf(Answer("$k $word, ${feetText(many.height)} high", write(many)), Answer("One door, ${feetText(l.height)} high", write(l))))) }
            fun with(f: (Line) -> Line) = write(f(l.copy(isChecked = true)))
            val handed = l.handed; val number = l.make?.let { Regex("""(?<![\w.])\d+(?:\.\d+)?(?![\w.])(?!\s*mm)""").find(it)?.value }
            val q = when {
                handed > 0 && !l.quantityIsGiven -> return l.copy(quantity = handed, quantityIsGiven = true)
                handed > l.quantity -> Question("$handed doors have a hand, and the line says ${l.quantity}.", listOf(Answer("$handed doors", with { it.copy(quantity = handed) })))
                handed in 1 until l.quantity && (l.kind == Kind.SINGLE || l.kind == Kind.UNEQUAL) -> Question("Only $handed of ${l.quantity} doors have a hand.", listOf(Answer("$handed doors in all", with { it.copy(quantity = handed) }), Answer("${l.quantity}, the others later", with { it })))
                l.quantity == 0 -> Question("None of these?", listOf(Answer("One", with { it.copy(quantity = 1) })))
                l.quantity > 300 -> Question("Are there really ${l.quantity} of these?", listOf(Answer("Yes, ${l.quantity}", with { it }), Answer("No, one", with { it.copy(quantity = 1) })))
                number != null -> Question("What is the $number in this line?", listOf(Answer("Part of the description", with { it })))
                else -> null
            }
            return l.copy(question = q)
        }
    }

    companion object {
        /** More than this is no order but a mistake in a number. */
        const val MOST = 2000

        private val UNITS = listOf("mm" to 1.0, "cm" to 10.0, "m" to 1000.0, "inches" to 25.4, "feet" to 304.8)
        /** Sizes that doors have, from a duct's to a wide slider's. */
        private fun isDoor(w: Double, h: Double) = w in 440.0..4200.0 && h in 1650.0..3300.0

        private fun re(s: String) = Regex(s, RegexOption.IGNORE_CASE)
        private const val FRACTION = """(?:\s*[½¼¾⅛⅜⅝⅞]|\s+\d/\d{1,2})?"""
        private const val COUNTED = """(?:nos?\b|numbers?\b|pcs?\b|pieces?\b|doors?\b|sets?\b|units?\b|pairs?\b|qty\b|lhs?\b|rhs?\b|left\b|right\b)"""
        /** With their mark inches are plain. Without it they stand right against the feet or in front of the "x", since "7' - 12 nos" is a number of doors. */
        private const val INCHES = """(?:\s*-?\s*\d+(?:\.\d+)?$FRACTION\s*(?:"|inch(?:es)?\b|in\b\.?)|-?\d{1,2}$FRACTION(?![\d.])(?!\s*$COUNTED)|\s+\d{1,2}(?=\s*(?:x|×|\*|by\b))|\s*-?\s*0(?![\d.]))"""
        /** 3'-6", 3 ft 6 in, 42", 900 mm, 1,050 or 32½. */
        private const val LENGTH = """(?:\d+(?:\.\d+)?\s*(?:'|ft\b\.?|feet\b|foot\b)$INCHES?|\d+(?:\.\d+)?$FRACTION\s*(?:"|inch(?:es)?\b|in\b\.?)|\d{1,2},\d{3}\s*(?:mm\b)?|\d+(?:\.\d+)?$FRACTION\s*(?:mm\b|cm\b|m\b)?)"""
        private val CHECKED = re("""\(checked\)""")
        private val TAG = re("""^\s*((?:D|DR|DN|SD|FD|MD|ED|TD|GD|PD|BD|KD|CD|DD|WD|RD|FRD|SLD)[-. ]?\d{1,3}[A-Z]?)(?=[\s:;,.)\-]|$)\s*[:.)\-]*""")
        private val PRICE = re("""(?:@|₹|\brs\b\.?|\binr\b)\s*[\d,]+(?:\.\d+)?\s*(?:/-)?(?:\s*(?:each|per\s+\w+))?""")
        private val PAIR = re("""(?<![\d.])($LENGTH)\s*(?:x|×|\*|\bby\b)\s*($LENGTH)(?:\s*(?:x|×|\*|\bby\b)\s*(\d{2})\s*(?:mm\b)?)?(?![\d.])""")
        private val COLUMNS = re("""(?:^|[;,|])\s*($LENGTH)\s*[;,|]\s*($LENGTH)\s*(?=[;,|]|$)""")
        private val HANDS = listOf("left" to """(?:left(?:\s*-?\s*hand(?:ed)?)?|lhs?|l)""", "right" to """(?:right(?:\s*-?\s*hand(?:ed)?)?|rhs?|r)""", "anti" to """(?:anti\s*-?\s*clockwise|acw)""", "clock" to """(?:clockwise|cw)""")
        private val BEFORE = HANDS.map { (who, w) -> who to re("""(?<![\d.])(\d{1,3})\s*(?:nos?\.?\s*|pcs?\.?\s*|-\s*)?$w(?![a-z0-9])""") }
        private val AFTER = HANDS.map { (who, w) -> who to re("""(?<![a-z])$w\s*[-:=]?\s*(\d{1,3})(?![\d.])\s*(?:nos?\b\.?|pcs?\b\.?)?""") }
        private val ALONE = HANDS.map { (who, w) -> who to re("""(?<![a-z])$w(?![a-z])""") }
        private val MANY = re("""(?<![\d.])(\d{1,5})\s*(?:nos?\b\.?|numbers?\b|pcs?\b\.?|pieces?\b|doors?\b|sets?\b|units?\b|qty\b\.?)""")
        private val QTY = re("""(?:\bqty\b\.?|\bquantity\b|\bnos?\b\.?|=)\s*[:=\-]?\s*(\d{1,5})(?![\d.])""")
        private val PAIRS = re("""(?<![\d.])(\d{1,4})\s*pairs?\b""")
        private val THICK = re("""(?<![\d.])([1-6]\d)\s*mm\b(?:\s*thick\w*)?""")
        private val LOOSE = re("""(?<![\d./A-Za-z])\d{1,5}(?![\d./A-Za-z])""")
        private val SLIDES = re("""\b(?:sliding|slider|slide)\b"""); private val UNEVEN = re("""\b(?:unequal(?:\s+double)?|mother\s*(?:and|&)\s*son|1\.5\s*leaf|one\s+and\s+a\s+half)\b""")
        private val TWO = re("""\b(?:double(?:\s*-?\s*(?:leaf|door|shutter))?|(?:two|2)\s*-?\s*(?:leaf|leaves|shutter)|french|pair)\b"""); private val ONE = re("""\b(?:single(?:\s*-?\s*(?:leaf|door|shutter))?|(?:one|1)\s*-?\s*leaf)\b""")
        private val FILLER = re("""\b(?:door size|size|height|width|each|only)\b\s*[:=]?""")
        private val ROOMS = setOf("ROOM", "BED", "BEDROOM", "TOILET", "BATH", "BATHROOM", "WC", "KITCHEN", "LIVING", "DINING", "LOBBY", "HALL", "STORE", "BALCONY", "TERRACE", "OFFICE", "CABIN", "PANTRY", "UTILITY", "WASH", "PUJA", "POOJA", "STUDY", "SERVANT", "GUARD", "GARAGE", "PASSAGE", "CORRIDOR", "FOYER", "LOUNGE", "DUCT", "SHAFT", "MEETING", "CONFERENCE", "RECEPTION", "SERVER", "SHOP", "WARD", "CLASS", "CLASSROOM", "LAB", "GYM", "GUEST", "MASTER", "POWDER", "LAUNDRY", "ENTRANCE", "ENTRY")

        private fun tidy(s: String) = listOf("’" to "'", "‘" to "'", "′" to "'", "`" to "'", "”" to "\"", "“" to "\"", "″" to "\"", "''" to "\"", "–" to "-", "—" to "-").fold(s.trim()) { t, (a, b) -> t.replace(a, b) }
        private val VULGAR = mapOf('½' to 0.5, '¼' to 0.25, '¾' to 0.75, '⅛' to 0.125, '⅜' to 0.375, '⅝' to 0.625, '⅞' to 0.875)

        private fun feetAndInches(s: String): Double? {
            val mark = s.indexOf('\''); val feet = if (mark >= 0) s.take(mark).trim().toDoubleOrNull() ?: return null else 0.0; var inches = 0.0
            for (part in s.drop(mark + 1).replace("\"", "").replace("-", " ").split(" ").filter { it.isNotEmpty() }) {
                var p = part; VULGAR[p.last()]?.let { inches += it; p = p.dropLast(1) }
                if (p.isEmpty()) continue
                inches += if ('/' in p) { val b = p.split("/").map { it.toDoubleOrNull() ?: return null }; if (b.size != 2 || b[1] <= 0) return null; b[0] / b[1] } else p.toDoubleOrNull() ?: return null
            }
            return ((feet * 12 + inches) * 25.4).takeIf { it > 0 }
        }

        /** Millimetres in feet and inches, to the nearest half. */
        fun feetText(mm: Double): String { val halves = (mm / 25.4 * 2).roundToInt(); val left = halves % 24; return "${halves / 24}'-${left / 2}${if (left % 2 == 1) "½" else ""}\"" }

        fun write(l: Line) = (listOfNotNull(l.tag, "${l.width.roundToInt()} x ${l.height.roundToInt()} mm", "${l.quantity} nos") +
            listOf(l.left to "left", l.right to "right", l.clockwise to "clockwise", l.anticlockwise to "anticlockwise").filter { it.first > 0 }.map { "${it.first} ${it.second}" } +
            listOfNotNull(if (l.kind == Kind.SINGLE) null else l.kind.name.lowercase(), l.make, if (l.isChecked) "(checked)" else null)).joinToString(", ")
    }
}
