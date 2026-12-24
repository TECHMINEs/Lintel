package io.github.techmines.storey;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;

/** Lets another app read one file that somebody shares with it, and nothing else. */
public final class Given extends ContentProvider {
    static File place(android.content.Context c) { return new File(c.getCacheDir(), "given"); }
    static Uri uri(File f) { return new Uri.Builder().scheme("content").authority("io.github.techmines.storey.given").appendPath(f.getName()).build(); }
    static String kind(String name) {
        String e = name.substring(name.lastIndexOf('.') + 1).toLowerCase(java.util.Locale.ROOT);
        switch (e) { case "pdf": return "application/pdf"; case "png": return "image/png"; case "svg": return "image/svg+xml"; case "html": return "text/html"; case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"; case "dxf": return "image/vnd.dxf"; case "glb": return "model/gltf-binary"; default: return "application/octet-stream"; }
    }
    private File file(Uri u) { String n = u.getLastPathSegment(); return new File(place(getContext()), n == null ? "" : new File(n).getName()); }
    @Override public boolean onCreate() { return true; }
    @Override public String getType(Uri u) { return kind(file(u).getName()); }
    @Override public ParcelFileDescriptor openFile(Uri u, String mode) throws FileNotFoundException { return ParcelFileDescriptor.open(file(u), ParcelFileDescriptor.MODE_READ_ONLY); }
    @Override public Cursor query(Uri u, String[] want, String w, String[] a, String o) { File f = file(u); MatrixCursor c = new MatrixCursor(new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE}); c.addRow(new Object[] {f.getName(), f.length()}); return c; }
    @Override public Uri insert(Uri u, ContentValues v) { return null; }
    @Override public int delete(Uri u, String s, String[] a) { return 0; }
    @Override public int update(Uri u, ContentValues v, String s, String[] a) { return 0; }
}
