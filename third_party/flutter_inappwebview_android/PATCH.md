# Local Android build compatibility patch

Source: flutter_inappwebview_android 1.1.3 from pub.dev, copied from the installed package. Original LICENSE is retained.

Changed both debug and release default ProGuard configuration references from proguard-android.txt to proguard-android-optimize.txt because AGP 9.1 rejects the former. No Dart or Java implementation changes. Applied through the root pubspec.yaml dependency_overrides path; the global pub cache is untouched.

This patch enables the default optimizer in release builds; release builds require separate runtime testing. Remove the override and local copy after an upstream version supplies the compatible configuration and is validated.
