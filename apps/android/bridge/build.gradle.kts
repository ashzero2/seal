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

// Gradle only copies the prebuilt .so. If it is older than the Swift sources it was built from,
// fail loudly instead of packaging a stale library.
val swiftSources = fileTree("$rootDir/swift") {
    include("Package.swift", "Sources/**/*.swift")
}
val coreSources = fileTree(rootDir.resolve("../../core")) {
    include("Package.swift", "Sources/SealCore/**/*.swift", "Sources/SealStore/**/*.swift", "Sources/SealSync/**/*.swift")
}
val jniLibrary = file("$rootDir/swift/.build-android/jniLibs/arm64-v8a/libSealJNI.so")

val verifySealJni = tasks.register("verifySealJni") {
    inputs.files(swiftSources)
    inputs.files(coreSources)
    inputs.files(jniLibrary)
    doLast {
        if (!jniLibrary.exists()) {
            throw GradleException("libSealJNI.so is missing. Run apps/android/swift/jni.sh before building.")
        }
        val newestSource = (swiftSources.files + coreSources.files).maxOfOrNull { it.lastModified() } ?: 0L
        if (newestSource > jniLibrary.lastModified()) {
            throw GradleException(
                "libSealJNI.so is older than the Swift sources. Run apps/android/swift/jni.sh again."
            )
        }
    }
}

tasks.named("preBuild") { dependsOn(verifySealJni) }
