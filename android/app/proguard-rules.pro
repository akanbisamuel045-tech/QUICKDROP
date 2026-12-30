# Flutter embedding & QuickDrop MainActivity
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.quickdrop.quickdrop.MainActivity { *; }

# Keep Gson/JSON/reflection models used by plugins (bonsoir, file_picker, BLE, etc.)
-keepattributes Signature, InnerClasses, EnclosingMethod
-keepattributes *Annotation*
-dontwarn javax.annotation.**
-dontwarn org.codehaus.mojo.animal_sniffer.IgnoreJRERequirement
# Unused Google Play Core deferred-components classes referenced by Flutter embedding
-dontwarn com.google.android.play.core.**

