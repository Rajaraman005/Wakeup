import java.util.Base64

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.raja.wakeup"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.raja.wakeup"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        val dartDefinesString = project.findProperty("dart-defines") as? String ?: ""
        val dartDefines = dartDefinesString.split(",").associate {
            if (it.isNotEmpty()) {
                val decoded = String(Base64.getDecoder().decode(it))
                val pair = decoded.split("=")
                if (pair.size >= 2) pair[0] to pair[1] else "" to ""
            } else "" to ""
        }

        var mapsApiKey = dartDefines["MAPS_API_KEY"] ?: project.findProperty("MAPS_API_KEY") as? String ?: ""
        if (mapsApiKey.isEmpty()) {
            val envFile = file("../../.env")
            if (envFile.exists()) {
                envFile.forEachLine { line ->
                    if (line.startsWith("MAPS_API_KEY=")) {
                        mapsApiKey = line.substringAfter("MAPS_API_KEY=").trim()
                    }
                }
            }
        }
        manifestPlaceholders["MAPS_API_KEY"] = mapsApiKey
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}
