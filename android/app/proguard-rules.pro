# 保留本项目原生方法、Flutter 插件及 FFI 所需入口，避免精简误删。
-keep class com.html5syt.yunhugram.** { *; }
-keep class io.flutter.** { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep <methods>;
    @androidx.annotation.Keep <fields>;
}
-dontwarn com.google.errorprone.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
