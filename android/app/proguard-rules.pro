# 保留本项目原生方法、Flutter 插件及跨语言调用所需入口，避免精简误删。
-keep class com.html5syt.yunhugram.** { *; }
-keep class io.flutter.** { *; }
-keep class * implements android.window.OnBackAnimationCallback { *; }
-keep class * implements android.window.OnBackInvokedCallback { *; }
-keep class androidx.activity.OnBackPressedCallback { *; }
-keep class androidx.activity.OnBackPressedDispatcher** { *; }
-keep class org.webrtc.** { *; }
-keep class com.cloudwebrtc.webrtc.** { *; }

# 保留所有已集成的 Android 端 Flutter 插件，避免精简或重命名导致安全存储、目录、媒体、通知和扫码功能失效。
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.** { *; }
-keep class com.github.dart_lang.jni.** { *; }
-keep class com.github.dart_lang.jni_flutter.** { *; }
-keep class com.fluttercandies.photo_manager.** { *; }
-keep class com.llfbandit.record.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class io.livekit.plugin.** { *; }
-keep class com.mediadevkit.fvp.** { *; }
-keep class dev.fluttercommunity.plus.** { *; }
-keep class dev.flutter.packages.** { *; }

# 保留枚举名称，避免运行时按字符串查找枚举（如安全存储加密算法）失败。
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

-keepclassmembers class * {
    @androidx.annotation.Keep <methods>;
    @androidx.annotation.Keep <fields>;
}

-dontwarn org.webrtc.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
-dontwarn com.google.android.play.core.**
-dontwarn com.google.crypto.tink.**
