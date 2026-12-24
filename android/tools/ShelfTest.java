package io.github.techmines.storey;

import java.io.File;
import java.nio.file.Files;
import java.util.List;
import java.util.stream.Collectors;

/** The rules of the shelf, tried on any computer with Java. */
final class ShelfTest {
    static void is(Object a, Object b) { if (!String.valueOf(a).equals(String.valueOf(b))) throw new AssertionError(a + " is not " + b); }
    public static void main(String[] none) throws Exception {
        File place = Files.createTempDirectory("shelf").toFile(); Shelf s = new Shelf(new File(place, "projects"), new File(place, "deleted"));
        is(s.put("one", "Villa.storey", ""), "Villa.storey"); is(s.put("two", "Villa.storey", "Villa.storey"), "Villa.storey"); is(s.take("Villa.storey"), "two");
        is(s.put("second", "Villa.storey", null), "Villa 2.storey"); is(s.put("again", "Villa.storey", "Villa 2.storey"), "Villa 2.storey"); is(s.take("Villa.storey"), "two");
        is(s.put("three", "Lake house.storey", "Villa.storey"), "Lake house.storey"); is(names(s), "[Lake house.storey, Villa 2.storey]"); s.put("four", "lake House.storey", "Lake house.storey"); is(s.list().size(), 2); is(s.take("lake House.storey"), "four");
        s.drop("Villa 2.storey"); is(s.list().size(), 1); s.put("new", "Villa 2.storey", ""); s.back("Villa 2.storey"); is(s.list().size(), 3); s.drop("Villa 2.storey"); s.sweep(System.currentTimeMillis() + 1000); s.back("Villa 2.storey"); is(s.list().size(), 2);
        is(Shelf.clean("../../x.storey"), "x.storey"); is(Shelf.clean("x.pdf"), null); is(Shelf.clean(".storey"), null); is(Shelf.clean("घर, नया.storey"), "घर, नया.storey"); is(s.take("../deleted/x.storey"), null);
        try { s.put("x", "/", ""); throw new AssertionError("a path was taken"); } catch (java.io.IOException right) { /* refused */ }
        try (var all = Files.walk(place.toPath())) { all.sorted(java.util.Comparator.reverseOrder()).forEach(p -> p.toFile().delete()); } System.out.println("the shelf keeps its rules");
    }
    static List<String> names(Shelf s) { return s.list().stream().map(File::getName).sorted().collect(Collectors.toList()); }
}
