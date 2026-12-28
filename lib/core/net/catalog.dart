import 'dart:convert';

import 'game_meta.dart';
import 'mirror_pool.dart';
import 'notice.dart';

/// 内容分发仓库地址（`PHONE_DESIGN_v3.md` §3.1 布局）。
const String kCatalogOwner = 'hrk666666';
const String kCatalogRepo = 'vn-catalog';
const String kCatalogBranch = 'main';

/// 清单层异常（页面直接展示 message）。
class CatalogException implements Exception {
  const CatalogException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 游戏包描述（`catalog.json` 的 `package` 字段）。
class GamePackage {
  const GamePackage({
    required this.size,
    required this.blake3,
    required this.fileCount,
    required this.encryption,
    required this.keyId,
  });

  final int size;
  final String blake3;
  final int fileCount;

  /// 如 `aes-256-zip-ae2`。
  final String encryption;

  /// 密钥编号，`packagePassword(gameId, keyId)` 的输入。
  final String keyId;

  factory GamePackage.fromJson(Map<String, dynamic> m) {
    return GamePackage(
      size: m['size'] is num ? (m['size'] as num).toInt() : 0,
      blake3: m['blake3']?.toString() ?? '',
      fileCount: m['fileCount'] is num ? (m['fileCount'] as num).toInt() : 0,
      encryption: m['encryption']?.toString() ?? '',
      keyId: m['keyId']?.toString() ?? 'k01',
    );
  }
}

/// 清单里的一部作品。
class CatalogGame {
  const CatalogGame({
    required this.id,
    required this.title,
    required this.tags,
    required this.cover,
    required this.metaUrl,
    required this.latestVersion,
    required this.packageUrl,
    required this.pkg,
    required this.minEngine,
    this.minClientVersionCode = 0,
  });

  final String id;
  final String title;
  final List<String> tags;

  /// 仓库内相对路径，如 `games/senren-banka/cover.<sha8>.webp`。
  final String cover;

  final String metaUrl;
  final String latestVersion;

  /// 网盘外链，只用于跳浏览器（App 不解析、不直连下载）。
  final String packageUrl;

  final GamePackage? pkg;
  final String minEngine;

  /// 导入该作品游戏包所需的最低手机端 versionCode（0 表示不限制）。
  /// 与包内 `manifest.minClientVersionCode` 对齐，用于下载前提前校验并提醒更新。
  final int minClientVersionCode;

  factory CatalogGame.fromJson(Map<String, dynamic> m) {
    final List<dynamic> rawTags =
        m['tags'] is List ? (m['tags'] as List<dynamic>) : const <dynamic>[];
    return CatalogGame(
      id: m['id']?.toString() ?? '',
      title: m['title']?.toString() ?? '',
      tags: rawTags.map((dynamic e) => e.toString()).toList(growable: false),
      cover: m['cover']?.toString() ?? '',
      metaUrl: m['metaUrl']?.toString() ?? '',
      latestVersion: m['latestVersion']?.toString() ?? '',
      packageUrl: m['packageUrl']?.toString() ?? '',
      pkg: m['package'] is Map
          ? GamePackage.fromJson(Map<String, dynamic>.from(m['package'] as Map))
          : null,
      minEngine: m['minEngine']?.toString() ?? '',
      minClientVersionCode: m['minClientVersionCode'] is num
          ? (m['minClientVersionCode'] as num).toInt()
          : (int.tryParse(m['minClientVersionCode']?.toString() ?? '') ?? 0),
    );
  }
}

/// `catalog.<sha8>.json` 的内容。
class Catalog {
  const Catalog({
    required this.schema,
    required this.updated,
    required this.games,
    this.app,
    this.notices = const <CatalogNotice>[],
  });

  final int schema;
  final String updated;
  final List<CatalogGame> games;

  /// 应用更新信息（可选）。
  final AppRelease? app;

  /// 公告（可选；按清单原顺序，展示前再排序）。
  final List<CatalogNotice> notices;

