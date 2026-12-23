package lintel.desk

import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.platform.Font
import lintel.*
import lintel.ui.*
import org.jetbrains.skia.*
import java.awt.image.BufferedImage
import java.io.File
import javax.imageio.ImageIO
import kotlin.math.*

/** Stands in for the phone, so that the screens can be drawn and worked on a computer. Nothing here is part of the app. */
class Computer(override val files: File, override val hasCamera: Boolean = true) : Phone {
    class Sent(val name: String, val type: String, val data: ByteArray)
    val shared = ArrayList<Sent>(); val printed = ArrayList<String>(); val asked = ArrayList<Source>(); val felt = ArrayList<Touch>()
    override fun choose(from: Source) { asked.add(from) }
    override fun share(name: String, type: String, data: ByteArray) { shared.add(Sent(name, type, data)) }
    override fun print(name: String, pdf: ByteArray) { printed.add(name) }
    override fun feel(t: Touch) { felt.add(t) }
    var clipboard: String? = null
    override fun pasted() = clipboard
    // At once and in order, so that a test knows when it is done.
    override fun behind(work: () -> Unit) = work()
    override fun onScreen(work: () -> Unit) = work()
    override fun load(f: File) = if (f.exists()) runCatching { grey(f) }.getOrNull() else null
    override fun save(g: Grey, f: File) {
        f.parentFile.mkdirs(); val i = BufferedImage(g.width, g.height, BufferedImage.TYPE_BYTE_GRAY); i.raster.setDataElements(0, 0, g.width, g.height, g.pixels); ImageIO.write(i, "png", f)
    }
    override fun ink(g: Grey): List<ImageBitmap> = listOf(g, g.half(), g.half().half()).map { p ->
        val alpha = ByteArray(p.pixels.size) { (255 - (p.pixels[it].toInt() and 255)).toByte() }
        Image.makeRaster(ImageInfo(p.width, p.height, ColorType.ALPHA_8, ColorAlphaType.PREMUL), alpha, p.width).toComposeImageBitmap()
    }
    override val sample get() = Sample.flat()
}

private val fonts = generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "Sources/Resources/Fonts") }.first { it.isDirectory }
private fun face(name: String, vararg w: Pair<Int, FontWeight>) = FontFamily(w.map { (n, weight) -> Font(File(fonts, "$name-$n.ttf"), weight) })
val computerFaces by lazy { Faces(face("chakra", 700 to FontWeight.Bold, 600 to FontWeight.SemiBold), face("plex", 400 to FontWeight.Normal, 500 to FontWeight.Medium, 600 to FontWeight.SemiBold), face("jetbrains", 400 to FontWeight.Normal, 500 to FontWeight.Medium, 700 to FontWeight.Bold)) }
