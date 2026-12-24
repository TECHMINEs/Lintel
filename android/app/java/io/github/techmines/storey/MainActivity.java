package io.github.techmines.storey;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentValues;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.util.Base64;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The planner on an Android phone or tablet. The editor is the same single page as on every other computer (see planner/), and it lies in the app itself.
 * The app has no permission for the internet. It keeps the projects and passes files on, and the page can't reach anything else.
 */
public final class MainActivity extends Activity {
    private static final String HOME = "https://storey.invalid/";
    private static final Set<String> KINDS = new HashSet<>(Arrays.asList("storey", "pdf", "xlsx", "dxf", "svg", "png", "glb", "html"));
    private static final int PICK = 1, OPEN = 2, KEEP = 3;
    private static final long MOST = 60_000_000;
    private WebView web; private FrameLayout root; private Shelf shelf; private boolean ready; private final List<String> waiting = new ArrayList<>();
    private ValueCallback<Uri[]> picking; private Uri photo; private File keeping;

    @Override protected void onCreate(Bundle was) {
        super.onCreate(was);
        shelf = new Shelf(new File(getFilesDir(), "projects"), new File(getFilesDir(), "deleted")); shelf.sweep(System.currentTimeMillis() - 30L * 86_400_000);
        root = new FrameLayout(this); root.setBackgroundColor(getColor(R.color.ground)); setContentView(root);
        root.setOnApplyWindowInsetsListener((v, i) -> { edges(i); return i; });
        show(); receive(getIntent());
    }
    /** The page keeps clear of the bars, the camera and the keyboard. */
    private void edges(WindowInsets i) {
        if (Build.VERSION.SDK_INT >= 30) { Insets a = i.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime()); root.setPadding(a.left, a.top, a.right, a.bottom); }
        else root.setPadding(i.getSystemWindowInsetLeft(), i.getSystemWindowInsetTop(), i.getSystemWindowInsetRight(), i.getSystemWindowInsetBottom());
    }
    private void show() {
        ready = false; web = new WebView(this); root.removeAllViews(); root.addView(web, new FrameLayout.LayoutParams(-1, -1)); web.setBackgroundColor(0);
        WebSettings s = web.getSettings(); s.setJavaScriptEnabled(true); s.setDomStorageEnabled(true); s.setAllowFileAccess(false); s.setAllowContentAccess(false); s.setSupportZoom(false); s.setTextZoom(Math.min(130, s.getTextZoom()));
        if ((getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0) WebView.setWebContentsDebuggingEnabled(true);
        web.addJavascriptInterface(new Object() { @JavascriptInterface public void post(String m) { runOnUiThread(() -> hear(m)); } }, "storeyAndroid");
        web.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest q) {
                String u = q.getUrl().toString();
                if (u.equals(HOME)) { try { return new WebResourceResponse("text/html", "utf-8", page()); } catch (IOException e) { throw new IllegalStateException(e); } }
                // Nothing else is ever fetched.
                return u.startsWith("http") ? new WebResourceResponse("text/plain", "utf-8", 403, "Forbidden", null, new ByteArrayInputStream(new byte[0])) : null;
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest q) { return !q.getUrl().toString().equals(HOME); }
            @Override public void onPageFinished(WebView v, String u) { ready = true; for (String c : waiting) v.evaluateJavascript(c, null); waiting.clear(); }
            /** When the device is short of memory, it takes the page away. It comes back with everything in it. */
            @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) { root.removeAllViews(); v.destroy(); show(); return true; }
        });
        web.setWebChromeClient(new WebChromeClient() { @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> to, FileChooserParams p) { return pick(to, p); } });
        web.loadUrl(HOME);
    }
    /** The page, with one word before everything else that says where it is. */
    private InputStream page() throws IOException {
        String kind = getResources().getConfiguration().smallestScreenWidthDp >= 600 ? "tablet" : "phone";
        String t = new String(all(getAssets().open("Storey.html"), Long.MAX_VALUE), StandardCharsets.UTF_8);
        return new ByteArrayInputStream(t.replaceFirst("<head>", "<head><script>globalThis.storeyDevice='" + kind + "'</script>").getBytes(StandardCharsets.UTF_8));
    }
    private static byte[] all(InputStream from, long most) throws IOException { try (InputStream i = from) { ByteArrayOutputStream o = new ByteArrayOutputStream(); byte[] b = new byte[65536]; for (int n; (n = i.read(b)) > 0; ) { o.write(b, 0, n); if (o.size() > most) throw new IOException("It is too large."); } return o.toByteArray(); } }

    // Talking to the page
    private void run(String code) { if (ready) web.evaluateJavascript(code, null); else waiting.add(code); }
    private void answer(String name, Object... with) { StringBuilder s = new StringBuilder("storey.device." + name + "("); for (int i = 0; i < with.length; i++) s.append(i > 0 ? ", " : "").append(with[i] == null ? "null" : with[i] instanceof String ? JSONObject.quote((String) with[i]) : with[i].toString()); run(s.append(")").toString()); }
    private void say(String words) { run("storey.office.say(" + JSONObject.quote(words) + ", true)"); }
    private void hear(String text) {
        try {
            JSONObject m = new JSONObject(text); String name = m.optString("name");
            switch (m.optString("do")) {
                case "put": try { answer("wasPut", m.getInt("no"), shelf.put(m.getString("text"), name, m.optString("at"))); } catch (IOException e) { answer("wasPut", m.getInt("no"), name, "This project can’t be saved here. " + e.getMessage()); } break;
                case "list": list(); break;
                case "take": answer("took", name, shelf.take(name), m.optBoolean("start")); break;
                case "drop": shelf.drop(name); list(); break;
                case "back": shelf.back(name); list(); break;
                case "pass": { File f = shelf.file(name); if (f != null) offer(copy(name, Files.readAllBytes(f.toPath()))); break; }
                case "save": { String n = name.replaceAll("[\\p{Cntrl}/:\\\\]", "").replaceAll("^[. ]+|[. ]+$", ""); if (n.isEmpty() || n.length() > 160 || !KINDS.contains(n.substring(n.lastIndexOf('.') + 1).toLowerCase(java.util.Locale.ROOT))) break; offer(copy(n, Base64.decode(m.getString("data"), Base64.DEFAULT))); break; }
                case "open": startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), OPEN); break;
                case "look": look(m.optBoolean("dark")); break;
                default:
            }
        } catch (JSONException | IOException | IllegalArgumentException | android.content.ActivityNotFoundException e) { say("That didn’t work. " + e.getMessage()); }
    }
    private void list() throws JSONException { JSONArray a = new JSONArray(); for (File f : shelf.list()) a.put(new JSONObject().put("name", f.getName()).put("at", f.lastModified()).put("size", f.length())); answer("list", a); }
    private void look(boolean dark) {
        root.setBackgroundColor(dark ? 0xff1b211f : 0xffffffff);
        if (Build.VERSION.SDK_INT >= 30) { WindowInsetsController c = getWindow().getInsetsController(); int light = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS; if (c != null) c.setSystemBarsAppearance(dark ? 0 : light, light); }
        else getWindow().getDecorView().setSystemUiVisibility(dark ? 0 : View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        if (Build.VERSION.SDK_INT < 35) { getWindow().setStatusBarColor(dark ? 0xff1b211f : 0xffffffff); getWindow().setNavigationBarColor(dark ? 0xff1b211f : 0xffffffff); }
    }

    // Files that go
    private File copy(String name, byte[] data) throws IOException { File place = Given.place(this); File[] old = place.listFiles(); if (old != null) for (File f : old) f.delete(); Files.createDirectories(place.toPath()); File f = new File(place, name); try (FileOutputStream o = new FileOutputStream(f)) { o.write(data); } return f; }
    /** Whoever makes a drawing wants to look at it, send it, or keep it. */
    private void offer(File f) {
        String kind = Given.kind(f.getName()); boolean seen = kind.equals("application/pdf") || kind.equals("image/png") || kind.equals("text/html");
        List<String> ways = new ArrayList<>(); if (seen) ways.add("Look at it"); ways.add("Share"); ways.add("Keep it on this device");
        new AlertDialog.Builder(this).setTitle(f.getName()).setItems(ways.toArray(new String[0]), (d, i) -> { try { switch (ways.get(i)) {
            case "Look at it": startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(Given.uri(f), kind).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)); break;
            case "Share": Intent s = new Intent(Intent.ACTION_SEND).setType(kind).putExtra(Intent.EXTRA_STREAM, Given.uri(f)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION); s.setClipData(android.content.ClipData.newRawUri(f.getName(), Given.uri(f))); startActivity(Intent.createChooser(s, null)); break;
            default: keeping = f; startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(kind).putExtra(Intent.EXTRA_TITLE, f.getName()), KEEP); } } catch (android.content.ActivityNotFoundException e) { say("No app on this device can do that with this kind of file."); } }).show();
    }

    // Files that come
    /** A plan to put under the drawing: a file, a picture, or a photo taken now. */
    private boolean pick(ValueCallback<Uri[]> to, WebChromeClient.FileChooserParams p) {
        if (picking != null) picking.onReceiveValue(null); picking = to; photo = null; boolean pictures = Arrays.toString(p.getAcceptTypes()).contains("image");
        Intent files = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), ask = Intent.createChooser(files, pictures ? "The plan" : "A file");
        if (pictures && Build.VERSION.SDK_INT >= 29) { ContentValues v = new ContentValues(); v.put(MediaStore.Images.Media.DISPLAY_NAME, "Floor plan " + System.currentTimeMillis() + ".jpg"); v.put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg"); try { photo = getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v); } catch (RuntimeException e) { photo = null; }
            if (photo != null) ask.putExtra(Intent.EXTRA_INITIAL_INTENTS, new Intent[] {new Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, photo).addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION | Intent.FLAG_GRANT_READ_URI_PERMISSION)}); }
        try { startActivityForResult(ask, PICK); return true; } catch (android.content.ActivityNotFoundException e) { picking = null; return false; }
    }
    @Override protected void onActivityResult(int what, int ok, Intent back) {
        Uri u = ok == RESULT_OK && back != null ? back.getData() : null;
        if (what == PICK) { Uri got = u; if (ok == RESULT_OK && got == null) got = photo; if (photo != null && !photo.equals(got)) try { getContentResolver().delete(photo, null, null); } catch (RuntimeException ignored) { /* an empty entry stays */ } if (picking != null) picking.onReceiveValue(got == null ? null : new Uri[] {got}); picking = null; photo = null; }
        else if (what == OPEN && u != null) take(u);
        else if (what == KEEP && u != null && keeping != null) { try (OutputStream o = getContentResolver().openOutputStream(u, "wt")) { o.write(Files.readAllBytes(keeping.toPath())); run("storey.office.say(" + JSONObject.quote(keeping.getName() + " is kept.") + ")"); } catch (IOException | RuntimeException e) { say("It couldn’t be kept. " + e.getMessage()); } keeping = null; }
    }
    private void take(Uri u) {
        String name = "Project.storey"; try (Cursor c = getContentResolver().query(u, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) { if (c != null && c.moveToFirst() && c.getString(0) != null) name = c.getString(0); } catch (RuntimeException ignored) { /* it goes without a name */ }
        try { run("void storey.openText(" + JSONObject.quote(name) + ", " + JSONObject.quote(new String(all(getContentResolver().openInputStream(u), MOST), StandardCharsets.UTF_8)) + ")"); } catch (IOException | RuntimeException e) { say(name + " can’t be read."); }
    }
    /** A project out of a message or a file manager. It is taken in as a copy. */
    private void receive(Intent i) {
        if (i == null) return; Uri u = Intent.ACTION_VIEW.equals(i.getAction()) ? i.getData() : Intent.ACTION_SEND.equals(i.getAction()) ? (Uri) i.getParcelableExtra(Intent.EXTRA_STREAM) : null;
        if (u != null) { i.setAction(Intent.ACTION_MAIN); take(u); }
    }
    @Override protected void onNewIntent(Intent i) { super.onNewIntent(i); setIntent(i); receive(i); }
    @SuppressWarnings("deprecation") @Override public void onBackPressed() { if (!ready) { moveTaskToBack(true); return; } web.evaluateJavascript("storey.device.back()", v -> { if (!"true".equals(v)) moveTaskToBack(true); }); }
    /** The last change is written before the app sleeps. */
    @Override protected void onPause() { if (ready) web.evaluateJavascript("storey.office.keepNow(); storey.device.flush()", null); super.onPause(); }
    @Override protected void onDestroy() { root.removeAllViews(); web.destroy(); super.onDestroy(); }
}
