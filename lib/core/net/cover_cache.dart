import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_dirs.dart';

/// 单张封面的下载器：成功返回原始字节，失败抛异常。
/// 注入式设计便于测试（真机用 [httpCoverFetcher]）。
typedef CoverFetcher = Future<Uint8List> Function(Uri uri);

/// 真机下载器：dart:io HttpClient，带超时，不引入额外依赖。
Future<Uint8List> httpCoverFetcher(Uri uri) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 10));
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final HttpClientResponse response =
        await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in response.timeout(const Duration(seconds: 15))) {
      builder.add(chunk);
      if (builder.length > 8 * 1024 * 1024) {
        throw const HttpException('封面超过 8MB');
      }
    }
    final Uint8List bytes = builder.takeBytes();
    if (bytes.isEmpty) throw const HttpException('封面为空');
    return bytes;
  } finally {
    client.close();
  }
}

/// 缓存目录内的一张封面条目（清理页展示用）。
class CoverCacheEntry {
  const CoverCacheEntry({
    required this.key,
    required this.sourcePath,
    required this.label,
    required this.bytes,
    required this.cachedAt,
  });

  final String key;
  final String sourcePath;
  final String label;
  final int bytes;
  final DateTime cachedAt;
}

/// 封面磁盘缓存。
///
/// 策略（stale-while-revalidate）：
/// - 命中缓存：立刻用本地文件渲染（秒开），同时在后台静默拉取新图并原子替换；
/// - 未命中：下载首个可用镜像 → 落盘 → 渲染；
/// - 缓存 key 由作品内容相对路径稳定哈希得到，与镜像节点无关，切节点不失效。
///
/// 目录：`<appDocs>/cache/covers/<key>.img` + `<key>.json`（元数据）。
class CoverCache {
  CoverCache({required this.rootDir, CoverFetcher? fetcher})
      : _fetcher = fetcher ?? httpCoverFetcher;

  final Directory rootDir;
  final CoverFetcher _fetcher;

  /// 同一 key 的并发刷新合并为一次（列表卡片与详情页共用一张封面）。
  final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};

  Future<Directory> _ensureDir() async {
    if (!await rootDir.exists()) {
      await rootDir.create(recursive: true);
    }
    return rootDir;
  }

  /// 稳定哈希（FNV-1a 64 位），不用 Dart 随机化的 String.hashCode。
  static String keyFor(String sourcePath) {
    int hash = 0xcbf29ce484222325; // FNV offset basis
    const int prime = 0x100000001b3;
    for (final int code in utf8.encode(sourcePath)) {
      hash ^= code;
      // Dart int 为 64 位有符号，乘法天然回绕，符合 FNV 语义。
      hash = hash * prime;
    }
    return (hash.toUnsigned(64).toRadixString(16)).padLeft(16, '0');
  }

  File fileFor(String key) => File('${rootDir.path}/$key.img');
  File metaFor(String key) => File('${rootDir.path}/$key.json');

  /// 同步读缓存（构建首帧用，避免异步空窗）。
  File? cached(String key) {
    final File f = fileFor(key);
    return f.existsSync() ? f : null;
  }

  /// 下载并原子落盘；命中 key 的并发调用共享同一次任务。
  /// 任一镜像成功即返回缓存文件，全部失败返回 null（保留旧缓存）。
  Future<File?> refresh({
    required String sourcePath,
    required String label,
    required List<Uri> uris,
  }) {
    final String key = keyFor(sourcePath);
    final Future<File?>? ongoing = _inFlight[key];
    if (ongoing != null) return ongoing;
    final Future<File?> task = _doRefresh(
      key: key,
      sourcePath: sourcePath,
      label: label,
      uris: uris,
    );
    _inFlight[key] = task;
    task.whenComplete(() => _inFlight.remove(key));
    return task;
  }

  Future<File?> _doRefresh({
    required String key,
    required String sourcePath,
    required String label,
    required List<Uri> uris,
  }) async {
    await _ensureDir();
    for (final Uri uri in uris) {
      try {
        final Uint8List bytes = await _fetcher(uri);
        if (bytes.isEmpty) continue;
        final Directory dir = await _ensureDir();
        final File tmp = File('${dir.path}/$key.tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        final File target = fileFor(key);
        if (await target.exists()) await target.delete();
        await tmp.rename(target.path);
        await metaFor(key).writeAsString(
          jsonEncode(<String, dynamic>{
            'key': key,
            'sourcePath': sourcePath,
            'label': label,
            'bytes': bytes.length,
            'cachedAt': DateTime.now().toIso8601String(),
          }),
          flush: true,
        );
        return target;
      } catch (_) {
        // 换下一个镜像。
      }
    }
    return null;
  }

  /// 已缓存条目（按缓存时间倒序）。元数据缺失的旧文件按裸文件计入。
  Future<List<CoverCacheEntry>> entries() async {
    final Directory dir = await _ensureDir();
    final List<CoverCacheEntry> out = <CoverCacheEntry>[];
    for (final FileSystemEntity entity in dir.listSync(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.img')) continue;
      final String name = entity.path.split(Platform.pathSeparator).last;
      final String key = name.substring(0, name.length - 4);
      final File metaFile = metaFor(key);
      String label = key;
      String sourcePath = '';
      DateTime cachedAt = DateTime.fromMillisecondsSinceEpoch(
        entity.statSync().modified.millisecondsSinceEpoch,
      );
      if (await metaFile.exists()) {
        try {
          final Map<String, dynamic> m =
              jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
          label = m['label']?.toString() ?? key;
          sourcePath = m['sourcePath']?.toString() ?? '';
          final DateTime? parsed = DateTime.tryParse(m['cachedAt']?.toString() ?? '');
          if (parsed != null) cachedAt = parsed;
        } catch (_) {
          // 元数据损坏不影响条目展示。
        }
      }
      out.add(CoverCacheEntry(
        key: key,
        sourcePath: sourcePath,
        label: label,
        bytes: entity.statSync().size,
        cachedAt: cachedAt,
      ));
    }
    out.sort((CoverCacheEntry a, CoverCacheEntry b) =>
        b.cachedAt.compareTo(a.cachedAt));
    return out;
  }

  Future<int> totalBytes() async {
    int total = 0;
    for (final CoverCacheEntry e in await entries()) {
      total += e.bytes;
    }
    return total;
  }

  /// 删除单张封面（图片 + 元数据）。
  Future<void> clearOne(String key) async {
    try {
      if (await fileFor(key).exists()) await fileFor(key).delete();
    } catch (_) {}
    try {
      if (await metaFor(key).exists()) await metaFor(key).delete();
    } catch (_) {}
  }

  /// 清空全部封面缓存。
  Future<void> clearAll() async {
    final Directory dir = await _ensureDir();
    for (final FileSystemEntity entity in dir.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final String name = entity.path.split(Platform.pathSeparator).last;
      if (name.endsWith('.img') || name.endsWith('.json') || name.endsWith('.tmp')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }
}

/// 应用封面缓存目录：`<appDocs>/cache/covers`。
Future<CoverCache> createCoverCache() async {
  final Directory docs = await resolveAppDocsDir();
  return CoverCache(rootDir: Directory('${docs.path}/cache/covers'));
}

/// 封面缓存实例（全局单例语义，Provider 缓存实例本身）。
final coverCacheProvider = FutureProvider<CoverCache>((Ref ref) async {
  return createCoverCache();
});
