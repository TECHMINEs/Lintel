plugins { id("com.android.application"); kotlin("plugin.compose") }

android {
    namespace = "io.github.techmines.lintel"
    compileSdk = 36
    defaultConfig { applicationId = "io.github.techmines.lintel"; minSdk = 26; targetSdk = 36; versionCode = 1; versionName = "1.0" }
    buildFeatures { compose = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    // The screens are shared with the desk module, which draws and tests them on a computer.
    sourceSets["main"].kotlin.directories.add("../ui/src/main/kotlin")
}

dependencies {
    implementation(project(":core"))
    implementation(platform("androidx.compose:compose-bom:2026.12.00")); implementation("androidx.compose.foundation:foundation"); implementation("androidx.compose.ui:ui")
    implementation("androidx.activity:activity-compose:1.13.1"); implementation("androidx.lifecycle:lifecycle-viewmodel:2.11.1"); implementation("androidx.core:core:1.20.0")
}
