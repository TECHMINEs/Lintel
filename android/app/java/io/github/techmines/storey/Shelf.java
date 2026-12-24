package io.github.techmines.storey;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;

/** The projects on this device: one file each in one folder. The same rules as in the app for iPad and iPhone (mac/Sources/StoreyCore/Library.swift). */
final class Shelf {
    final File folder, bin;
    Shelf(File folder, File bin) { this.folder = folder; this.bin = bin; }

    /** A name is a name and never a path, and it always ends in .storey. */
    static String clean(String raw) {
        if (raw == null) return null;
        String s = raw.replaceAll("[\\p{Cntrl}/:\\\\]", "").replaceAll("^[. ]+|[. ]+$", "");
        return s.toLowerCase(java.util.Locale.ROOT).endsWith(".storey") && s.length() > 7 && s.getBytes(StandardCharsets.UTF_8).length <= 200 ? s : null;
    }
    File file(String raw) { String n = clean(raw); if (n == null) return null; File f = new File(folder, n); return f.isFile() ? f : null; }
    /** The first name that is free: Villa, Villa 2, Villa 3. Its own old name counts as free. */
    private String free(String name, String own) {
        String base = name.substring(0, name.length() - 7), t = name;
        for (int n = 2; !t.equalsIgnoreCase(own) && new File(folder, t).exists(); n++) t = base + " " + n + ".storey";
        return t;
    }
    /** Writes a project and says under which name. It follows the project's own name, but never takes the place of another one. */
    String put(String text, String raw, String old) throws IOException {
        String want = clean(raw); if (want == null) throw new IOException("This name can’t be used.");
        Files.createDirectories(folder.toPath());
        File was = file(old); String own = was == null ? null : was.getName(), name = free(want, own);
        File beside = new File(folder, ".writing");
        try (FileOutputStream o = new FileOutputStream(beside)) { o.write(text.getBytes(StandardCharsets.UTF_8)); o.getFD().sync(); }
        // The new file is there and whole before the old one goes.
        Files.move(beside.toPath(), new File(folder, name).toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        if (was != null && !own.equals(name) && was.exists() && !Files.isSameFile(was.toPath(), new File(folder, name).toPath())) was.delete();
        return name;
    }
    List<File> list() { List<File> all = new ArrayList<>(); File[] f = folder.listFiles(); if (f != null) for (File x : f) if (x.isFile() && x.getName().equals(clean(x.getName()))) all.add(x); return all; }
    String take(String raw) throws IOException { File f = file(raw); return f == null ? null : new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8); }
    void drop(String raw) throws IOException { File f = file(raw); if (f == null) return; Files.createDirectories(bin.toPath()); File to = new File(bin, f.getName()); Files.move(f.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING); to.setLastModified(System.currentTimeMillis()); }
    void back(String raw) throws IOException { String n = clean(raw); if (n == null) return; File f = new File(bin, n); if (f.isFile()) Files.move(f.toPath(), new File(folder, free(n, null)).toPath()); }
    void sweep(long before) { File[] f = bin.listFiles(); if (f != null) for (File x : f) if (x.lastModified() < before) x.delete(); }
}
