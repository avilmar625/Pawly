import java.util.Properties
import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("com.google.gms.google-services") apply false
}

// Only apply Google Services after the developer adds the local Firebase config.
val legacyFirebase = file("google-services.json")
if (listOf(legacyFirebase, file("src/debug/google-services.json"), file("src/release/google-services.json")).any { it.exists() }) {
    apply(plugin = "com.google.gms.google-services")
}

val localProperties = Properties().apply {
    val propertiesFile = rootProject.file("local.properties")
    if (propertiesFile.exists()) propertiesFile.inputStream().use { load(it) }
}

val releaseSigning = mapOf(
    "storeFile" to localProperties.getProperty("RELEASE_STORE_FILE"),
    "storePassword" to localProperties.getProperty("RELEASE_STORE_PASSWORD"),
    "keyAlias" to localProperties.getProperty("RELEASE_KEY_ALIAS"),
    "keyPassword" to localProperties.getProperty("RELEASE_KEY_PASSWORD")
)
val hasAnyReleaseSigningValue = releaseSigning.values.any { !it.isNullOrBlank() }
val hasCompleteReleaseSigning = releaseSigning.values.all { !it.isNullOrBlank() }
require(!hasAnyReleaseSigningValue || hasCompleteReleaseSigning) {
    "La firma release está incompleta. Configura RELEASE_STORE_FILE, RELEASE_STORE_PASSWORD, RELEASE_KEY_ALIAS y RELEASE_KEY_PASSWORD en local.properties, o elimina los cuatro."
}
val releaseKeystore = releaseSigning["storeFile"]?.let { rootProject.file(it) }
if (hasCompleteReleaseSigning) {
    require(releaseKeystore?.isFile == true) { "No se encuentra el keystore release indicado en local.properties." }
}

fun buildConfigString(name: String, fallbackName: String? = null): String {
    val rawValue = localProperties.getProperty(name)?.takeIf { it.isNotBlank() }
        ?: fallbackName?.let { localProperties.getProperty(it) }
        ?: ""
    val value = rawValue
        .replace("\\", "\\\\")
        .replace("\"", "\\\"")
    return "\"$value\""
}

android {
    namespace = "com.pawly.app"
    // Keep the compile SDK configurable for CI while defaulting to the current dependency requirement.
    compileSdk = providers.gradleProperty("pawlyCompileSdk").orNull?.toInt() ?: 37

    defaultConfig {
        applicationId = "com.pawly.app"
        minSdk = 26
        targetSdk = providers.gradleProperty("pawlyTargetSdk").orNull?.toInt() ?: 36
        versionCode = 1
        versionName = "1.0.0"
        buildConfigField("String", "CLOUDINARY_CLOUD_NAME", buildConfigString("CLOUDINARY_CLOUD_NAME"))

    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    signingConfigs {
        create("release") {
            if (hasCompleteReleaseSigning) {
                storeFile = releaseKeystore
                storePassword = releaseSigning["storePassword"]
                keyAlias = releaseSigning["keyAlias"]
                keyPassword = releaseSigning["keyPassword"]
            }
        }
    }

    buildTypes {
        getByName("debug") {
            applicationIdSuffix = ".dev"
            buildConfigField("String", "PAWLY_BACKEND_URL", "\"https://pawly-api-staging.alexvilarrubla619.workers.dev\"")
            // A short-lived Firebase PNV test token is read only from local.properties.
            // It is never embedded in release builds or committed to Git.
            buildConfigField("String", "FPNV_TEST_TOKEN", buildConfigString("FPNV_TEST_TOKEN"))
            buildConfigField("Boolean", "PHONE_VERIFICATION_PRODUCTION_ENABLED", "false")
        }
        getByName("release") {
            buildConfigField("String", "PAWLY_BACKEND_URL", "\"https://pawly-api.alexvilarrubla619.workers.dev\"")
            buildConfigField("String", "FPNV_TEST_TOKEN", "\"\"")
            buildConfigField("Boolean", "PHONE_VERIFICATION_PRODUCTION_ENABLED", "false")
            // CI remains unsigned. Local builds become signed when all four
            // RELEASE_* values are supplied in the developer's local.properties.
            if (hasCompleteReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.09.00"))
    androidTestImplementation(platform("androidx.compose:compose-bom:2026.09.00"))

    implementation("androidx.core:core-ktx:1.19.1")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.11.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.0")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.navigation:navigation-compose:2.10.2")


    implementation(platform("com.google.firebase:firebase-bom:35.1.0"))
    implementation("com.google.firebase:firebase-messaging")
    implementation("com.google.firebase:firebase-appcheck")
    debugImplementation("com.google.firebase:firebase-appcheck-debug")
    releaseImplementation("com.google.firebase:firebase-appcheck-playintegrity")
    implementation("com.google.firebase:firebase-pnv:17.0.0")

    debugImplementation("androidx.compose.ui:ui-tooling")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")

    // Firebase community backend (Authentication and Firestore; no Firebase Storage).
    implementation("com.google.firebase:firebase-auth")
    implementation("com.google.firebase:firebase-firestore")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-play-services:1.10.2")
    implementation("androidx.credentials:credentials:1.3.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.3.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.1.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    // Native OpenStreetMap view: no Google Maps API key or external JavaScript CDN required.
    implementation("org.osmdroid:osmdroid-android:6.1.20")
    implementation("io.coil-kt.coil3:coil-compose:3.3.0")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.3.0")
}

// Validate the same variant-specific input selected by the Google Services plugin.
tasks.matching { it.name in setOf("processDebugGoogleServices", "processReleaseGoogleServices") }.configureEach {
    doFirst {
        val release = name == "processReleaseGoogleServices"
        val variant = if (release) "release" else "debug"
        val config = project.file("src/$variant/google-services.json").takeIf { it.isFile } ?: legacyFirebase
        require(config.isFile) { "Missing Firebase configuration for $variant." }
        val data = JsonSlurper().parse(config) as Map<*, *>
        val id = (data["project_info"] as? Map<*, *>)?.get("project_id") as? String
        require(!id.isNullOrBlank() && (id == "pawly-83dca") == release) { "Wrong Firebase project for $variant." }
    }
}
