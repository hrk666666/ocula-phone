import '../net/notice.dart';

/// 一次版本比较的结果。
class UpdateDecision {
  const UpdateDecision({this.release, this.mandatory = false});

  /// 有新版本时的目标版本；null 表示无更新。
  final AppRelease? release;

  /// 是否强制更新（用户不能跳过、弹窗不可关闭）。
  final bool mandatory;

  bool get hasUpdate => release != null;

  static const UpdateDecision none = UpdateDecision();
}

/// 对比本地版本与清单里的 `app`，决定要不要提示更新。
///
/// - `versionCode <= 当前` → 无更新；
/// - `force == true` 或 `minSupportedVersionCode > 当前` → 强制更新；
/// - 非强制但用户已「忽略此版本」（`skippedVersionCode >= 目标版本`）→ 不提示。
UpdateDecision decideUpdate(
  AppRelease? release, {
  required int currentVersionCode,
  int skippedVersionCode = 0,
}) {
  if (release == null) return UpdateDecision.none;
  if (release.versionCode <= currentVersionCode) return UpdateDecision.none;
  final bool mandatory = release.force ||
      (release.minSupportedVersionCode > 0 &&
          currentVersionCode < release.minSupportedVersionCode);
  if (!mandatory && release.versionCode <= skippedVersionCode) {
    return UpdateDecision.none;
  }
  return UpdateDecision(release: release, mandatory: mandatory);
}
