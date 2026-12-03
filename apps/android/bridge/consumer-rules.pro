# JNI entry points are bound by name from libShuinJNI.so.
-keepclasseswithmembernames,includedescriptorclasses class app.shuin.core.** {
    native <methods>;
}
# Thrown from Swift through FindClass + ThrowNew(String).
-keep class app.shuin.core.SyncException {
    <init>(java.lang.String);
}
