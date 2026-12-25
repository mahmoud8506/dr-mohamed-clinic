# Keep what the plugins reach by reflection.
-keep class com.google.gson.** { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }
-keep class net.sqlcipher.** { *; }
-keep class com.tekartik.sqflite.** { *; }
-keep class io.flutter.plugins.** { *; }
# The print dialog reaches its adapter and the PDF renderer by name.
-keep class net.nfet.printing.** { *; }
-keep class androidx.print.** { *; }
-keepattributes *Annotation*
-keep class io.flutter.plugin.** { *; }
-dontwarn com.google.gson.**
-dontwarn org.jetbrains.annotations.**
