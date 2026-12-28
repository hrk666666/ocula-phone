import 'dart:convert';
import 'dart:io';

import '../net/notice.dart';

/// 本地持久化的公告/更新状态（`<rootDir>/state/app_state.json`）。
///
/// 只存客户端侧的状态，不缓存正文：公告与更新内容始终来自清单，
/// 这里只记「哪些读过了、哪些稍后提醒、忽略到哪个版本、要不要自动检查」。
class AppState {
  const AppState({
    this.readNotices = const <String>{},
    this.snoozedUntil = const <String, String>{},
    this.skippedVersionCode = 0,
    this.autoCheckUpdate = true,
    this.noticeEnabled = true,
    this.lastCheckAt,
    this.pinnedNodeId,
    this.autoRefreshNodes = true,
    this.autoSelectFastest = true,
  });

  final Set<String> readNotices;

  /// 公告 id → 稍后提醒的截止时间（ISO-8601）。
  final Map<String, String> snoozedUntil;

  /// 用户已忽略的版本（<= 该 versionCode 的非强制更新不再提示）。
  final int skippedVersionCode;

  final bool autoCheckUpdate;
  final bool noticeEnabled;

  /// 上次静默检查更新的时间（用于节流，避免每次冷启动都打网络）。
  final DateTime? lastCheckAt;

  /// 手动固定的镜像节点 id；null 表示自动测速选优。
  final String? pinnedNodeId;

  /// 启动/进入设置时是否自动拉取 MirrorHub 动态节点池。
  final bool autoRefreshNodes;

  /// 未固定节点时是否自动并发测速选最快（关闭则按内置顺序取第一个可用）。
  final bool autoSelectFastest;

  bool isRead(String noticeId) => readNotices.contains(noticeId);

  bool isSnoozed(String noticeId, [DateTime? now]) {
    final String? raw = snoozedUntil[noticeId];
    if (raw == null) return false;
    final DateTime? until = DateTime.tryParse(raw);
    if (until == null) return false;
    return (now ?? DateTime.now()).isBefore(until.toUtc());
  }

  /// copyWith 中用于把可空字段显式设回 null 的哨兵。
  static const Object _clear = Object();

  AppState copyWith({
    Set<String>? readNotices,
    Map<String, String>? snoozedUntil,
    int? skippedVersionCode,
    bool? autoCheckUpdate,
    bool? noticeEnabled,
    DateTime? lastCheckAt,
    Object? pinnedNodeId = _clear,
    bool? autoRefreshNodes,
    bool? autoSelectFastest,
  }) {
    return AppState(
      readNotices: readNotices ?? this.readNotices,
      snoozedUntil: snoozedUntil ?? this.snoozedUntil,
      skippedVersionCode: skippedVersionCode ?? this.skippedVersionCode,
      autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
      noticeEnabled: noticeEnabled ?? this.noticeEnabled,
      lastCheckAt: lastCheckAt ?? this.lastCheckAt,
      pinnedNodeId: identical(pinnedNodeId, _clear)
          ? this.pinnedNodeId
          : pinnedNodeId as String?,
      autoRefreshNodes: autoRefreshNodes ?? this.autoRefreshNodes,
      autoSelectFastest: autoSelectFastest ?? this.autoSelectFastest,
    );
  }

  factory AppState.fromJson(Map<String, dynamic> m) {
    final Set<String> read = <String>{};
    if (m['readNotices'] is List) {
      for (final dynamic e in m['readNotices'] as List<dynamic>) {
        read.add(e.toString());
      }
    }
    final Map<String, String> snoozed = <String, String>{};
    if (m['snoozedUntil'] is Map) {
      (m['snoozedUntil'] as Map).forEach((dynamic k, dynamic v) {
        snoozed[k.toString()] = v.toString();
      });
    }
    return AppState(
      readNotices: read,
      snoozedUntil: snoozed,
      skippedVersionCode:
          m['skippedVersionCode'] is num ? (m['skippedVersionCode'] as num).toInt() : 0,
      autoCheckUpdate: m['autoCheckUpdate'] != false,
      noticeEnabled: m['noticeEnabled'] != false,
      lastCheckAt: m['lastCheckAt'] is String
          ? DateTime.tryParse(m['lastCheckAt'] as String)
          : null,
      pinnedNodeId: m['pinnedNodeId'] is String ? m['pinnedNodeId'] as String : null,
      autoRefreshNodes: m['autoRefreshNodes'] != false,
      autoSelectFastest: m['autoSelectFastest'] != false,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'version': 1,
      'readNotices': readNotices.toList(growable: false),
      'snoozedUntil': snoozedUntil,
      'skippedVersionCode': skippedVersionCode,
      'autoCheckUpdate': autoCheckUpdate,
      'noticeEnabled': noticeEnabled,
      'lastCheckAt': lastCheckAt?.toUtc().toIso8601String(),
      'pinnedNodeId': pinnedNodeId,
      'autoRefreshNodes': autoRefreshNodes,
      'autoSelectFastest': autoSelectFastest,
    };
  }
}

