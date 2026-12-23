package lintel

import kotlin.math.*
import kotlin.random.Random
import kotlin.test.*

class InputTest {
    @Test fun `lengths are read as people write them`() {
        for ((s, mm) in listOf("900" to 900.0, "1,050" to 1050.0, "90 cm" to 900.0, "2.1m" to 2100.0, "3'" to 914.4, "3'-6\"" to 1066.8, "3 ft 6 in" to 1066.8, "3' 6 1/2\"" to 1079.5, "36\"" to 914.4, "12,000 mm" to 12000.0))
            assertEquals(mm, assertNotNull(Typed.length(s), s), 0.01, s)
        for (s in listOf("", "abc", "2,1 m", "-900", "9 0 0", "900x2100", "0", "1e5")) assertNull(Typed.length(s), s)
        assertNull(Typed.length("90", 300.0..6000.0))
    }

    /** A sheet is photographed by a made-up camera from many sides. Its shape has to come out right, whatever the tilt. */
    @Test fun `a tilted photo keeps the shape of the sheet`() {
        val rnd = Random(4); var tried = 0
        repeat(200) {
            val ratio = rnd.nextDouble(0.6, 1.7); val f = 4000 * 26 / 36.0; val g = Grey(4000, 3000, ByteArray(4000 * 3000)); val tilt = rnd.nextDouble(-0.5, 0.5); val turn = rnd.nextDouble(-0.5, 0.5); val roll = rnd.nextDouble(-0.2, 0.2)
            val c = listOf(-1.0 to -1.0, 1.0 to -1.0, 1.0 to 1.0, -1.0 to 1.0).map { (a, b) ->
                var x = a * ratio / 2; var y = b / 2; var z = 0.0
                run { val y2 = y * cos(tilt) - z * sin(tilt); z = y * sin(tilt) + z * cos(tilt); y = y2 }
                run { val x2 = x * cos(turn) + z * sin(turn); z = -x * sin(turn) + z * cos(turn); x = x2 }
                run { val x2 = x * cos(roll) - y * sin(roll); y = x * sin(roll) + y * cos(roll); x = x2 }
                Point(2000 + f * x / (z + 2.2), 1500 + f * y / (z + 2.2))
            }
            if (!Straighten.isUsable(c)) return@repeat
            val r = Straighten.shape(g, c) ?: return@repeat; tried += 1
            assertEquals(1.0, r / ratio, 0.03, "ratio $ratio, tilt $tilt, turn $turn")
            assertEquals(1.0, assertNotNull(Straighten.shape(g, c, 26.0)) / ratio, 0.026, "with the lens known")
        }
        assertTrue(tried > 150, "only $tried photos could be judged")
    }

    @Test fun `a straightened photo shows what was on the sheet`() {
        // A black cross on white, squeezed towards the top. Straightened, its bars are upright and level again.
        val w = 1200; val h = 1000; val px = ByteArray(w * h) { -1 }; val c = listOf(Point(300.0, 200.0), Point(900.0, 200.0), Point(1100.0, 900.0), Point(100.0, 900.0))
        for (y in 200 until 900) { val t = (y - 200) / 700.0; val l = 300 - 200 * t; val r = 900 + 200 * t; val mid = ((l + r) / 2).roundToInt(); for (d in -4..4) px[y * w + mid + d] = 0 }
        val g = assertNotNull(Straighten.sheet(Grey(w, h, px), c)); val row = { y: Int -> (0 until g.width).filter { (g.pixels[y * g.width + it].toInt() and 255) < 128 }.average() }
        assertEquals(row(g.height / 8), row(g.height * 7 / 8), 2.0); assertEquals(g.width / 2.0, row(g.height / 2), 2.0)
        assertNull(Straighten.sheet(Grey(w, h, px), listOf(c[0], c[2], c[1], c[3])), "crossed corners are refused")
    }
}
