# R8 保留规则。
#
# VnBandPlugin 由 MainActivity 通过 Class.forName 反射实例化（反射是为了在未放入
# 穿戴 SDK AAR 时也能编译出 APK），R8 的静态引用分析看不到这个引用，release
# 构建会把它整类裁掉——构建成功、装上也正常，只是手环通道永远回
# MissingPluginException。必须显式 keep。
-keep class com.hrk.vn.band.VnBandPlugin { *; }
-keep class com.hrk.vn.band.VnBandPlugin$* { *; }

# 小米穿戴 SDK（xms-wearable）：AIDL 生成的 Stub/Proxy 由 Binder 按类名反序列化，
# 方法签名与类名都不能被混淆或裁剪。
-keep class com.xiaomi.xms.wearable.** { *; }
-keep interface com.xiaomi.xms.wearable.** { *; }
-dontwarn com.xiaomi.xms.wearable.**

# Flutter 嵌入层与插件注册表按类名反射加载。
-keep class io.flutter.app.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }

# Flutter 嵌入层里的 Play Core deferred components 是可选集成，工程未引该依赖。
-dontwarn com.google.android.play.core.**
