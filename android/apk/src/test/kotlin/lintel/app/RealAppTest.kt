package lintel.app

import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import androidx.lifecycle.ViewModelProvider
import lintel.*
import lintel.ui.App
import lintel.ui.Page
import lintel.ui.Theme
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.time.Duration
import kotlin.test.*

internal fun MainActivity.holderPhone() = ViewModelProvider(this)[Holder::class.java].phone

/** What it takes to run the app itself, with its own window, resources and threads, on the framework of Android 16. No phone and no emulator are involved. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], qualifiers = "w411dp-h891dp-normal-long-notround-notnight-420dpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
abstract class OnAndroid {
    protected val main get() = shadowOf(Looper.getMainLooper())
    /** Lets the screen and the work behind it go on until something has happened. */
    protected fun until(what: String, done: () -> Boolean) { repeat(400) { main.idleFor(Duration.ofMillis(32)); if (done()) return; Thread.sleep(10) }; fail("Waited in vain: $what") }
    protected fun rest() = repeat(80) { main.idleFor(Duration.ofMillis(32)) }
    protected fun picture(a: MainActivity, name: String) {
        val v = a.window.decorView; val b = Bitmap.createBitmap(v.width, v.height, Bitmap.Config.ARGB_8888); var got = -1
        PixelCopy.request(a.window, b, { got = it }, Handler(Looper.getMainLooper())); until("the picture") { got >= 0 }; assertEquals(PixelCopy.SUCCESS, got)
        File(System.getProperty("shots")).also { it.mkdirs() }.resolve("$name.png").outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
        val seen = IntArray(v.width * v.height).also { b.getPixels(it, 0, v.width, 0, 0, v.width, v.height) }.toSet(); assertTrue(seen.size > 20, "the screen has only ${seen.size} colours on it")
    }

    protected fun start(): Triple<org.robolectric.android.controller.ActivityController<MainActivity>, MainActivity, App> {
        val c = Robolectric.buildActivity(MainActivity::class.java).setup(); val a = c.get(); rest()
        return Triple(c, a, ViewModelProvider(a)[Holder::class.java].app)
    }
    protected fun sample(app: App) { app.takeSample(); until("the sample") { app.project != null }; rest() }
    /** A drawing as another app would hand it over. */
    protected fun offer(a: MainActivity, name: String, data: ByteArray): Uri {
        val u = Uri.parse("content://somebody.else/$name"); shadowOf(a.contentResolver).registerInputStreamSupplier(u) { data.inputStream() }; return u
    }
    protected fun png(g: Grey): ByteArray { val f = File.createTempFile("plan", ".png"); try { Pictures.save(g, f); return f.readBytes() } finally { f.delete() } }
}

class RealAppTest : OnAndroid() {
    @Test fun `it starts and reads the sample`() {
        val (_, a, app) = start(); picture(a, "home"); sample(app); assertEquals(7, app.project!!.openings.size); picture(a, "plan")
        app.page = Page.ORDER; rest(); picture(a, "order")
    }

    @Test fun `in the dark`() {
        val (_, a, app) = start(); app.wear(Theme.DARK); sample(app); app.selected = app.project!!.openings.first().id; rest(); picture(a, "dark")
    }

    @Test fun `a picture from another app is read`() {
        val (_, a, app) = start(); a.holderPhone().bring(app, offer(a, "ground floor.png", png(Sample.flat())), false); until("the plan") { app.project != null }; assertEquals(7, app.project!!.openings.size)
    }

    @Test fun `a photo is offered for straightening first`() {
        val (_, a, app) = start(); a.holderPhone().bring(app, offer(a, "photo.png", png(Sample.flat())), true); until("the corners") { app.page == Page.CORNERS }; rest(); picture(a, "corners")
        app.straighten(null); until("the plan") { app.project != null }; assertTrue(app.project!!.isPhoto)
    }

    @Test fun `a list of sizes becomes an order`() {
        val (_, a, app) = start(); app.startList(); app.list = DoorList("D1 1050x2100 1 no left teak\nD2 900x2100 4 nos 3L 1R\nSD1 2400x2400 sliding 1"); rest(); picture(a, "list"); app.list = app.list!!.calling(Closing.CLOCKWISE); app.makeList(); until("the plan") { app.project != null }; rest(); picture(a, "from list")
        assertEquals(6, app.project!!.order.quantity); app.change("Not checked") { p -> p.copy(openings = p.openings.map { it.copy(review = Review.PENDING) }) }; app.page = Page.SIDE; rest(); picture(a, "side by side")
    }

    @Test fun `what is no drawing is refused in words`() {
        val (_, a, app) = start(); a.holderPhone().bring(app, offer(a, "notes.txt", "hello".toByteArray()), false); until("the refusal") { app.problem != null }; assertTrue("PDF, PNG and JPEG" in app.problem!!); assertNull(app.project)
    }

    @Test fun `it asks for no permission at all`() {
        val (_, a, _) = start(); val all = a.packageManager.getPackageInfo(a.packageName, android.content.pm.PackageManager.GET_PERMISSIONS).requestedPermissions; assertTrue(all.isNullOrEmpty(), "${all?.toList()}")
    }

    @Test fun `the plan comes back after the phone has ended the app`() {
        val (c, _, app) = start(); sample(app); app.edit("Accept", 1) { it.copy(review = Review.ACCEPTED) }; val last = app.project; rest(); Thread.sleep(300); val kept = Bundle(); c.pause().stop().saveInstanceState(kept).destroy()
        val again = Robolectric.buildActivity(MainActivity::class.java).setup(kept).get(); val app2 = ViewModelProvider(again)[Holder::class.java].app; until("the plan again") { app2.project != null }; assertEquals(last, app2.project)
    }

    @Test @Config(qualifiers = "w840dp-h1100dp-xlarge-notnight-240dpi") fun `on a tablet`() {
        val (_, a, app) = start(); sample(app); app.selected = app.project!!.openings.first().id; rest(); picture(a, "tablet")
    }

    @Test @Config(sdk = [36], fontScale = 2f) fun `with the largest letters`() { val (_, a, app) = start(); picture(a, "large home"); sample(app); app.page = Page.CHECK; rest(); picture(a, "large check") }
}

/** On its own, because Android remembers where shared folders are for as long as an app runs, and every test is an app of its own. */
class SharingTest : OnAndroid() {
    @Test fun `a paper is shared as a file that others may read`() {
        val (_, a, app) = start(); sample(app); app.share(Document.ORDER); val chooser = assertNotNull(shadowOf(a).nextStartedActivity); assertEquals(Intent.ACTION_CHOOSER, chooser.action)
        val send = chooser.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)!!; val u = send.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)!!
        assertEquals("application/pdf", send.type); assertEquals("io.github.techmines.lintel.files", u.authority); assertTrue(send.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION != 0); assertTrue(u.lastPathSegment!!.contains("DRAFT"))
        assertEquals("%PDF-", a.contentResolver.openInputStream(u)!!.use { String(it.readNBytes(5)) })
    }
}
