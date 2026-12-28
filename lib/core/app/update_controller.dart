import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../net/catalog.dart';
import '../net/network_providers.dart';
import 'app_info.dart';
import 'app_state_providers.dart';
import 'app_state_store.dart';
import 'update_check.dart';

/// 一次更新检查的结果（页面直接展示）。
class UpdateCheckResult {
  const UpdateCheckResult({
    this.decision = UpdateDecision.none,
    this.snapshot,
    this.error,
    required this.checkedAt,
  });

  final UpdateDecision decision;
  final CatalogSnapshot? snapshot;
  final String? error;
  final DateTime checkedAt;

  bool get ok => error == null;
  bool get hasUpdate => decision.hasUpdate;
}

/// 手动检查更新（设置页 / 关于页 / 公告页点击检查时触发）。
///
/// 强制重拉 `version.json` → 清单（跳过本地缓存），拿到最新 `app` 与 `notices`，
/// 同时刷新浏览/公告页依赖的 `catalogProvider`，并记录本次检查时间。
class UpdateCheckNotifier extends Notifier<UpdateCheckResult?> {
  Future<UpdateCheckResult>? _inflight;

  @override
  UpdateCheckResult? build() => null;

  /// 执行检查；同一时刻多次调用复用同一次请求。
  Future<UpdateCheckResult> run() {
    final Future<UpdateCheckResult>? existing = _inflight;
    if (existing != null) return existing;
    final Future<UpdateCheckResult> future = _run();
    _inflight = future;
    future.whenComplete(() {
      _inflight = null;
    });
    return future;
  }

  Future<UpdateCheckResult> _run() async {
    final DateTime at = DateTime.now();
    final CatalogNotifier catalogNotifier = ref.read(catalogProvider.notifier);
    await catalogNotifier.refresh();
    final AsyncValue<CatalogSnapshot> snapshot = ref.read(catalogProvider);

    AppState appState = const AppState();
    try {
      appState = await ref.read(appStateProvider.future);
    } catch (_) {
      // 状态文件不可读时按默认值比较（未忽略任何版本）
    }

    late UpdateCheckResult result;
    if (snapshot is AsyncData<CatalogSnapshot>) {
      final UpdateDecision decision = decideUpdate(
        snapshot.value.catalog.app,
        currentVersionCode: AppInfo.versionCode,
        skippedVersionCode: appState.skippedVersionCode,
      );
      result = UpdateCheckResult(
        decision: decision,
        snapshot: snapshot.value,
        checkedAt: at,
      );
      try {
        await ref.read(appStateProvider.notifier).touchLastCheck(at);
      } catch (_) {}
    } else if (snapshot is AsyncError<CatalogSnapshot>) {
      result = UpdateCheckResult(
        error: '${snapshot.error}',
        checkedAt: at,
      );
    } else {
      result = UpdateCheckResult(error: '清单尚未加载完成', checkedAt: at);
    }
    state = result;
    return result;
  }
}

final updateCheckProvider =
    NotifierProvider<UpdateCheckNotifier, UpdateCheckResult?>(
        UpdateCheckNotifier.new);
