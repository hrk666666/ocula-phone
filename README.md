# 目遇 · Ocula（Galgame 手环手机端，包名 `vn_phone`）

Flutter 3.50 + Material 3 Expressive + Riverpod 3 + Rust（`vn_core`，flutter_rust_bridge 2.13）。
职责：浏览 GitHub 清单、导入加密 `.zip`（兼容旧 `.vpkg`）并自动解密到本地、把资源分片传给手环。加密包格式与打包规范见 [`docs/游戏包制作规范.md`](docs/游戏包制作规范.md)；设计文档、品牌母版、打包工具与发布 SOP 存于私有仓库，不对外公开。手环端见 [`hrk666666/ocula-band`](https://github.com/hrk666666/ocula-band)，分发清单见 [`hrk666666/vn-catalog`](https://github.com/hrk666666/vn-catalog)，官网见 [`hrk666666/ocula-site`](https://github.com/hrk666666/ocula-site)。

## 开源边界

以下内容属于本地凭据或发行物，不进入本仓库，需自行准备：

- `android/key.properties` 与 `android/keystore/*.p12`：APK 签名口令与私钥（与手环 rpk 同证书，用于真机互联签名校验）；
- 发布工具 Cookie / 论坛凭据 / GitHub Token；
- 加密游戏包正文与第三方版权素材（只通过网盘分发，不放仓库）。

## 品牌与图标

名称「目遇」出自《赤壁赋》「目遇之而成色」，英文 `Ocula`（拉丁 `oculus`，眼）；图标是一只眼、瞳孔为引号形螺旋的一笔画，白底。母版与生成脚本在私有仓库的 `brand/`（`brand/tools/make_icons.py` 生成 mipmap 传统图标、圆形图标、`mipmap-anydpi-v26` 自适应图标与 108dp 前景），改稿后重跑该脚本即可；工程内已包含生成后的图标资源。

## 目录约定

- `lib/core/motion/`：M3E 动效（fade-through 底栏切换、页面转场表）。
- `lib/core/markdown/`：公告/更新说明的 Markdown 轻量渲染。
- `lib/core/app/`：应用信息、更新检查（`update_check.dart`）、公告/更新本地状态（`app_state_store.dart`，落盘 `<appDocs>/vn/state/app_state.json`）与控制器。
- `lib/features/notice/` `lib/features/about/`：公告中心、公告详情、公告弹窗、更新页与更新弹窗；`features/shell/startup_gate.dart` 负责启动检查编排。
- `lib/core/band/`：手环通道（8KB 分片、握手、断线续传）。
- `lib/core/game/`：本地仓库（解密、`lib.json`、`meta.json`）。
- `lib/core/net/`：镜像池、内容寻址清单、公告/更新模型。
- `rust/vn_core`：包解析/解密/校验/扫描/打包；`examples/pack.rs` 打包 CLI、`examples/verify.rs` 解密校验 CLI。

## 构建

前提：Android SDK（platform 36、build-tools 36、NDK 28.2.13676358）、Flutter 3.50.3、Rust 目标
`aarch64-linux-android` / `armv7-linux-androideabi` / `x86_64-linux-android` 与 `cargo-ndk`。

```bash
# 1) 交叉编译 Rust 核到 jniLibs（缺这一步 APK 里没有 libvn_core.so，运行时 frb 初始化会失败）
cd phone_app/rust/vn_core
export ANDROID_NDK_HOME=$ANDROID_HOME/ndk/28.2.13676358
cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 -o ../../android/app/src/main/jniLibs build --release

# 2) 构建 Release APK
cd ../..
flutter build apk --release
```

产物：`build/app/outputs/flutter-apk/app-release.apk`。

说明：
- `android/app/libs/xms-wearable-lib_1.4_release.aar` 已随工程提供（取自弦电子书手机端开源仓库，
  Apache-2.0）。缺失时 `VnBandPlugin.kt` 不参与编译，APK 仍可安装，传输页提示当前平台不支持手环传输。
- `VnBandPlugin` 是反射注册的，release 的 R8 会把它整类裁掉；`android/app/proguard-rules.pro`
  显式 keep 插件与 `com.xiaomi.xms.wearable.**`，改动混淆配置后务必用 dexdump/aapt 确认类还在 APK 里。
- `android/app/build.gradle.kts` 的 release 读取 `android/key.properties`（`storeFile` 指向 `android/keystore/vn-release.p12`，PKCS12，alias `vn`）构建 `signingConfigs.release`；该证书与手环 rpk 的 `vn-engine/sign/` 同一张，是互联签名的前提。`key.properties` 与 `*.p12` 已在根 `.gitignore` 中排除，勿提交。
- `android/app/src/main/AndroidManifest.xml` 必须自带 `<uses-permission android:name="android.permission.INTERNET"/>`：Flutter 模板只在 debug/profile 清单里有这条，main 清单漏掉时 **release APK 所有网络请求都会被系统拒绝**。同处还声明了 `VIEW https/http` 的 `<queries>`，供 `url_launcher` 打开网盘外链。
- 公告与更新的数据来自清单 `catalog.<hash8>.json` 的 `notices` / `app` 段；默认值在 `../tools/legacy/app_release.json`，经 `tools/legacy/catalog.py` 合并与 `catalog/scripts/publish.py` 校验后发布。下载（APK / `.vpkg` / 封面）一律走网盘外链，应用内只跳转不代理。
- 若本机访问 Maven Central 卡顿，可在 `~/.gradle/init.gradle` 为根构建加镜像仓库（注意不要让
  `allprojects` 块作用到 Flutter 的 included build，否则会触发 PREFER_SETTINGS 冲突）。

## 测试

```bash
flutter analyze
flutter test --no-pub
cd rust/vn_core && cargo test --release
```

### 交付前 Linux 自检（必跑）

在 Linux 桌面上跑真实应用进程（不是 widget 测试），覆盖真实外网请求与完整界面流程：

```bash
cd phone_app
# 首次需要 Linux 桌面依赖：GTK3、clang/cmake/ninja；无显示器用 xvfb
xvfb-run -a -s "-screen 0 1440x900x24" \
  /opt/flutter-sdk/flutter/bin/flutter test integration_test/selfcheck_test.dart -d linux --no-pub
```

`integration_test/selfcheck_test.dart` 两个用例：

1. **真实网络**：调用真正的 `main()`，从线上 `vn-catalog`（GitHub raw / jsDelivr 镜像池）拉
   `version.json` 与清单，断言浏览页不出现「清单拉取失败」；
2. **本地假仓库**：本机起 HTTP 服务提供 4 部作品 + 公告/更新数据，断言启动公告弹窗（可点
   「我知道了」关闭）→ 浏览页 4 部作品 → 进入详情（展示 meta 的开发商）→ 返回 → 设置 →
   「更新与关于」显示当前版本。

说明：
- 跑完这套集成自检会重写 `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java`（非 release 模式会带上 dev 依赖 `integration_test`）。**之后构建 release APK 不要加 `--no-pub`**（`--no-pub` 会跳过注册表重建，编译报 `package dev.flutter.plugins.integration_test does not exist`）；或者手工删掉该生成文件再构建。
- 桌面（Linux / macOS / Windows）的文档目录走 `resolveAppDocsDir()` → XDG 数据目录
  （`$XDG_DATA_HOME/vn_phone`）；Android / iOS 仍走 `path_provider`。
- Linux 构建环境若 `clang` 找不到 `libstdc++` / `type_traits`，是探测到的 gcc 版本缺开发包；
  本机做法是给 gcc 目录补 `libstdc++.so` 与 `c++` 头目录符号链接，不要改工程。
