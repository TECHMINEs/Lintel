pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "Lintel"

// The engine, the same screens drawn on a computer, and the app built from open source parts. None of them needs Google's SDK.
include(":core", ":desk", ":apk")

// The app itself needs Google's Android SDK, whose licence you accept when Android Studio installs it.
val sdk = listOfNotNull(System.getenv("ANDROID_HOME"), System.getenv("ANDROID_SDK_ROOT"), file("local.properties").takeIf { it.exists() }?.readLines()?.firstOrNull { it.startsWith("sdk.dir=") }?.removePrefix("sdk.dir=")).firstOrNull { File(it).isDirectory }
if (sdk != null) include(":app") else logger.lifecycle("No Android SDK found, so only the engine and the screens are built. See INSTALL.md.")
