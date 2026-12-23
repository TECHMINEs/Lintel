package lintel

import java.math.BigDecimal
import java.math.RoundingMode

/** An amount in whole paise, so that no sum is ever out by one. */
@JvmInline value class Money(val paise: Long) : Comparable<Money> {
    operator fun plus(o: Money) = Money(paise + o.paise)
    operator fun minus(o: Money) = Money(paise - o.paise)
    operator fun times(n: Int) = Money(paise * n)
    override fun compareTo(other: Money) = paise.compareTo(other.paise)
    fun percent(p: BigDecimal) = Money(BigDecimal(paise).multiply(p).divide(BigDecimal(100)).setScale(0, RoundingMode.HALF_UP).toLong())

    /** In lakhs and crores: ₹1,21,110.48. */
    fun text(short: Boolean = false): String {
        val a = kotlin.math.abs(paise); val whole = (a / 100).toString(); val part = a % 100
        val head = whole.dropLast(3); val grouped = if (head.isEmpty()) whole else head.reversed().chunked(2).joinToString(",").reversed() + "," + whole.takeLast(3)
        return (if (paise < 0) "−₹" else "₹") + grouped + if (short && part == 0L) "" else ".%02d".format(part)
    }

    companion object {
        val ZERO = Money(0)
        /** Rupees as they are typed: 420, 1,250 or 420.50. Null when it isn't an amount. */
        fun parse(s: String): Money? {
            val t = s.trim().removePrefix("₹").replace(",", "").trim()
            if (!Regex("""\d{1,11}(\.\d{1,2})?""").matches(t)) return null
            return Money(BigDecimal(t).movePointRight(2).toLong())
        }
    }
}

/** What an order comes to. */
data class Sum(val goods: Money, val discount: Money, val net: Money, val tax: Money, val payable: Money, val missing: Int) {
    companion object {
        fun of(amounts: List<Money?>, discount: BigDecimal, gst: BigDecimal): Sum? {
            val all = BigDecimal.ZERO..BigDecimal(100)
            if (discount !in all || gst !in all) return null
            val goods = amounts.filterNotNull().fold(Money.ZERO) { a, b -> a + b }; val off = goods.percent(discount); val net = goods - off; val tax = net.percent(gst)
            return Sum(goods, off, net, tax, net + tax, amounts.count { it == null })
        }
    }
}
