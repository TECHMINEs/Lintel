import com.android.apksig.ApkSigner
import com.android.apksig.ApkVerifier
import org.jetbrains.kotlin.gradle.plugin.KotlinPlatformType
import java.security.KeyStore
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.util.zip.*

/*
 * The same app as :app, made without Google's SDK.
 *
 * Android Studio's way needs the Android SDK and its licence. Each step can also be done with parts that are published as open source:
 * aapt2 for the resources, D8 for the code and apksig for the signature, from Google under Apache 2.0 and BSD, and Android 16's own
 * framework built by Robolectric from the open source code under Apache 2.0. Run ./gradlew :apk:apk
 */
buildscript { dependencies { classpath("com.android.tools.build:apksig:9.5.3") } }
plugins { kotlin("jvm"); kotlin("plugin.compose") }

val lowest = 26; val target = 36; val id = "io.github.techmines.lintel"
val system = System.getProperty("os.name").lowercase().let { if ("mac" in it) "osx" else if ("win" in it) "windows" else "linux" }

fun parts(name: String) = configurations.create(name) { isCanBeConsumed = false }
val framework = parts("framework"); val aapt = parts("aapt"); val dexer = parts("dexer")
val phone = parts("phone").apply {
    attributes {
        attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage.JAVA_RUNTIME)); attribute(Category.CATEGORY_ATTRIBUTE, objects.named(Category.LIBRARY))
        attribute(TargetJvmEnvironment.TARGET_JVM_ENVIRONMENT_ATTRIBUTE, objects.named(TargetJvmEnvironment.ANDROID)); attribute(KotlinPlatformType.attribute, KotlinPlatformType.androidJvm)
    }
}

dependencies {
    framework("org.robolectric:android-all:16-robolectric-13921718-2"); aapt("com.android.tools.build:aapt2:9.5.3-16666295:$system"); dexer("com.android.tools:r8:9.6.3")
    phone(project(":core")); phone(platform("androidx.compose:compose-bom:2026.12.00")); phone("androidx.compose.foundation:foundation"); phone("androidx.compose.ui:ui")
    phone("androidx.activity:activity-compose:1.13.1"); phone("androidx.lifecycle:lifecycle-viewmodel:2.11.1"); phone("androidx.core:core:1.20.0")
}

interface Tools { @get:Inject val run: ExecOperations; @get:Inject val files: FileSystemOperations; @get:Inject val zips: ArchiveOperations }
val tools = objects.newInstance<Tools>(); val made = layout.buildDirectory

/** Android libraries come as archives of code, resources and a manifest. */
val unpack = tasks.register("unpack") {
    val from = files(phone); val compiler = files(aapt); val to = made.dir("libraries"); val bin = made.dir("tools"); inputs.files(from, compiler); outputs.dirs(to, bin)
    doLast {
        tools.files.delete { delete(to, bin) }; to.get().asFile.mkdirs()
        for (f in from) if (f.extension == "aar") tools.files.copy { from(tools.zips.zipTree(f)); into(to.get().dir(f.nameWithoutExtension)) } else tools.files.copy { from(f); into(to.get().dir(f.nameWithoutExtension)); rename { "classes.jar" } }
        tools.files.copy { from(tools.zips.zipTree(compiler.singleFile)); into(bin) }; bin.get().asFile.listFiles()!!.forEach { it.setExecutable(true) }
    }
}

