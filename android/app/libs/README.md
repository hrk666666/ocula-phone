# 小米穿戴 SDK（xms-wearable）

`VnBandPlugin.kt`（`src/wearable/kotlin`）依赖 `xms-wearable` 1.4：

- 文件名：`xms-wearable-lib_1.4_release.aar`（101 KB，已随工程放在本目录）。
- 来源：小米穿戴第三方 App 能力开放接口文档的配套 SDK（随 Vela 文档附件
  `小米穿戴第三方APP能力开放接口文档_1.4.pdf` 一并获取）；本工程取自弦电子书
  手机端开源仓库 `yeyu-reader/android/app/libs/`（Apache-2.0）。
- 内容：`com.xiaomi.xms.wearable`（`Wearable` / `MessageApi` / `NodeApi` / `AuthApi`
  及 AIDL 接口），即手机 App 与手环快应用之间 interconnect 消息通道的唯一官方入口。
- 未放入时 `build.gradle.kts` 会跳过 `src/wearable/kotlin` 源集，APK 照常构建，
  Dart 侧 `PlatformBandLink` 收到 `MissingPluginException` 后提示不支持传输。

release 构建注意：`VnBandPlugin` 由 `MainActivity` 反射注册，R8 看不到引用会把它整类裁掉
（现象：构建成功、装上也正常，但手环通道永远报 `MissingPluginException`）。
`android/app/proguard-rules.pro` 已显式 keep 本插件与 `com.xiaomi.xms.wearable.**`。

配套要求（interconnect 硬约束）：

1. `android/app/build.gradle.kts` 的 `applicationId` 必须等于手环 rpk
   `manifest.json` 的 `package`，当前统一为 `com.hrk.vn.band`。
2. APK 签名必须与手环 rpk 签名同源：把 APK 的 jks 导出为
   `sign/{private,certificate}.pem` 放到 `vn-engine/sign/release/` 后
   `node tools/build-device.js --release` 出包。
