# JNI entry points are bound by name from libSealJNI.so.
-keepclasseswithmembernames,includedescriptorclasses class app.seal.core.** {
    native <methods>;
}
# Thrown from Swift through FindClass + ThrowNew(String).
-keep class app.seal.core.SyncException {
    <init>(java.lang.String);
}