/** Puts the resources of the app and its libraries into one table, and gives every one its number. */
val resources = tasks.register("resources") {
    dependsOn(unpack); val app = file("../app/src/main"); val libraries = made.dir("libraries"); val out = made.dir("resources"); val sources = made.dir("generated"); inputs.dir(app.resolve("res")); inputs.file(app.resolve("AndroidManifest.xml")); inputs.dir(libraries); inputs.files(framework); outputs.dirs(out, sources)
    doLast {
        val bin = made.dir("tools").get().asFile.listFiles()!!.first { it.name.startsWith("aapt2") }.path; val dir = out.get().asFile; tools.files.delete { delete(out, sources) }; dir.mkdirs(); sources.get().asFile.mkdirs()
        val all = libraries.get().asFile.listFiles()!!.sortedBy { it.name }; val tables = ArrayList<String>()
        for (d in all.map { it.resolve("res") } + app.resolve("res")) if (d.isDirectory && d.walk().any { it.isFile }) { val z = dir.resolve("${tables.size}.zip"); tools.run.exec { commandLine(bin, "compile", "--dir", d.path, "-o", z.path) }; tables.add(z.path) }
        // Android Studio takes the app's name from the build file. Here it is written into the manifest.
        val manifest = dir.resolve("AndroidManifest.xml").also { it.writeText(app.resolve("AndroidManifest.xml").readText().replace("<manifest ", "<manifest package=\"$id\" ").replace("\${applicationId}", id)) }
        val packages = all.mapNotNull { d -> d.resolve("AndroidManifest.xml").takeIf { it.exists() }?.readText()?.let { Regex("package=\"([^\"]+)\"").find(it)?.groupValues?.get(1) } }.distinct()
        tools.run.exec { commandLine(listOf(bin, "link", "-o", dir.resolve("base.apk").path, "-I", framework.singleFile.path, "--manifest", manifest.path, "--java", sources.get().asFile.path, "--extra-packages", packages.joinToString(":"), "--auto-add-overlay", "--min-sdk-version", "$lowest", "--target-sdk-version", "$target", "--version-code", "1", "--version-name", "1.0") + tables.flatMap { listOf("-R", it) }) }
    }
}

val libraries = fileTree(made.dir("libraries")) { include("*/classes.jar", "*/libs/*.jar"); builtBy(unpack) }
kotlin { jvmToolchain(21); compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }; sourceSets.main { kotlin.srcDirs("../ui/src/main/kotlin", "../app/src/main/kotlin") } }
java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17; sourceSets.main { java.srcDir(files(made.dir("generated")).builtBy(resources)) } }
dependencies { compileOnly(files(framework)); compileOnly(libraries) }
tasks.compileKotlin { dependsOn(resources) }

// The finished app is also started and worked in tests, on Android 16's own framework, by Robolectric.
dependencies { testImplementation("org.robolectric:robolectric:4.16.1"); testImplementation("junit:junit:4.13.2"); testImplementation(kotlin("test-junit")); testImplementation(libraries); testImplementation(files(framework)) }
val trial = parts("trial").apply { isTransitive = false }
dependencies { trial("androidx.test:monitor:1.8.0@aar"); testRuntimeOnly(fileTree(made.dir("trial")) { include("classes.jar"); builtBy("unpackTrial") }) }
tasks.register("unpackTrial") { val from = files(trial); val to = made.dir("trial"); inputs.files(from); outputs.dir(to); doLast { tools.files.delete { delete(to) }; tools.files.copy { from(tools.zips.zipTree(from.singleFile)); into(to) } } }
val setting = tasks.register("setting") {
    dependsOn(resources); val out = made.dir("setting"); val jars = made.dir("framework"); inputs.files(framework); outputs.dirs(out, jars)
    doLast {
        // Robolectric looks for the first edition of the file by name. This is a later one of the same framework.
        tools.files.copy { from(framework); into(jars); rename { it.replace(Regex("-\\d(?=\\.jar$)"), "") } }
        out.get().asFile.resolve("com/android/tools").also { it.mkdirs() }.resolve("test_config.properties").writeText("android_merged_manifest=${made.file("resources/AndroidManifest.xml").get()}\nandroid_resource_apk=${made.file("resources/base.apk").get()}\nandroid_custom_package=$id\n")
    }
}
sourceSets.test { runtimeClasspath += files(made.dir("setting")).builtBy(setting) }
tasks.test {
    dependsOn(setting); maxHeapSize = "3g"; forkEvery = 1; jvmArgs(listOf("java.lang", "java.io", "java.util", "java.nio", "java.net").map { "--add-opens=java.base/$it=ALL-UNNAMED" }); javaLauncher = javaToolchains.launcherFor { languageVersion = JavaLanguageVersion.of(21) }
    systemProperty("robolectric.offline", "true"); systemProperty("robolectric.dependency.dir", made.dir("framework").get().asFile.path); systemProperty("robolectric.usePreinstrumentedJars", "false"); systemProperty("robolectric.pixelCopyRenderMode", "hardware")
    systemProperty("shots", providers.gradleProperty("folder").getOrElse(made.dir("shots").get().asFile.path))
    testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL; events("failed", "passed"); showStandardStreams = true }
}

