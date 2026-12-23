package lintel.app

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import lintel.Grey
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.*

/** Between Android's pictures and the greys that Lintel reads. */
object Pictures {
    /** The longest side, and the most pixels, of what is read. More would fill the memory of some phones. */
    private const val LONGEST = 6000
    private const val MOST = 18_000_000.0
    /** Some phones can't draw a picture that is longer than this. */
    private const val DRAWN = 4096

    private fun fit(w: Double, h: Double) = min(1.0, min(LONGEST / max(w, h), sqrt(MOST / (w * h))))

    fun grey(b: Bitmap): Grey {
        val w = b.width; val h = b.height; val row = IntArray(w); val out = ByteArray(w * h)
        for (y in 0 until h) {
            b.getPixels(row, 0, w, 0, y, w, 1)
            for (x in 0 until w) {
                val c = row[x]; val a = c ushr 24
                val v = ((c shr 16 and 255) * 30 + (c shr 8 and 255) * 59 + (c and 255) * 11) / 100
                // Whatever is see-through is paper.
                out[y * w + x] = ((v * a + 255 * (255 - a)) / 255).toByte()
            }
        }
        return Grey(w, h, out)
    }

    /** Ink as a mask, which a colour is poured through. One byte a pixel, a quarter of what an ordinary picture takes. */
    fun ink(all: Grey): ImageBitmap {
        val g = if (max(all.width, all.height) > DRAWN) all.scaled(DRAWN.toDouble() / max(all.width, all.height)) else all
        val b = Bitmap.createBitmap(g.width, g.height, Bitmap.Config.ALPHA_8); val wide = b.rowBytes; val all = ByteArray(wide * g.height)
        for (y in 0 until g.height) for (x in 0 until g.width) all[y * wide + x] = (255 - (g.pixels[y * g.width + x].toInt() and 255)).toByte()
        b.copyPixelsFromBuffer(ByteBuffer.wrap(all))
        return b.asImageBitmap()
    }

    fun load(f: File): Grey? = BitmapFactory.decodeFile(f.path)?.let { b -> grey(b).also { b.recycle() } }

    fun save(g: Grey, f: File) {
        val b = Bitmap.createBitmap(g.width, g.height, Bitmap.Config.ARGB_8888); val row = IntArray(g.width)
        for (y in 0 until g.height) { for (x in 0 until g.width) { val v = g.pixels[y * g.width + x].toInt() and 255; row[x] = Color.rgb(v, v, v) }; b.setPixels(row, 0, g.width, 0, y, g.width, 1) }
        f.parentFile?.mkdirs(); val part = File(f.path + ".part")
        part.outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }; b.recycle()
        check(part.renameTo(f)) { "The drawing couldn't be saved. The phone may be full." }
    }

    /** A picture, the right way up. [film] is the lens and [isPhoto] says that a camera took it, both from the notes a camera leaves. */
    class Opened(val grey: Grey, val film: Double?, val isPhoto: Boolean)

    fun open(from: ContentResolver, uri: Uri): Opened? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        from.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, size) }
        if (size.outWidth <= 0 || size.outHeight <= 0) return null
        val k = fit(size.outWidth.toDouble(), size.outHeight.toDouble())
        // It is unpacked at a half or a quarter when that is still large enough, so that a huge photo never fills the memory.
        val o = BitmapFactory.Options().apply { inSampleSize = Integer.highestOneBit(max(1, (1 / k).toInt())) }
        var b = from.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, o) } ?: return null
        val note = runCatching { from.openInputStream(uri)?.use { ExifInterface(it) } }.getOrNull()
        val turn = when (note?.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) { 3 -> 180f; 6 -> 90f; 8 -> 270f; else -> 0f }
        if (turn != 0f) { val t = Bitmap.createBitmap(b, 0, 0, b.width, b.height, Matrix().apply { postRotate(turn) }, false); if (t !== b) b.recycle(); b = t }
        val g = grey(b); b.recycle()
        val film = note?.getAttributeInt(ExifInterface.TAG_FOCAL_LENGTH_IN_35MM_FILM, 0)?.toDouble()?.takeIf { it in 8.0..400.0 }
        return Opened(g.scaled(fit(g.width.toDouble(), g.height.toDouble())), film, film != null || note?.getAttribute(ExifInterface.TAG_EXPOSURE_TIME) != null || note?.getAttribute(ExifInterface.TAG_FOCAL_LENGTH) != null)
    }

    /** A page of a PDF as a picture, at 200 dots to the inch or as many as fit. */
    fun page(f: File, n: Int, longest: Int = LONGEST): Grey? = ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY).use { d ->
        PdfRenderer(d).use { r -> r.openPage(n).use { p ->
            // A page is measured in points, 72 to the inch.
            val dots = 200.0 / 72; val k = dots * fit(p.width * dots, p.height * dots) * min(1.0, longest / (max(p.width, p.height) * dots))
            val b = Bitmap.createBitmap(max(1, (p.width * k).roundToInt()), max(1, (p.height * k).roundToInt()), Bitmap.Config.ARGB_8888); b.eraseColor(Color.WHITE)
            p.render(b, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
            grey(b).also { b.recycle() }
        } }
    }
    fun pages(f: File): Int = ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY).use { d -> PdfRenderer(d).use { it.pageCount } }
}
