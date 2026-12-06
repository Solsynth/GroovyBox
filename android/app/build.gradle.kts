import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Written by CI from the publisher keystore secrets; absent on a developer
// machine, where the release build falls back to the debug key so
// `flutter run --release` keeps working.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Optional root `.env` file (git-ignored) for local builds: reads
// APPLE_MUSIC_DEVELOPER_TOKEN so Android picks it up without extra flags.
val envProperties = Properties()
val rootEnvFile = rootProject.file("../.env")
if (rootEnvFile.exists()) {
    envProperties.load(FileInputStream(rootEnvFile))
}
val appleMusicDeveloperToken = (
    envProperties.getProperty("APPLE_MUSIC_DEVELOPER_TOKEN")
        ?: System.getenv("APPLE_MUSIC_DEVELOPER_TOKEN")
        ?: ""
).trim().removeSurrounding("\"").removeSurrounding("'")

// Apple's MusicKit for Android AARs. They live in the music_kit plugin
// directory, but a library module cannot consume local .aar files directly,
// so the application packages them. The plugin reaches the SDK through
// reflection and needs no compile-time dependency.
// Override the location with -Pmusickit.android.libs=/path/to/aars or the
// MUSICKIT_ANDROID_LIBS environment variable.
val musicKitLibsDir = (findProperty("musickit.android.libs") as String?)
    ?: System.getenv("MUSICKIT_ANDROID_LIBS")
    ?: rootProject.file("../packages/music_kit/android/libs").absolutePath

android {
    namespace = "dev.solsynth.rhythmBox"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.solsynth.rhythmBox"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appleMusicDeveloperToken"] = appleMusicDeveloperToken
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = keystoreProperties["storeFile"]?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // A published build must be signed with the publisher key: an APK
            // signed with the debug key cannot be updated by one that is not,
            // so the first store build would otherwise be a dead end.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        jniLibs {
            // Apple's MusicKit AAR loads its .so files from the extracted
            // native library directory; their own sdk-test-app sets this.
            useLegacyPackaging = true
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
    implementation(
        fileTree(
            mapOf(
                "dir" to musicKitLibsDir,
                "include" to listOf("*.aar"),
            ),
        ),
    )
    // A local AAR carries no POM, so its declared dependencies are not
    // resolved automatically. Apple's sdk-test-app lists Gson for the
    // playback SDK's JSON models; the Flutter plugin graph does not
    // otherwise guarantee it.
    implementation("com.google.code.gson:gson:2.11.0")
    // shared_preferences_android -> preference pins AppCompat 1.1.0 (2019).
    // The MusicKit auth activities extend AppCompatActivity, and Apple's own
    // sample builds against 1.7.0.
    implementation("androidx.appcompat:appcompat:1.7.0")
}
