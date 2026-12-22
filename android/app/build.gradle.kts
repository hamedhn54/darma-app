plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

dependencies {
    implementation("androidx.core:core:1.15.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

val darmaKeystorePath = System.getenv("DARMA_KEYSTORE_PATH")
val darmaReleaseSigningConfigured = !darmaKeystorePath.isNullOrBlank()

android {
    namespace = "com.hamedhn.darma"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.hamedhn.darma"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (darmaReleaseSigningConfigured) {
            create("darmaRelease") {
                storeFile = file(darmaKeystorePath!!)
                storePassword = System.getenv("DARMA_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("DARMA_KEY_ALIAS")
                keyPassword = System.getenv("DARMA_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Use the persistent private key in CI when configured.
            // Debug signing is retained only as a temporary fallback until repository secrets are added.
            signingConfig = if (darmaReleaseSigningConfigured) {
                signingConfigs.getByName("darmaRelease")
            } else {
                signingConfigs.getByName("debug")
            }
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