  factory Catalog.parse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const CatalogException('清单不是有效 JSON');
    }
    if (decoded is! Map) {
      throw const CatalogException('清单格式不符');
    }
    final Map<String, dynamic> m = Map<String, dynamic>.from(decoded);
    if (m['games'] is! List) {
      throw const CatalogException('清单缺少 games 字段');
    }
    final List<CatalogGame> games = <CatalogGame>[];
    for (final dynamic item in m['games'] as List<dynamic>) {
      if (item is! Map) continue;
      final CatalogGame g = CatalogGame.fromJson(Map<String, dynamic>.from(item));
      if (g.id.isNotEmpty) games.add(g);
    }
    final List<CatalogNotice> notices = <CatalogNotice>[];
    final dynamic rawNotices = m['notices'];
    if (rawNotices is List) {
      for (final dynamic item in rawNotices) {
        if (item is! Map) continue;
        final CatalogNotice n =
            CatalogNotice.fromJson(Map<String, dynamic>.from(item));
        if (n.id.isNotEmpty && n.title.isNotEmpty) notices.add(n);
      }
    }
    final dynamic rawApp = m['app'];
    return Catalog(
      schema: m['schema'] is num ? (m['schema'] as num).toInt() : 0,
      updated: m['updated']?.toString() ?? '',
      games: games,
      app: rawApp is Map
          ? AppRelease.fromJson(Map<String, dynamic>.from(rawApp))
          : null,
      notices: notices,
    );
  }
}

/// 一次成功拉取的快照（页码展示与错误回退都用它）。
class CatalogSnapshot {
  const CatalogSnapshot({
    required this.catalog,
    required this.version,
    required this.fetchedAt,
  });

  final Catalog catalog;
  final CatalogVersion version;
  final DateTime fetchedAt;
}

/// 版本化拉取（§3.3 流程）：
/// 1. `version.json` 交叉校验取最大 v（防快但旧）；
/// 2. 用 commit SHA 固定 ref 拉 `catalog.<sha8>.json`（内容寻址，URL 永不重复）。
class CatalogRepository {
  CatalogRepository({
    required this.pool,
    this.owner = kCatalogOwner,
    this.repo = kCatalogRepo,
    this.branch = kCatalogBranch,
  });

  final MirrorPool pool;
  final String owner;
  final String repo;
  final String branch;

  CatalogSnapshot? _cached;
  int _cachedV = -1;

  CatalogSnapshot? get cached => _cached;

  Future<CatalogSnapshot> load({bool force = false}) async {
    if (!force && _cached != null) return _cached!;
    final CatalogVersion version;
    try {
      version = await pool.fetchVersionPointer(
        owner: owner,
        repo: repo,
        ref: branch,
        // 强制刷新时给 version.json 加时间戳，穿透 CDN 旧指针缓存。
        cacheBust: force,
      );
    } on MirrorException catch (e) {
      throw CatalogException(e.message);
    }
    // 本地已有更新的版本：直接用本地（§3.3 第 4 步）
    if (!force && _cached != null && version.v <= _cachedV) {
      return _cached!;
    }
    final String sha8 = version.sha.length >= 8
        ? version.sha.substring(0, 8)
        : version.sha;
    // 发布脚本在 version.json 里写明了清单文件名（内容寻址）；老版本回退 sha 前 8 位
    final String fileName = version.file.isNotEmpty ? version.file : 'catalog.$sha8.json';
    final String body;
    try {
      body = await pool.fetchText(
        owner: owner,
        repo: repo,
        ref: version.sha,
        path: fileName,
      );
    } on MirrorException catch (e) {
      throw CatalogException('清单拉取失败：${e.message}');
    }
    final Catalog catalog = Catalog.parse(body);
    final CatalogSnapshot snapshot = CatalogSnapshot(
      catalog: catalog,
      version: version,
      fetchedAt: DateTime.now(),
    );
    _cached = snapshot;
    _cachedV = version.v;
    return snapshot;
  }

  /// 资源相对路径 → 候选图片 URL（best 镜像优先，内容寻址命名故可用固定 branch ref）。
  List<Uri> assetUris(String relativePath) {
    if (relativePath.isEmpty) return const <Uri>[];
    return pool.rawUris(
      owner: owner,
      repo: repo,
      ref: branch,
      path: relativePath,
    );
  }

  static final Map<String, GameMeta> _metaCache = <String, GameMeta>{};

  /// 拉取作品详情（`game.metaUrl`，内容寻址命名故用 branch ref）。
  /// 失败/缺少 metaUrl 返回 null，不阻塞详情页其它信息展示。
  Future<GameMeta?> fetchMeta(CatalogGame game) async {
    if (game.metaUrl.isEmpty) return null;
    final GameMeta? cached = _metaCache[game.id];
    if (cached != null) return cached;
    try {
      final String body = await pool.fetchText(
        owner: owner,
        repo: repo,
        ref: branch,
        path: game.metaUrl,
      );
      final GameMeta meta = GameMeta.parse(body);
      _metaCache[game.id] = meta;
      return meta;
    } on MirrorException {
      return null;
    } on CatalogException {
      return null;
    }
  }
}
