package lintel

/** A length as people write it: 900, 90 cm, 2.1 m, 3'-0" or 3 ft 6 in. A bare number is in millimetres. */
object Typed {
    private val metric = Regex("""(\d+(?:\.\d+)?)\s*(mm|cm|m)?""", RegexOption.IGNORE_CASE)
    private val feet = Regex("""(\d+(?:\.\d+)?)\s*(?:'|’|′|ft|feet|foot)\s*-?\s*(?:(\d+(?:\.\d+)?)?(?:\s*(\d+)/(\d+))?\s*(?:"|”|″|in|inch|inches)?)?""", RegexOption.IGNORE_CASE)
    private val inches = Regex("""(\d+(?:\.\d+)?)\s*(?:"|”|″|in|inch|inches)""", RegexOption.IGNORE_CASE)
    private val thousands = Regex("""(?<=\d),(?=\d{3}(?!\d))""")

    /** Millimetres, or null when it isn't a length or lies outside [range]. A comma counts only where thousands are parted: "2,1 m" is refused. */
    fun length(typed: String, range: ClosedRange<Double> = 1.0..1_000_000.0): Double? {
        val s = typed.trim().replace(thousands, "")
        val mm = metric.matchEntire(s)?.let { m ->
            m.groupValues[1].toDouble() * when (m.groupValues[2].lowercase()) { "cm" -> 10.0; "m" -> 1000.0; else -> 1.0 }
        } ?: inches.matchEntire(s)?.let { it.groupValues[1].toDouble() * 25.4 }
        ?: feet.matchEntire(s)?.let { m ->
            val part = m.groupValues[4].toDoubleOrNull()?.takeIf { it > 0 }?.let { m.groupValues[3].toDouble() / it } ?: 0.0
            (m.groupValues[1].toDouble() * 12 + (m.groupValues[2].toDoubleOrNull() ?: 0.0) + part) * 25.4
        }
        return mm?.takeIf { it in range }
    }
}