/// 读写 [AppState]（串行写、内存缓存，损坏时回退默认值）。
class AppStateStore {
  AppStateStore({required this.rootDir});

  final String rootDir;

  String get filePath => '$rootDir/state/app_state.json';

  AppState? _cached;
  Future<void> _pending = Future<void>.value();

  Future<AppState> load() async {
    if (_cached != null) return _cached!;
    final File file = File(filePath);
    AppState state = const AppState();
    try {
      if (await file.exists()) {
        final dynamic decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          state = AppState.fromJson(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {
      // 状态文件损坏按默认值走，不影响启动
    }
    _cached = state;
    return state;
  }

  /// 读-改-写（同一实例内串行，避免并发覆盖）。
  Future<AppState> mutate(AppState Function(AppState) change) {
    final Future<AppState> next = _pending.then((_) async {
      final AppState current = await load();
      final AppState updated = change(current);
      _cached = updated;
      final Directory dir = Directory('$rootDir/state');
      await dir.create(recursive: true);
      await File(filePath).writeAsString(jsonEncode(updated.toJson()));
      return updated;
    });
    _pending = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<AppState> markRead(String noticeId) {
    return mutate((AppState s) => s.copyWith(
          readNotices: <String>{...s.readNotices, noticeId},
        ));
  }

  Future<AppState> snooze(String noticeId,
      {Duration duration = const Duration(hours: 24)}) {
    final String until = DateTime.now().toUtc().add(duration).toIso8601String();
    return mutate((AppState s) => s.copyWith(
          snoozedUntil: <String, String>{...s.snoozedUntil, noticeId: until},
        ));
  }

  Future<AppState> skipVersion(int versionCode) {
    return mutate((AppState s) => s.copyWith(skippedVersionCode: versionCode));
  }

  Future<AppState> setAutoCheck(bool value) {
    return mutate((AppState s) => s.copyWith(autoCheckUpdate: value));
  }

  Future<AppState> setNoticeEnabled(bool value) {
    return mutate((AppState s) => s.copyWith(noticeEnabled: value));
  }

  Future<AppState> touchLastCheck(DateTime at) {
    return mutate((AppState s) => s.copyWith(lastCheckAt: at));
  }

  /// 固定节点到指定 id；传 null 恢复自动选优。
  Future<AppState> setPinnedNode(String? id) {
    return mutate((AppState s) => s.copyWith(pinnedNodeId: id));
  }

  Future<AppState> setAutoRefreshNodes(bool value) {
    return mutate((AppState s) => s.copyWith(autoRefreshNodes: value));
  }

  Future<AppState> setAutoSelectFastest(bool value) {
    return mutate((AppState s) => s.copyWith(autoSelectFastest: value));
  }
}

/// 按「置顶优先、发布日期倒序」排好且对当前版本可见的公告。
List<CatalogNotice> sortedNotices(List<CatalogNotice> notices, int versionCode) {
  final List<CatalogNotice> list = notices
      .where((CatalogNotice n) => n.visibleFor(versionCode))
      .toList();
  list.sort((CatalogNotice a, CatalogNotice b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    return b.publishedAt.compareTo(a.publishedAt);
  });
  return list;
}

/// 需要在启动时弹窗的公告：未读且不在「稍后提醒」窗口内。
List<CatalogNotice> pendingNotices(
  List<CatalogNotice> notices,
  AppState state, {
  required int versionCode,
  DateTime? now,
}) {
  return sortedNotices(notices, versionCode).where((CatalogNotice n) {
    if (state.isRead(n.id)) return false;
    return !state.isSnoozed(n.id, now);
  }).toList();
}

/// 未读公告数（用于入口红点；稍后提醒中的也算未读）。
int unreadNoticeCount(
    List<CatalogNotice> notices, AppState state, int versionCode) {
  return sortedNotices(notices, versionCode)
      .where((CatalogNotice n) => !state.isRead(n.id))
      .length;
}
