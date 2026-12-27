plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val edition = file("../../lib/design_system/edition.dart").readText().substringAfter("'").substringBefore("'")
require(edition in setOf("classic", "refreshed", "reimagined"))
android {
    buildFeatures { resValues = true }
    namespace = "com.frezzdev.flowly"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.frezzdev.flowly.$edition"
        resValue("string", "app_name", "FlowLy " + edition.replaceFirstChar { it.uppercaseChar() })
        resValue("color", "flowly_brand", when (edition) {
            "refreshed" -> "#B49AFF"
            "reimagined" -> "#C8FF56"
            else -> "#F5F5F5"
        })
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val signingPath = System.getenv("FLOWLY_KEYSTORE")
    if (signingPath != null) signingConfigs.create("distribution") {
        storeFile = file(signingPath)
        storePassword = System.getenv("KEYSTORE_PASSWORD")
        keyAlias = System.getenv("KEY_ALIAS")
        keyPassword = System.getenv("KEY_PASSWORD")
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (signingPath == null) "debug" else "distribution")
                proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}
