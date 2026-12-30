# Flutter & app entrypoints
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class com.tangge.amusic.** { *; }
-keep class com.tangge.amusic_engine.** { *; }

# Keep native JNI/FFI entrypoints intact
-keepclasseswithmembernames class * {
    native <methods>;
}

# just_audio / just_audio_background / audio_service / Media3
-keep class com.ryanheise.** { *; }
-keep class androidx.media3.** { *; }
-keep class androidx.media.** { *; }
-keep class android.support.v4.media.** { *; }
-dontwarn androidx.media3.**

# Plugins invoked via reflection / method channels
-keep class com.baseflow.permissionhandler.** { *; }
-keep class com.crazecoder.openfile.** { *; }
-keep class studio.midoridesign.gal.** { *; }
-keep class dev.flutter.packages.file_selector_android.** { *; }
-keep class io.flutter.plugins.** { *; }
