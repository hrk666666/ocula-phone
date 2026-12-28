import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_state_store.dart';
import '../game/local_game_repository.dart';
import '../../features/library/library_providers.dart';

/// 公告/更新状态存储（与游戏仓库同根目录：`<appDocs>/vn/state/app_state.json`）。
final appStateStoreProvider = FutureProvider<AppStateStore>((Ref ref) async {
  final LocalGameRepository repo =
      await ref.watch(localGameRepositoryProvider.future);
  return AppStateStore(rootDir: repo.rootDir);
});

/// 公告已读、稍后提醒、忽略版本、自动检查开关等状态。
class AppStateNotifier extends AsyncNotifier<AppState> {
  @override
  Future<AppState> build() async {
    final AppStateStore store = await ref.watch(appStateStoreProvider.future);
    return store.load();
  }

  Future<AppStateStore> _store() => ref.read(appStateStoreProvider.future);

  Future<AppState?> _apply(
      Future<AppState> Function(AppStateStore store) op) async {
    try {
      final AppStateStore store = await _store();
      final AppState next = await op(store);
      state = AsyncData<AppState>(next);
      return next;
    } catch (_) {
      // 写状态失败不阻塞主流程（下次启动仍会按旧状态处理）
      return null;
    }
  }

  Future<AppState?> markRead(String noticeId) =>
      _apply((AppStateStore s) => s.markRead(noticeId));

  Future<AppState?> snooze(String noticeId,
      {Duration duration = const Duration(hours: 24)}) {
    return _apply((AppStateStore s) => s.snooze(noticeId, duration: duration));
  }

  Future<AppState?> skipVersion(int versionCode) =>
      _apply((AppStateStore s) => s.skipVersion(versionCode));

  Future<AppState?> setAutoCheck(bool value) =>
      _apply((AppStateStore s) => s.setAutoCheck(value));

  Future<AppState?> setNoticeEnabled(bool value) =>
      _apply((AppStateStore s) => s.setNoticeEnabled(value));

  Future<AppState?> touchLastCheck(DateTime at) =>
      _apply((AppStateStore s) => s.touchLastCheck(at));

  Future<AppState?> setPinnedNode(String? id) =>
      _apply((AppStateStore s) => s.setPinnedNode(id));

  Future<AppState?> setAutoRefreshNodes(bool value) =>
      _apply((AppStateStore s) => s.setAutoRefreshNodes(value));

  Future<AppState?> setAutoSelectFastest(bool value) =>
      _apply((AppStateStore s) => s.setAutoSelectFastest(value));
}

final appStateProvider =
    AsyncNotifierProvider<AppStateNotifier, AppState>(AppStateNotifier.new);
