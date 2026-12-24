package io.github.techmines.storey;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

import android.app.AlertDialog;
import android.content.Intent;
import android.net.Uri;
import android.os.Looper;
import android.util.Base64;
import android.view.ViewGroup;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Map;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowWebView;

/** The app itself on Android 16's own framework: it starts, keeps projects, passes files on and takes them in. The page is tried elsewhere. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class AppTest {
    private final ActivityController<MainActivity> app = Robolectric.buildActivity(MainActivity.class);
    private WebView web; private ShadowWebView glass; private MainActivity a;
    private void open() { a = app.setup().get(); web = (WebView) ((ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0)).getChildAt(0); glass = shadowOf(web); glass.getWebViewClient().onPageFinished(web, "https://storey.invalid/"); }
    private void post(JSONObject m) throws Exception { Object hand = glass.getJavascriptInterface("storeyAndroid"); hand.getClass().getMethod("post", String.class).invoke(hand, m.toString()); shadowOf(Looper.getMainLooper()).idle(); }
    private static JSONObject m(Object... x) throws Exception { JSONObject o = new JSONObject(); for (int i = 0; i < x.length; i += 2) o.put((String) x[i], x[i + 1]); return o; }
    private String said() { return glass.getLastEvaluatedJavascript(); }
    private WebResourceResponse ask(String url) { return glass.getWebViewClient().shouldInterceptRequest(web, new WebResourceRequest() { public Uri getUrl() { return Uri.parse(url); } public boolean isForMainFrame() { return true; } public boolean isRedirect() { return false; } public boolean hasGesture() { return false; } public String getMethod() { return "GET"; } public Map<String, String> getRequestHeaders() { return Map.of(); } }); }

    @Test public void itStartsWithItsOwnPageAndNothingElse() throws Exception {
        open(); assertEquals("https://storey.invalid/", glass.getLastLoadedUrl()); String page = new String(ask("https://storey.invalid/").getData().readAllBytes(), StandardCharsets.UTF_8);
        assertTrue(page.contains("<head><script>globalThis.storeyDevice='phone'</script>")); assertTrue(page.length() > 1_500_000); assertEquals(403, ask("https://example.com/").getStatusCode()); assertEquals(403, ask("https://storey.invalid/other").getStatusCode()); assertNull(ask("blob:https://storey.invalid/x"));
        for (String p : a.getPackageManager().getPackageInfo(a.getPackageName(), android.content.pm.PackageManager.GET_PERMISSIONS).requestedPermissions == null ? new String[0] : a.getPackageManager().getPackageInfo(a.getPackageName(), android.content.pm.PackageManager.GET_PERMISSIONS).requestedPermissions) fail("asks for " + p);
    }
    @Test public void projectsAreKeptListedDeletedAndBroughtBack() throws Exception {
        open(); post(m("do", "put", "no", 1, "at", "", "name", "Villa \"A\".storey", "text", "{\"a\":\"घर\"}")); assertEquals("storey.device.wasPut(1, \"Villa \\\"A\\\".storey\")", said());
        File f = new File(a.getFilesDir(), "projects/Villa \"A\".storey"); assertEquals("{\"a\":\"घर\"}", Files.readString(f.toPath()));
        post(m("do", "take", "name", "Villa \"A\".storey", "start", true)); assertTrue(said(), said().startsWith("storey.device.took(\"Villa") && said().endsWith(", true)")); post(m("do", "take", "name", "Gone.storey")); assertEquals("storey.device.took(\"Gone.storey\", null, false)", said());
        post(m("do", "drop", "name", "Villa \"A\".storey")); assertEquals("storey.device.list([])", said()); post(m("do", "back", "name", "Villa \"A\".storey")); assertTrue(said().contains("\"size\":")); assertTrue(f.exists());
        post(m("do", "put", "no", 2, "name", "/", "text", "x")); assertTrue(said(), said().contains("can’t be saved here"));
    }
    @Test public void aDrawingCanBeLookedAtSharedOrKept() throws Exception {
        open(); post(m("do", "save", "name", "../Villa, A-01.pdf", "data", Base64.encodeToString("%PDF-1".getBytes(), Base64.NO_WRAP))); AlertDialog d = ShadowAlertDialog.getLatestAlertDialog(); assertEquals("Villa, A-01.pdf", String.valueOf(shadowOf(d).getTitle())); assertEquals(3, shadowOf(d).getItems().length);
        shadowOf(d).clickOnItem(0); Intent look = shadowOf(a).getNextStartedActivity(); assertEquals(Intent.ACTION_VIEW, look.getAction()); assertEquals("application/pdf", look.getType()); assertEquals("%PDF-1", new String(a.getContentResolver().openInputStream(look.getData()).readAllBytes()));
        post(m("do", "save", "name", "run.apk", "data", "AAAA")); assertEquals("other kinds of file are dropped", "Villa, A-01.pdf", String.valueOf(shadowOf(ShadowAlertDialog.getLatestAlertDialog()).getTitle()));
        post(m("do", "save", "name", "Villa.storey", "data", "AAAA")); assertEquals(2, shadowOf(ShadowAlertDialog.getLatestAlertDialog()).getItems().length); shadowOf(ShadowAlertDialog.getLatestAlertDialog()).clickOnItem(0); assertEquals(Intent.ACTION_CHOOSER, shadowOf(a).getNextStartedActivity().getAction());
    }
    @Test public void aProjectFromAMessageIsTakenIn() throws Exception {
        Uri u = Uri.parse("content://somewhere/42"); shadowOf(org.robolectric.RuntimeEnvironment.getApplication().getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream("{\"version\":2}".getBytes()));
        a = Robolectric.buildActivity(MainActivity.class, new Intent(Intent.ACTION_VIEW, u)).setup().get(); web = (WebView) ((ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0)).getChildAt(0); glass = shadowOf(web); assertNull("it waits for the page", said()); glass.getWebViewClient().onPageFinished(web, "x"); assertEquals("void storey.openText(\"Project.storey\", \"{\\\"version\\\":2}\")", said());
    }
    @Test public void lightAndDarkTurningAndSleeping() throws Exception { open(); post(m("do", "look", "dark", true)); post(m("do", "look", "dark", false)); post(m("do", "open")); assertEquals(Intent.ACTION_OPEN_DOCUMENT, shadowOf(a).getNextStartedActivityForResult().intent.getAction()); app.pause(); assertTrue(said().contains("flush")); app.resume(); a.onBackPressed(); glass.getWebViewClient().onRenderProcessGone(web, null); assertNotNull(a.findViewById(android.R.id.content)); app.pause().stop().destroy(); }
}
