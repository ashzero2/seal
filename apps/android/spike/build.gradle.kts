plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "app.seal.spike"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.seal.spike"
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        versionName = "0.0.1"
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true }
    // libSealJNI.so (the shared Swift core) is staged here by apps/android/swift/jni.sh.
    sourceSets["main"].jniLibs.srcDir("$rootDir/swift/.build-android/jniLibs")
    defaultConfig { ndk { abiFilters += "arm64-v8a" } }
    ndkVersion = "30.0.16248370"  // lets AGP strip libc++_shared.so
    // Compressed native libs: ICU's 34 MB data table inside libSealJNI.so compresses ~3:1.
    packaging { jniLibs { useLegacyPackaging = true } }
}

dependencies {
    implementation(project(":editor"))
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.compose.ui:ui:1.10.5")
    implementation("androidx.compose.foundation:foundation:1.10.5")
}
