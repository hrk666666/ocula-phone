/// 应用版本与发布标识（与 `pubspec.yaml` 的 `version: 26.12.30+261230` 保持一致，
/// `test/notice_update_test.dart` 会读 pubspec 校验，改版本时两处一起改）。
/// 版本号取日期：YY.M.D，两端（手机端 APK 与手环端 rpk）必须同号，
/// 握手按前两段 a.b 比对（见 `game_transfer.dart` 的 majorMinor）。
class AppInfo {
  const AppInfo._();

  /// `pubspec.yaml` 的 `versionName`（`+` 前）。
  static const String versionName = '26.12.30';

  /// `pubspec.yaml` 的 `versionCode`（`+` 后），更新检查与清单 `app.versionCode` 比较。
  static const int versionCode = 261230;

  /// 与手环端 rpk `manifest.json` 的 package 一致（穿戴 interconnect 硬约束）。
  static const String packageName = 'com.hrk.vn.band';

  /// 分发仓库（公告、更新日志、作品清单的唯一在线来源）。
  static const String catalogOwner = 'hrk666666';
  static const String catalogRepo = 'vn-catalog';
  static const String catalogUrl = 'https://github.com/$catalogOwner/$catalogRepo';
}
