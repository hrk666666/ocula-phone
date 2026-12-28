import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_state_providers.dart';
import '../app/app_state_store.dart';
import 'catalog.dart';
import 'mirror_pool.dart';

/// 全局镜像池（`PHONE_DESIGN_v3.md` §决策二 / §决策三）。
final mirrorPoolProvider = Provider<MirrorPool>((Ref ref) => MirrorPool());

/// 版本化清单仓库（`version.json` → `catalog.<sha8>.json`）。
final catalogRepositoryProvider = Provider<CatalogRepository>((Ref ref) {
  return CatalogRepository(pool: ref.watch(mirrorPoolProvider));
});

/// 镜像池的界面状态（设置页展示 + 手动刷新节点池）。
class MirrorStatus {
  const MirrorStatus({
    this.busy = false,
    this.dynamicCount = 0,
    this.updatedAt,
    this.bestNodeId,
    this.error,
    this.pinnedNodeId,
    this.autoRefreshNodes = true,
    this.autoSelectFastest = true,
    this.catalogBusy = false,
    this.catalogRefreshedAt,
    this.catalogError,
  });

  final bool busy;
  final int dynamicCount;
  final DateTime? updatedAt;
  final String? bestNodeId;
  final String? error;

  /// 手动固定的节点 id（null = 自动选优）。
  final String? pinnedNodeId;

  /// 启动/进入设置时自动拉动态节点池。
  final bool autoRefreshNodes;

  /// 自动并发测速选最快；关闭则按内置顺序取第一个可用。
  final bool autoSelectFastest;

  /// 强制刷新清单的状态。
  final bool catalogBusy;
  final DateTime? catalogRefreshedAt;
  final String? catalogError;

  MirrorStatus copyWith({
    bool? busy,
    int? dynamicCount,
    DateTime? updatedAt,
    String? bestNodeId,
    Object? error = _sentinel,
    Object? pinnedNodeId = _sentinel,
    bool? autoRefreshNodes,
    bool? autoSelectFastest,
    bool? catalogBusy,
    DateTime? catalogRefreshedAt,
    Object? catalogError = _sentinel,
  }) {
    return MirrorStatus(
      busy: busy ?? this.busy,
      dynamicCount: dynamicCount ?? this.dynamicCount,
      updatedAt: updatedAt ?? this.updatedAt,
      bestNodeId: bestNodeId ?? this.bestNodeId,
      error: identical(error, _sentinel) ? this.error : error as String?,
      pinnedNodeId: identical(pinnedNodeId, _sentinel)
          ? this.pinnedNodeId
          : pinnedNodeId as String?,
      autoRefreshNodes: autoRefreshNodes ?? this.autoRefreshNodes,
      autoSelectFastest: autoSelectFastest ?? this.autoSelectFastest,
      catalogBusy: catalogBusy ?? this.catalogBusy,
      catalogRefreshedAt: catalogRefreshedAt ?? this.catalogRefreshedAt,
      catalogError: identical(catalogError, _sentinel)
          ? this.catalogError
          : catalogError as String?,
    );
  }

  static const Object _sentinel = Object();
}

class MirrorStatusNotifier extends Notifier<MirrorStatus> {
  @override
  MirrorStatus build() => const MirrorStatus();

  MirrorPool get _pool => ref.read(mirrorPoolProvider);

  /// 从持久化状态恢复节点偏好（应用onCreate）。设置页首次进入与启动闸门调用。
  Future<void> bootstrap() async {
    try {
      final AppState app = await ref.read(appStateProvider.future);
      _pool.autoSelectFastest = app.autoSelectFastest;
      _pool.pinNode(app.pinnedNodeId);
      state = state.copyWith(
        pinnedNodeId: app.pinnedNodeId,
        autoSelectFastest: app.autoSelectFastest,
        autoRefreshNodes: app.autoRefreshNodes,
        bestNodeId: _pool.bestNodeId,
      );
      if (app.autoRefreshNodes) await refreshNodes();
    } catch (_) {
      // 状态文件不可读时按默认（自动）继续，不阻塞网络。
    }
  }

  /// 拉 MirrorHub `active-nodes.json`（失败保留原状态并记 error）。
  Future<void> refreshNodes() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, error: null);
    try {
      final int count = await _pool.refreshFromHub();
      state = state.copyWith(
        busy: false,
        dynamicCount: count,
        updatedAt: _pool.nodesUpdatedAt,
        bestNodeId: _pool.bestNodeId,
      );
    } catch (error) {
      state = state.copyWith(busy: false, error: '$error');
    }
  }

  /// 固定节点；传 null 恢复自动选优。同步写内存 + 异步持久化。
  Future<void> pinNode(String? id) async {
    _pool.pinNode(id);
    state = state.copyWith(pinnedNodeId: id, bestNodeId: _pool.bestNodeId);
    try {
      await ref.read(appStateProvider.notifier).setPinnedNode(id);
    } catch (_) {}
  }

  Future<void> setAutoRefreshNodes(bool value) async {
    state = state.copyWith(autoRefreshNodes: value);
    try {
      await ref.read(appStateProvider.notifier).setAutoRefreshNodes(value);
    } catch (_) {}
  }

  Future<void> setAutoSelectFastest(bool value) async {
    _pool.autoSelectFastest = value;
    state = state.copyWith(autoSelectFastest: value);
    try {
      await ref.read(appStateProvider.notifier).setAutoSelectFastest(value);
    } catch (_) {}
  }

  /// 强制刷新清单：穿透 CDN 缓存重拉 version.json + catalog。
  Future<void> refreshCatalog() async {
    if (state.catalogBusy) return;
    state = state.copyWith(catalogBusy: true, catalogError: null);
    try {
      await ref.read(catalogProvider.notifier).refresh();
      final AsyncValue<CatalogSnapshot> snap = ref.read(catalogProvider);
      state = state.copyWith(
        catalogBusy: false,
        catalogRefreshedAt: DateTime.now(),
        catalogError: snap.hasError ? '${snap.error}' : null,
      );
    } catch (error) {
      state = state.copyWith(catalogBusy: false, catalogError: '$error');
    }
  }
}

final mirrorStatusProvider =
    NotifierProvider<MirrorStatusNotifier, MirrorStatus>(
  MirrorStatusNotifier.new,
);

/// 在线清单（`catalog.<sha8>.json`）。首次进浏览页自动拉取。
class CatalogNotifier extends AsyncNotifier<CatalogSnapshot> {
  @override
  Future<CatalogSnapshot> build() {
    return ref.watch(catalogRepositoryProvider).load();
  }

  /// 强制重拉（跳过内存缓存）。
  Future<void> refresh() async {
    state = const AsyncValue<CatalogSnapshot>.loading();
    final CatalogRepository repo = ref.read(catalogRepositoryProvider);
    state = await AsyncValue.guard<CatalogSnapshot>(
      () => repo.load(force: true),
    );
  }
}

final catalogProvider =
    AsyncNotifierProvider<CatalogNotifier, CatalogSnapshot>(
  CatalogNotifier.new,
);
