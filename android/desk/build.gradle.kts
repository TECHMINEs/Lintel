plugins { kotlin("jvm"); kotlin("plugin.compose"); id("org.jetbrains.compose") }
kotlin { jvmToolchain(21); sourceSets.main { kotlin.srcDir("../ui/src/main/kotlin") } }
dependencies { implementation(project(":core")); implementation(compose.desktop.currentOs); testImplementation(compose.desktop.uiTestJUnit4); testImplementation(kotlin("test-junit")) }
tasks.test { testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL; events("failed", "passed") } }

/** `read` prints what the engine finds on a picture, for Scripts/exam.py. `shots` draws the screens into a folder. */
tasks.register<JavaExec>("shots") { classpath = sourceSets.main.get().runtimeClasspath; mainClass.set("lintel.desk.ShotsKt"); args(providers.gradleProperty("folder").getOrElse("build/shots")) }
/** Writes a program that reads pictures, for `python3 Scripts/exam.py pictures android/desk/build/read --pictures 160`. */
tasks.register("reader") {
    val classes = sourceSets.main.get().runtimeClasspath; val to = layout.buildDirectory.file("read"); inputs.files(classes); outputs.file(to)
    doLast { val f = to.get().asFile; f.writeText("#!/bin/sh\nexec java -Djava.awt.headless=true -Xmx3g -cp '${classes.asPath}' lintel.desk.ReadKt \"$@\"\n"); f.setExecutable(true)
        File(f.parentFile, "whole").also { w -> w.writeText(f.readText().replace("ReadKt", "Whole")); w.setExecutable(true) } }
}
