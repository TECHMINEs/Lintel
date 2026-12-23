package lintel.app

import android.app.Application
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.*
import android.print.*
import android.provider.OpenableColumns
import android.view.HapticFeedbackConstants
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.activity.viewModels
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.core.content.FileProvider
import androidx.lifecycle.AndroidViewModel
import io.github.techmines.lintel.R
import lintel.Grey
import lintel.Sample
import lintel.ui.*
import java.io.File
import java.util.concurrent.Executors

/** Outlives the window, so that turning the phone or changing the theme loses nothing. */
class Holder(context: Application) : AndroidViewModel(context) {
    val phone = AndroidPhone(context)
    val app = App(phone)
    override fun onCleared() = phone.stop()
}

class MainActivity : ComponentActivity() {
    private val holder: Holder by viewModels()
    private val app get() = holder.app
    private var photoAt: Uri? = null

    private val file = registerForActivityResult(OpenDocument()) { it?.let { u -> holder.phone.bring(app, u, false) } }
    private val photo = registerForActivityResult(PickVisualMedia()) { it?.let { u -> holder.phone.bring(app, u, true) } }
    private val camera = registerForActivityResult(TakePicture()) { taken -> photoAt?.takeIf { taken }?.let { holder.phone.bring(app, it, true, "Photo") } }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState); holder.phone.window = this
        val saved = savedInstanceState
        photoAt = saved?.getString("photo")?.let(Uri::parse)
        // The phone may have ended the app while another one was in front. The plan that was open is opened again.
        if (saved != null && app.project == null) saved.getString("plan")?.let(app::open)
        if (saved == null) take(intent)
        val faces = Faces(
            FontFamily(Font(R.font.chakra_700, FontWeight.Bold)),
            FontFamily(Font(R.font.plex_400, FontWeight.Normal), Font(R.font.plex_500, FontWeight.Medium), Font(R.font.plex_600, FontWeight.SemiBold)),
            FontFamily(Font(R.font.jetbrains_400, FontWeight.Normal), Font(R.font.jetbrains_500, FontWeight.Medium), Font(R.font.jetbrains_700, FontWeight.Bold)),
        )
        setContent {
            val dark = when (app.theme) { Theme.SYSTEM -> isSystemInDarkTheme(); Theme.LIGHT -> false; Theme.DARK -> true }
            LaunchedEffect(dark) { val bars = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT) { dark }; enableEdgeToEdge(bars, bars) }
            BackHandler(app.page != Page.HOME || app.problem != null) { app.back() }
            LintelScreen(app, faces, Modifier.safeDrawingPadding().imePadding())
        }
    }

    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); take(intent) }
    override fun onSaveInstanceState(outState: Bundle) { super.onSaveInstanceState(outState); outState.putString("photo", photoAt?.toString()); outState.putString("plan", app.openPlan) }
    override fun onDestroy() { if (holder.phone.window === this) holder.phone.window = null; super.onDestroy() }

    /** A drawing that another app opened with Lintel, or shared to it. */
    private fun take(i: Intent?) {
        val u = when (i?.action) {
            Intent.ACTION_VIEW -> i.data
            Intent.ACTION_SEND -> if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java) else @Suppress("DEPRECATION") i.getParcelableExtra(Intent.EXTRA_STREAM)
            else -> null
        } ?: return
        // Only what Android itself guards. A path into the app's own files is no drawing somebody shared.
        if (u.scheme != "content" || u.authority == "$packageName.files") return app.fail("Lintel can't open that.")
        holder.phone.bring(app, u, false)
    }

    fun choose(from: Source) = try {
        when (from) {
            Source.FILES -> file.launch(arrayOf("application/pdf", "image/png", "image/jpeg", "image/webp", "image/heic"))
            Source.PHOTOS -> photo.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
            Source.CAMERA -> { val f = File(cacheDir, "photos/plan.jpg").also { it.parentFile?.mkdirs(); it.delete() }; val u = FileProvider.getUriForFile(this, "$packageName.files", f); photoAt = u; camera.launch(u) }
        }
    } catch (e: ActivityNotFoundException) { app.fail(if (from == Source.CAMERA) "This phone has no camera app." else "This phone has nothing to choose files with.") }
}

/** Android's side of what the screens ask for. */
class AndroidPhone(private val context: Application) : Phone {
    var window: MainActivity? = null
    // One thing after another, so that a plan is never read while it is being saved.
    private val worker = Executors.newSingleThreadExecutor(); private val screen = Handler(Looper.getMainLooper())
    fun stop() { worker.shutdown() }

