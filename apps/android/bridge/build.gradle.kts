plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "app.seal.core"
    compileSdk {
        version = release(libs.versions.compileSdk.get().toInt()) {
            minorApiLevel = libs.versions.compileSdkMinor.get().toInt()
        }
    }
    defaultConfig {
        minSdk = libs.versions.minSdk.get().toInt()
        consumerProguardFiles("consumer-rules.pro")
        ndk { abiFilters += "arm64-v8a" }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

androidComponents {
    onVariants { variant ->
        // libSealJNI.so, the shared Swift core, is built and staged by ../swift/jni.sh.
        variant.sources.jniLibs?.addStaticSourceDirectory("$rootDir/swift/.build-android/jniLibs")
    }
}
