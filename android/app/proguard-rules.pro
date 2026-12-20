# Always keep Flutter's generated plugin registrant (invoked by reflection from FlutterEngine).
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }

# Keep app-owned Android entrypoints, channels, services, and diagnostics.
-keep class com.flutterweibo.app.** { *; }
-keepattributes SourceFile,LineNumberTable
-keeppackagenames com.flutterweibo.app

# Defensive keep rules for critical plugins relied on at cold startup.
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.tekartik.sqflite.** { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class dev.fluttercommunity.workmanager.** { *; }

# MediaPlaybackController reflects into the plugin to silence existing players.
-keep class io.flutter.plugins.videoplayer.VideoPlayerPlugin { *; }
-keep class io.flutter.plugins.videoplayer.VideoPlayerOptions { *; }
-keep class io.flutter.plugins.videoplayer.VideoPlayer { *; }

# Embedded Cronet loads its implementation reflectively and calls back from JNI.
-keep class org.chromium.net.** { *; }
-keep class org.chromium.base.** { *; }
-dontwarn org.chromium.**