/** Turns the code into what Android runs. */
val dex = tasks.register("dex") {
    val code = files(tasks.jar, libraries); val out = made.dir("dex"); inputs.files(code, framework, dexer); outputs.dir(out)
    val java = javaToolchains.launcherFor { languageVersion = JavaLanguageVersion.of(21) }
    doLast {
        tools.files.delete { delete(out) }; out.get().asFile.mkdirs()
        tools.run.exec { commandLine(listOf(java.get().executablePath.asFile.path, "-Xmx2g", "-cp", dexer.asPath, "com.android.tools.r8.D8", "--release", "--min-api", "$lowest", "--lib", framework.singleFile.path, "--lib", java.get().metadata.installationPath.asFile.path, "--output", out.get().asFile.path) + code.files.filter { it.exists() }.map { it.path }) }
    }
}

/** A key that says who built a test version. It is made on this computer, stays in the build folder and is never for the Play Store. */
val key = tasks.register("key") {
    val out = made.file("test.keystore"); outputs.file(out); val java = javaToolchains.launcherFor { languageVersion = JavaLanguageVersion.of(21) }
    onlyIf { !out.get().asFile.exists() }
    doLast { tools.run.exec { commandLine(java.get().metadata.installationPath.file("bin/keytool").asFile.path, "-genkeypair", "-keystore", out.get().asFile.path, "-storepass", "android", "-keypass", "android", "-alias", "androiddebugkey", "-dname", "CN=Android Debug,O=Android,C=US", "-keyalg", "RSA", "-keysize", "2048", "-validity", "10950"); standardOutput = System.out } }
}

tasks.register("apk") {
    group = "build"; description = "Builds and signs Lintel.apk without the Android SDK."; dependsOn(resources, dex, key)
    val base = made.file("resources/base.apk"); val code = made.dir("dex"); val store = made.file("test.keystore"); val out = made.file("Lintel.apk"); inputs.files(base, code, store); outputs.file(out)
    doLast {
        val plain = made.file("unsigned.apk").get().asFile
        ZipOutputStream(plain.outputStream().buffered()).use { z ->
            ZipFile(base.get().asFile).use { b -> for (e in b.entries()) { val data = b.getInputStream(e).readBytes(); z.putNextEntry(ZipEntry(e.name).also { n -> n.time = 0; if (e.method == ZipEntry.STORED) { n.method = ZipEntry.STORED; n.size = e.size; n.crc = e.crc } }); z.write(data) } }
            for (f in code.get().asFile.listFiles()!!.sortedBy { it.name.length * 1000 + it.name.last().code }.filter { it.extension == "dex" }) { z.putNextEntry(ZipEntry(f.name).also { it.time = 0 }); f.inputStream().use { it.copyTo(z) } }
        }
        val keys = KeyStore.getInstance(store.get().asFile, "android".toCharArray())
        val signer = ApkSigner.SignerConfig.Builder("test", keys.getKey("androiddebugkey", "android".toCharArray()) as PrivateKey, listOf(keys.getCertificate("androiddebugkey") as X509Certificate)).build()
        ApkSigner.Builder(listOf(signer)).setInputApk(plain).setOutputApk(out.get().asFile).setMinSdkVersion(lowest).build().sign(); plain.delete()
        val v = ApkVerifier.Builder(out.get().asFile).setMinCheckedPlatformVersion(lowest).build().verify(); check(v.isVerified) { v.errors.joinToString() }
        println("${out.get().asFile} ${out.get().asFile.length() / 1024} KB, signature checked, schemes ${listOf(v.isVerifiedUsingV2Scheme, v.isVerifiedUsingV3Scheme)}")
    }
}
