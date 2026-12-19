# 保留本项目原生方法、Flutter 插件及跨语言调用所需入口，避免精简误删。
-keep class com.html5syt.yunhugram.** { *; }
-keep class io.flutter.** { *; }
-keep class org.webrtc.** { *; }
-keep class com.cloudwebrtc.webrtc.** { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep <methods>;
    @androidx.annotation.Keep <fields>;
}
-dontwarn org.webrtc.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
-dontwarn com.google.android.play.core.**
