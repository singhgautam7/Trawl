import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // Kotlin comes from AGP 9 (android.builtInKotlin=true), as Kuber.
    id("org.jetbrains.kotlin.plugin.serialization")
    id("com.google.devtools.ksp")
    id("androidx.room")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) keystoreProperties.load(FileInputStream(keystorePropertiesFile))

android {
    namespace = "com.grs.trawl"
    // Some AndroidX libraries need 37 to compile. The app still targets 36.
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures { buildConfig = true }

    defaultConfig {
        applicationId = "com.grs.trawl"
        minSdk = 29
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        // Package only the ABIs Flutter is building (`--target-platform`), as Kuber.
        // Needs `disable-abi-filtering=true` in gradle.properties.
        val abiFor = mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
        val abis = (project.findProperty("target-platform") as String?)
            ?.split(",")?.mapNotNull { abiFor[it.trim()] }?.takeIf { it.isNotEmpty() } ?: abiFor.values.toList()
        ndk {
            abiFilters.clear()
            // `--split-per-abi` does its own filtering, and the two can't be combined.
            if (project.findProperty("split-per-abi") != "true") abiFilters += abis
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = file(keystoreProperties.getProperty("storeFile"))
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Debug keys until key.properties exists, so a release build can be measured and tried.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }

    packaging { jniLibs { useLegacyPackaging = true } }
    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            all {
                it.maxParallelForks = 2
                it.maxHeapSize = "1g"
            }
        }
    }
}

kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }

room { schemaDirectory("$projectDir/schemas") }

flutter { source = "../.." }

// Unit tests read the merged assets, which Flutter fills in a task Gradle doesn't know they need.
tasks.matching { it.name.contains("UnitTest") }.configureEach {
    if (name.contains("Debug")) dependsOn("copyFlutterAssetsDebug")
}

dependencies {
    val coroutines = "1.11.0"
    val room = "2.8.5"
    val media3 = "1.11.2"
    val okhttp = "5.5.1"
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:$coroutines")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    implementation("com.squareup.okhttp3:okhttp:$okhttp")
    implementation("com.squareup.okhttp3:okhttp-dnsoverhttps:$okhttp")
    implementation("androidx.room:room-runtime:$room")
    implementation("androidx.room:room-ktx:$room")
    ksp("androidx.room:room-compiler:$room")
    implementation("androidx.datastore:datastore-preferences:1.3.0")
    implementation("androidx.work:work-runtime-ktx:2.12.0")
    implementation("androidx.webkit:webkit:1.18.0")
    // One native library per ABI. minSdk 28 or newer.
    val torrent = "2.1.0-39"
    implementation("org.libtorrent4j:libtorrent4j:$torrent")
    implementation("org.libtorrent4j:libtorrent4j-android-arm64:$torrent")
    implementation("org.libtorrent4j:libtorrent4j-android-arm:$torrent")
    implementation("org.libtorrent4j:libtorrent4j-android-x86_64:$torrent")
    implementation("androidx.documentfile:documentfile:1.1.0")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-exoplayer-dash:$media3")
    implementation("androidx.media3:media3-transformer:$media3")
    implementation("androidx.media3:media3-muxer:$media3")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
    testImplementation("androidx.test:core-ktx:1.6.1")
    testImplementation("com.squareup.okhttp3:mockwebserver3:$okhttp")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:$coroutines")
    // integration_test holds the debug app at runner 1.3, and instrumented tests must use the app's version.
    constraints { debugImplementation("androidx.test:runner:1.6.2") }
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:$coroutines")
}
