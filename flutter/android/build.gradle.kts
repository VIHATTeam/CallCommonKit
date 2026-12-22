group = "vn.vihat.callcommonkit.flutter"
version = "1.0.1"

// Native CallCommonKit Android, same version as the iOS pin policy: exact version, from Maven Central.
val callCommonKitVersion = "1.0.1"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "vn.vihat.callcommonkit.flutter"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }


    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }

}


dependencies {
    // The Kotlin bridge, compiled (no source ships). `api`: GeneratedPluginRegistrant references the plugin class.
    api(files("libs/call_common_kit.jar"))
    // `api`: the host's Application calls setUp { config -> ... } with native types.
    api("one.omicx:callcommonkit:1.0.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}
