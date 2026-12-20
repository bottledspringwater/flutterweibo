import com.android.build.api.variant.FilterConfiguration
import com.android.build.api.variant.VariantOutputConfiguration
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.flutterweibo.app"
    compileSdk = 37 // Required by flutter_local_notifications; min/target remain unchanged.
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.flutterweibo.app"
        minSdk = 29 // Android 10; applies to Debug, Profile, and Release.
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = Regex("""^(\d+\.\d+)\.0(?=-|$)""").replace(flutter.versionName, "$1")
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Uses local release keystore when android/key.properties is present;
            // falls back to debug signing so open-source forks build out of the box.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Flutter's legacy applicationVariants callback otherwise overwrites split codes.
extra["force-version-code-ignoring-abi"] = true

androidComponents {
    onVariants { variant ->
        val baseBuild = flutter.versionCode
        variant.outputs.forEach { output ->
            val abi = if (output.outputType == VariantOutputConfiguration.OutputType.SINGLE) {
                null
            } else {
                output.filters.singleOrNull { it.filterType == FilterConfiguration.FilterType.ABI }
                    ?.identifier
            }
            val abiOffset = when (abi) {
                null -> 0
                "armeabi-v7a" -> 1
                "arm64-v8a" -> 2
                "x86" -> 3
                "x86_64" -> 4
                else -> error("Unknown APK ABI: $abi")
            }
            output.versionCode.set(baseBuild * 1000 + abiOffset)
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Supplied at runtime by video_player_android 2.12.2.
    compileOnly("androidx.media3:media3-exoplayer:1.9.2")
    compileOnly("androidx.media3:media3-common:1.9.2")

    testImplementation("junit:junit:4.13.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    // Embedded Chromium network stack (HTTP/2, QUIC, Brotli) without Play Services.
    implementation("org.chromium.net:cronet-embedded:143.7445.0")
}