    override val files: File get() = context.filesDir
    override val hasCamera get() = context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)
    override val sample get() = Sample.flat()
    override fun choose(from: Source) { window?.choose(from) }
    override fun behind(work: () -> Unit) { worker.execute(work) }
    override fun onScreen(work: () -> Unit) { screen.post(work) }
    override fun load(f: File) = Pictures.load(f)
    override fun save(g: Grey, f: File) = Pictures.save(g, f)
    override fun ink(g: Grey): List<ImageBitmap> { val a = g.half(); return listOf(g, a, a.half()).map(Pictures::ink) }

    override fun feel(t: Touch) {
        val kind = if (Build.VERSION.SDK_INT >= 30) when (t) { Touch.PICK -> HapticFeedbackConstants.CLOCK_TICK; Touch.DONE -> HapticFeedbackConstants.CONFIRM; Touch.WRONG -> HapticFeedbackConstants.REJECT } else HapticFeedbackConstants.CLOCK_TICK
        window?.window?.decorView?.performHapticFeedback(kind)
    }

    override fun pasted() = context.getSystemService(android.content.ClipboardManager::class.java)?.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString()

    /** Opens a drawing from anywhere on the phone. */
    fun bring(app: App, uri: Uri, isPhoto: Boolean, called: String? = null) = behind {
        try {
            val from = context.contentResolver; val name = (called ?: from.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "Plan").substringBeforeLast('.').trim().take(80).ifEmpty { "Plan" }
            val start = from.openInputStream(uri)?.use { s -> ByteArray(5).also { s.read(it) } }
            if (start != null && String(start, Charsets.ISO_8859_1) == "%PDF-") {
                // Android reads a PDF only from a file of the app's own.
                val f = File(context.cacheDir, "opened.pdf"); from.openInputStream(uri)!!.use { i -> f.outputStream().use { i.copyTo(it) } }
                val p = Pages(name, Pictures.pages(f), { Pictures.page(f, it, 360) }, { Pictures.page(f, it) }); onScreen { app.choosePage(p) }
            } else {
                val o = Pictures.open(from, uri) ?: throw IllegalArgumentException("That file couldn't be opened. Lintel reads PDF, PNG and JPEG files.")
                onScreen { if (isPhoto || o.isPhoto) app.photo(name, o.grey, o.film) else app.take(name) { o.grey } }
            }
        } catch (e: SecurityException) { onScreen { app.fail("That PDF is locked with a password. Save a copy without one and open that.") }
        } catch (e: OutOfMemoryError) { onScreen { app.fail("That drawing is too large for this phone. Save a smaller copy, or a part of it.") }
        } catch (e: Exception) { onScreen { app.fail("That file couldn't be opened. Lintel reads PDF, PNG and JPEG files.") } }
    }

    override fun share(name: String, type: String, data: ByteArray) {
        val w = window ?: return; val folder = File(context.cacheDir, "papers").also { it.mkdirs() }
        // What was shared before has been sent or not, and isn't kept.
        folder.listFiles()?.forEach { it.delete() }
        val f = File(folder, name).also { it.writeBytes(data) }; val u = FileProvider.getUriForFile(w, "${w.packageName}.files", f)
        val send = Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, u).putExtra(Intent.EXTRA_SUBJECT, name.substringBeforeLast('.')).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = android.content.ClipData.newRawUri(name, u); w.startActivity(Intent.createChooser(send, null))
    }

    override fun print(name: String, pdf: ByteArray) {
        val w = window ?: return
        w.getSystemService(PrintManager::class.java)?.print(name, object : PrintDocumentAdapter() {
            override fun onLayout(old: PrintAttributes?, new: PrintAttributes?, stop: CancellationSignal?, done: LayoutResultCallback, extras: Bundle?) {
                if (stop?.isCanceled == true) done.onLayoutCancelled() else done.onLayoutFinished(PrintDocumentInfo.Builder(name).setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).build(), old != new)
            }
            override fun onWrite(pages: Array<out PageRange>?, to: ParcelFileDescriptor, stop: CancellationSignal?, done: WriteResultCallback) {
                try { ParcelFileDescriptor.AutoCloseOutputStream(to).use { it.write(pdf) }; done.onWriteFinished(arrayOf(PageRange.ALL_PAGES)) } catch (e: Exception) { done.onWriteFailed(e.message) }
            }
        }, PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4).build())
    }
}
