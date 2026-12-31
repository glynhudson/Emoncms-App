import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val envKeystorePath = System.getenv("ANDROID_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
val envStorePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")?.takeIf { it.isNotBlank() }
val envKeyAlias = System.getenv("ANDROID_KEY_ALIAS")?.takeIf { it.isNotBlank() }
val envKeyPassword = System.getenv("ANDROID_KEY_PASSWORD")?.takeIf { it.isNotBlank() }

val resolvedStoreFilePath = envKeystorePath ?: keystoreProperties.getProperty("storeFile")
val resolvedStorePassword = envStorePassword ?: keystoreProperties.getProperty("storePassword")
val resolvedKeyAlias = envKeyAlias ?: keystoreProperties.getProperty("keyAlias")
val resolvedKeyPassword = envKeyPassword ?: keystoreProperties.getProperty("keyPassword")

val resolvedStoreFile = resolvedStoreFilePath?.let { path ->
    val direct = file(path)
    if (direct.exists()) direct else rootProject.file(path)
}

val hasReleaseSigning = resolvedStoreFile != null &&
    resolvedStoreFile.exists() &&
    !resolvedStorePassword.isNullOrBlank() &&
    !resolvedKeyAlias.isNullOrBlank() &&
    !resolvedKeyPassword.isNullOrBlank()

val allowDebugReleaseSigning =
    System.getenv("ALLOW_DEBUG_RELEASE_SIGNING")?.equals("true", ignoreCase = true) == true

android {
    namespace = "org.emoncms.myapps"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Package name for the OpenEnergyMonitor Google Play Store listing.
        applicationId = "org.openenergymonitor.emoncms"
        minSdk = 23
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = resolvedStoreFile
                storePassword = resolvedStorePassword
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )

            // Require release signing credentials by default so releases cannot silently ship
            // debug-signed binaries. Set ALLOW_DEBUG_RELEASE_SIGNING=true only for PR/local tests.
            signingConfig = when {
                hasReleaseSigning -> signingConfigs.getByName("release")
                allowDebugReleaseSigning -> signingConfigs.getByName("debug")
                else -> null
            }
        }
    }
}

gradle.taskGraph.whenReady {
    val buildingRelease = allTasks.any {
        val n = it.name.lowercase()
        n.contains("release") && (n.contains("assemble") || n.contains("bundle") || n.contains("package"))
    }
    if (buildingRelease && !hasReleaseSigning && !allowDebugReleaseSigning) {
        throw GradleException(
            "Release signing keystore is not configured. Provide ANDROID_KEYSTORE_* secrets or android/key.properties, " +
                "or set ALLOW_DEBUG_RELEASE_SIGNING=true explicitly for non-release test builds."
        )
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
