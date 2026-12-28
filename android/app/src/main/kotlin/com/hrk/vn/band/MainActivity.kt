package com.hrk.vn.band

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * 手机端入口 Activity。
 *
 * 包名 `com.hrk.vn.band` 与手环 rpk 的 `manifest.json` `package` 完全一致
 * （穿戴 interconnect 的硬性要求：包名 + 签名一致，否则手环侧连不上）。
 *
 * 穿戴通道插件 `VnBandPlugin` 依赖小米穿戴 SDK（xms-wearable AAR）。AAR 未放入
 * `android/app/libs/` 时该插件不参与编译，这里用反射注册，缺失时静默跳过，
 * APK 仍可构建与运行（传输页会提示「当前平台不支持手环传输」）。
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        try {
            val cls = Class.forName("com.hrk.vn.band.VnBandPlugin")
            val plugin = cls.getDeclaredConstructor().newInstance() as FlutterPlugin
            flutterEngine.plugins.add(plugin)
        } catch (_: Throwable) {
            // 未集成穿戴 SDK：保持其它功能可用
        }
    }
}
