import java.io.File
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

val keystoreProperties = Properties()
val localKeyProperties = rootProject.file("key.properties")
val externalKeyProperties =
    File(System.getProperty("user.home"), ".speedygo/signing/driver_app.key.properties")
val keyPropertiesFile =
    when {
        localKeyProperties.exists() -> localKeyProperties
        externalKeyProperties.exists() -> externalKeyProperties
        else -> null
    }
if (keyPropertiesFile != null) {
    keystoreProperties.load(FileInputStream(keyPropertiesFile))
}

android {
    namespace = "com.speedygo.speedygo_driver_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.speedygo.speedygo_driver_app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keyPropertiesFile != null) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Never silently fall back to debug for release/AAB.
            val configured =
                keyPropertiesFile != null &&
                    !keystoreProperties.getProperty("storeFile").isNullOrBlank() &&
                    !keystoreProperties.getProperty("keyAlias").isNullOrBlank()
            if (!configured) {
                throw GradleException(
                    "Release signing is not configured. Place key.properties at " +
                        "android/key.properties or ~/.speedygo/signing/driver_app.key.properties " +
                        "(outside Git) pointing at the verified existing upload keystore. " +
                        "Do not create a replacement key.",
                )
            }
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}
