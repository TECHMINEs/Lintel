plugins { kotlin("jvm"); kotlin("plugin.compose"); id("org.jetbrains.compose") }
kotlin { jvmToolchain(21); sourceSets.main { kotlin.srcDir("../ui/src/main/kotlin") } }
dependencies { implementation(project(":core")); implementation(compose.desktop.currentOs); implementation(compose.material3) }

/** `read` prints what the engine finds on a picture, for Scripts/exam.py. `shots` draws the screens into a folder. */
tasks.register<JavaExec>("shots") { classpath = sourceSets.main.get().runtimeClasspath; mainClass.set("lintel.desk.ShotsKt"); args(providers.gradleProperty("folder").getOrElse("build/shots")) }
