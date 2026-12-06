# ── Apple MusicKit for Android ─────────────────────────────────────────────
# The AARs are local file dependencies, so Android Gradle Plugin does not
# apply their packaged consumer ProGuard rules. MusicKitPlugin reaches these
# classes by name through Class.forName / getMethod, which R8 cannot see, so
# keep the whole SDK surface instead of letting it rename or strip it.

-keep class com.apple.android.sdk.authentication.** { *; }
-keep class com.apple.android.music.** { *; }

# Native entry points and JavaCPP, which the playback SDK uses internally.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
-keep class org.bytedeco.javacpp.** { *; }
-keep public class * extends org.bytedeco.javacpp.Pointer { *; }

# Parcelable / Externalizable state the SDK round-trips between processes.
-keepclassmembers class * implements android.os.Parcelable {
    public static final android.os.Parcelable$Creator CREATOR;
}
-keepclassmembers class * implements java.io.Externalizable {
    static final long serialVersionUID;
    <init>();
    public void writeExternal(java.io.ObjectOutput);
    public void readExternal(java.io.ObjectInput);
}

# Gson models the SDK parses.
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory

# ── JavaCPP build-tool leftovers ───────────────────────────────────────────
# MediaPlayback bundles JavaCPP's Maven/build classes, which reference JDK
# management, Maven and SLF4J types that do not exist on Android. They are
# never used at runtime; without these R8's missing-class check fails the
# release build.
-dontwarn java.lang.management.BufferPoolMXBean
-dontwarn java.lang.management.ManagementFactory
-dontwarn javax.management.**
-dontwarn org.apache.maven.**
-dontwarn org.slf4j.**
