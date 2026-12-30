# Flutter & app entrypoints
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class com.tangge.amusic.** { *; }
-keep class com.tangge.amusic_engine.** { *; }
-dontwarn com.google.android.play.core.**

# Keep native JNI/FFI entrypoints intact
-keepclasseswithmembernames class * {
    native <methods>;
}

# audio_service / audio_session (media notification & audio focus).
# just_audio's ExoPlayer / Media3 backend is never used because AmusicJustAudio
# handles all audio in Rust, so allow R8 to strip unused Media3 classes.
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.audio_session.** { *; }
-keep class androidx.media.** { *; }
-keep class android.support.v4.media.** { *; }
-dontwarn androidx.media3.**
-dontwarn com.ryanheise.just_audio.**

# Plugins invoked via reflection / method channels
-keep class com.baseflow.permissionhandler.** { *; }
-keep class com.crazecoder.openfile.** { *; }
-keep class studio.midoridesign.gal.** { *; }
-keep class dev.flutter.packages.file_selector_android.** { *; }
-keep class io.flutter.plugins.** { *; }
