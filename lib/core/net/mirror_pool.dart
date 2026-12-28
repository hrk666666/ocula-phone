import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 一次 HTTP GET 的结果（只关心文本接口，二进制下载不走这里）。
class MirrorResponse {
  const MirrorResponse(this.status, this.body);

  final int status;
  final String body;
}

/// HTTP 抽象：测试注入 FakeMirrorTransport，真机走 [HttpMirrorTransport]。
abstract class MirrorTransport {
  Future<MirrorResponse> get(Uri uri, {Duration timeout});
}

/// 默认实现：`dart:io` 直连，不引入额外依赖。
class HttpMirrorTransport implements MirrorTransport {
  HttpMirrorTransport({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  /// 单次响应体的硬上限，防止坏节点灌超大数据打爆内存。
  static const int maxBodyBytes = 4 * 1024 * 1024;

  @override
  Future<MirrorResponse> get(Uri uri, {Duration timeout = const Duration(seconds: 8)}) async {
    final HttpClientRequest request = await _client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final HttpClientResponse response = await request.close().timeout(timeout);
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in response.timeout(timeout)) {
      builder.add(chunk);
      if (builder.length > maxBodyBytes) {
        throw const HttpException('响应体超过上限');
      }
    }
    final String body = utf8.decode(builder.takeBytes(), allowMalformed: true);
    return MirrorResponse(response.statusCode, body);
  }
}

/// 镜像池异常（页面直接展示 message）。
class MirrorException implements Exception {
  const MirrorException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一个 raw 文件镜像节点。
///
/// 模板规则来自 MirrorHub README（`docs/integration.md`）：
/// - 模板里自带 `https://` 时 `{node_url}` 只填域名；
/// - 模板没写协议时 `{node_url}` 填完整 url（含 `https://`）；
/// - MirrorHub `active-nodes.json` 的节点不带 `url_template`，统一套 `contract.raw`
///   （`{node}/https://raw.githubusercontent.com/{owner}/{repo}/{ref}/{path}`）。
class MirrorNode {
  const MirrorNode({
    required this.id,
    required this.name,
    required this.url,
    this.urlTemplate,
    this.capabilities = const <String>['raw'],
    this.latencyMs,
    this.source = 'builtin',
  });

  final String id;
  final String name;

  /// 节点根地址，含协议，如 `https://cdn.jsdelivr.net`。
  final String url;

  /// 节点自带 URL 模板（内置节点 / mirrors.json 节点有）。
  final String? urlTemplate;

  final List<String> capabilities;

  /// MirrorHub 巡检得到的延迟（毫秒）；内置节点是写死的参考值。
  final int? latencyMs;

  /// `builtin`（保底 6 个）或 `mirrorhub`（动态池）。
  final String source;

  bool get supportsRaw => capabilities.contains('raw');

  /// 拼出 raw 文件 URL。
  Uri rawUri({
    required String owner,
    required String repo,
    required String ref,
    required String path,
  }) {
    final String githubRaw = 'https://raw.githubusercontent.com/$owner/$repo/$ref/$path';
    final String? template = urlTemplate;
    if (template == null) {
      // contract.raw
      return Uri.parse('$url/$githubRaw');
    }
    final String nodeUrl = template.contains('://') ? Uri.parse(url).host : url;
    final String rendered = template
        .replaceAll('{node_url}', nodeUrl)
        .replaceAll('{github_url}', githubRaw)
        .replaceAll('{owner}', owner)
        .replaceAll('{repo}', repo)
        .replaceAll('{ref}', ref)
        .replaceAll('{path}', path);
    return Uri.parse(rendered);
  }
}

/// 保底 6 节点：从 MirrorHub 现役 `mirrors.json` 取的条目（2026-12 快照），
/// 动态池全挂或不达时仍可用。第二个 jsDelivr 节点是 CDN 直连、其余是通用前缀代理。
const List<MirrorNode> kBuiltinMirrorNodes = <MirrorNode>[
  MirrorNode(
    id: 'raw-github',
    name: 'GitHub 直连',
    url: 'https://raw.githubusercontent.com',
    urlTemplate: 'https://{node_url}/{owner}/{repo}/{ref}/{path}',
  ),
  MirrorNode(
    id: 'jsdelivr-cdn',
    name: 'jsDelivr',
    url: 'https://cdn.jsdelivr.net',
    urlTemplate: 'https://{node_url}/gh/{owner}/{repo}@{ref}/{path}',
    latencyMs: 40,
  ),
  MirrorNode(
    id: 'edgeone-gh-proxy-org',
    name: 'gh-proxy.org (EdgeOne)',
    url: 'https://edgeone.gh-proxy.org',
    urlTemplate: '{node_url}/{github_url}',
    latencyMs: 72,
  ),
  MirrorNode(
    id: 'edgeone-gh-proxy-com',
    name: 'gh-proxy.com (EdgeOne)',
    url: 'https://edgeone.gh-proxy.com',
    urlTemplate: '{node_url}/{github_url}',
    latencyMs: 132,
  ),
  MirrorNode(
    id: 'ghproxy-net',
    name: 'ghproxy.net',
    url: 'https://ghproxy.net',
    urlTemplate: '{node_url}/{github_url}',
    latencyMs: 429,
  ),
  MirrorNode(
    id: 'jsdelivr-gcore',
    name: 'jsDelivr (Gcore)',
    url: 'https://gcore.jsdelivr.net',
    urlTemplate: 'https://{node_url}/gh/{owner}/{repo}@{ref}/{path}',
    latencyMs: 129,
  ),
];

/// 版本指针（`version.json`）：`{"v": 12, "sha": "<commit>", "updated": "..."}`。
class CatalogVersion {
  const CatalogVersion({
    required this.v,
    required this.sha,
    this.file = '',
    this.provisional = false,
    this.nodeId,
  });

  /// 单调递增的版本号，防"快但旧"的缓存节点胜出。
  final int v;

  /// 发布提交的 commit SHA：后续内容 URL 全部锁到这个 SHA。
  final String sha;

  /// 清单文件名（如 `catalog.3ae7d805.json`）；缺省时调用方回退 `catalog.<sha前8>.json`。
  final String file;

  /// 窗口内没等到全部节点返回（结果可能偏旧），调用方可以稍后复核。
  final bool provisional;

  final String? nodeId;
}

/// 镜像池（§决策二 / §决策三）：
///
/// - 保底 6 节点 + MirrorHub 动态前 12 节点（[refreshFromHub]）；
/// - 内容文件先回先赢（URL 内容寻址，旧缓存不会命中）；
/// - 指针文件 `version.json` 短窗口交叉校验，取 `v` 最大者；
/// - 失败连续 2 次进入 5 分钟冷却，成功即恢复；胜出节点记为 best 下次优先。
class MirrorPool {
  MirrorPool({
    MirrorTransport? transport,
    List<MirrorNode>? builtin,
    this.window = const Duration(milliseconds: 300),
    this.cooldownFailures = 2,
    this.cooldown = const Duration(minutes: 5),
  })  : transport = transport ?? HttpMirrorTransport(),
        _builtin = builtin ?? kBuiltinMirrorNodes;

  /// MirrorHub 数据仓库与节点清单路径（自举：这份清单也在 GitHub 上）。
  static const String hubOwner = 'mihsian77';
  static const String hubRepo = 'MirrorHub';
  static const String hubRef = 'main';
  static const String hubNodesPath = 'active-nodes.json';

  /// 动态池取前 N 个（按延迟排序、已过滤 verified + raw）。
  static const int maxDynamicNodes = 12;

  final MirrorTransport transport;
  final Duration window;
  final int cooldownFailures;
  final Duration cooldown;

  final List<MirrorNode> _builtin;
  final List<MirrorNode> _dynamic = <MirrorNode>[];
  final Map<String, int> _failures = <String, int>{};
  final Map<String, DateTime> _cooldownUntil = <String, DateTime>{};
  String? _bestId;
  String? _pinnedNodeId;

  /// 是否自动并发测速选最快。关闭时只按内置顺序取第一个可用节点（确定性）。
  bool autoSelectFastest = true;
  DateTime? _nodesUpdatedAt;
  String _attributionText = '节点由 MirrorHub 提供';
  String _attributionUrl = 'https://github.com/mihsian77/MirrorHub';

  /// 上游要求的来源声明（设置页必现，MirrorHub usage_policy 要求保留）。
  String get attributionText => _attributionText;
  String get attributionUrl => _attributionUrl;

  String? get bestNodeId => _bestId;
  DateTime? get nodesUpdatedAt => _nodesUpdatedAt;
  int get dynamicNodeCount => _dynamic.length;
  List<MirrorNode> get nodes => <MirrorNode>[..._builtin, ..._dynamic];

  /// 用户手动固定的节点 id；null 表示自动测速选优。
  String? get pinnedNodeId => _pinnedNodeId;

  /// 固定到指定节点；传 null 恢复自动。仅接受当前池内支持 raw 的节点。
  void pinNode(String? id) {
    if (id == null) {
      _pinnedNodeId = null;
      return;
    }
    final bool known = nodes.any((MirrorNode n) => n.id == id && n.supportsRaw);
    if (known) _pinnedNodeId = id;
  }

  /// 当前固定节点对象（未固定或节点已不在池中时返回 null）。
  MirrorNode? get pinnedNode {
    final String? id = _pinnedNodeId;
    if (id == null) return null;
    for (final MirrorNode n in nodes) {
      if (n.id == id && n.supportsRaw) return n;
    }
    return null;
  }

  /// 节点当前是否可用（不在冷却期）。
  bool isAvailable(MirrorNode node, [DateTime? now]) {
    final DateTime? until = _cooldownUntil[node.id];
    if (until == null) return true;
    return !(now ?? DateTime.now()).isBefore(until);
  }

  List<MirrorNode> _candidates() {
    final DateTime now = DateTime.now();
    // 手动固定：只走该节点（即便处于冷却也尊重用户选择，失败后由调用方报错）。
    final MirrorNode? pinned = pinnedNode;
    if (pinned != null) return <MirrorNode>[pinned];
    final List<MirrorNode> healthy = <MirrorNode>[];
    final List<MirrorNode> cooling = <MirrorNode>[];
    for (final MirrorNode node in nodes) {
      if (!node.supportsRaw) continue;
      (isAvailable(node, now) ? healthy : cooling).add(node);
    }
    healthy.sort((MirrorNode a, MirrorNode b) {
      if (a.id == _bestId) return -1;
      if (b.id == _bestId) return 1;
      return (a.latencyMs ?? 1 << 30).compareTo(b.latencyMs ?? 1 << 30);
    });
    // 冷却中的节点不参与（连续失败 N 次即退出池）；全池都在冷却时破例重试，避免全灭。
    final List<MirrorNode> pool = healthy.isNotEmpty ? healthy : cooling;
    // 关闭自动测速：只取排序后的第一个可用节点，不并发、不记忆 best。
    if (!autoSelectFastest && pool.isNotEmpty) return <MirrorNode>[pool.first];
    return pool;
  }

  void _recordFailure(MirrorNode node) {
    final int fails = (_failures[node.id] ?? 0) + 1;
    _failures[node.id] = fails;
    if (fails >= cooldownFailures) {
      _cooldownUntil[node.id] = DateTime.now().add(cooldown);
    }
  }

  void _recordSuccess(MirrorNode node) {
    _failures.remove(node.id);
    _cooldownUntil.remove(node.id);
  }

  Future<String?> _get(MirrorNode node, Uri uri, Duration timeout) async {
    try {
      final MirrorResponse res = await transport.get(uri, timeout: timeout);
      if (res.status == 200 && res.body.trim().isNotEmpty) {
        _recordSuccess(node);
        return res.body;
      }
    } catch (_) {
      // 网络异常 / 超时，按失败计
    }
    _recordFailure(node);
    return null;
  }

  /// 内容文件的候选 URL 列表（best 节点在前），供图片这类允许换源重试的调用方用。
  List<Uri> rawUris({
    required String owner,
    required String repo,
    required String ref,
    required String path,
  }) {
    return _candidates()
        .map((MirrorNode n) => n.rawUri(owner: owner, repo: repo, ref: ref, path: path))
        .toList(growable: false);
  }

  /// 取内容文件（URL 已内容寻址，先回先赢即可）。
  Future<String> fetchText({
    required String owner,
    required String repo,
    required String ref,
    required String path,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final List<MirrorNode> candidates = _candidates();
    if (candidates.isEmpty) {
      throw const MirrorException('没有可用的镜像节点');
    }
    final Completer<String> first = Completer<String>();
    int pending = candidates.length;
    for (final MirrorNode node in candidates) {
      unawaited(_get(node, node.rawUri(owner: owner, repo: repo, ref: ref, path: path), timeout)
          .then((String? body) {
        pending--;
        if (body != null) {
          _bestId = node.id;
          if (!first.isCompleted) first.complete(body);
        } else if (pending == 0 && !first.isCompleted) {
          first.completeError(const MirrorException('所有镜像均不可用'));
        }
      }));
    }
    return first.future;
  }

  /// 取版本指针 `version.json`：并发 + 短窗口交叉校验，取 `v` 最大者。
  ///
  /// 单节点先回先赢在这里会输给"响应极快但有旧缓存"的节点，所以必须等窗口。
  Future<CatalogVersion> fetchVersionPointer({
    required String owner,
    required String repo,
    String ref = 'main',
    String path = 'version.json',
    Duration timeout = const Duration(seconds: 6),
    bool cacheBust = false,
  }) async {
    final List<MirrorNode> candidates = _candidates();
    if (candidates.isEmpty) {
      throw const MirrorException('没有可用的镜像节点');
    }
    // version.json 是固定 URL，CDN 可能缓存旧指针。强制刷新时追加时间戳查询参数穿透缓存。
    // 内容寻址的 catalog.<sha8>.json 本身 URL 唯一，不需要破缓存。
    final String bust = cacheBust
        ? DateTime.now().microsecondsSinceEpoch.toString()
        : '';
    final List<CatalogVersion> found = <CatalogVersion>[];
    final Completer<void> allDone = Completer<void>();
    int pending = candidates.length;
    for (final MirrorNode node in candidates) {
      Uri uri = node.rawUri(owner: owner, repo: repo, ref: ref, path: path);
      if (cacheBust) {
        uri = uri.replace(queryParameters: <String, String>{
          ...uri.queryParameters,
          '_': bust,
        });
      }
      unawaited(_get(node, uri, timeout)
          .then((String? body) {
        pending--;
        if (body != null) {
          try {
            final Object? decoded = jsonDecode(body);
            if (decoded is Map) {
              final Map<String, dynamic> m = Map<String, dynamic>.from(decoded);
              final int v = m['v'] is num ? (m['v'] as num).toInt() : 0;
              final String sha = m['sha']?.toString() ?? '';
              final String file = m['file']?.toString() ?? '';
              if (sha.isNotEmpty) {
                found.add(CatalogVersion(v: v, sha: sha, file: file, nodeId: node.id));
              }
            }
          } catch (_) {
            // 坏包当失败处理（该节点已被 _get 记为成功，这里单独降权）
            _recordFailure(node);
          }
        }
        if (pending == 0 && !allDone.isCompleted) allDone.complete();
      }));
    }
    await Future.any(<Future<void>>[
      allDone.future,
      Future<void>.delayed(window),
    ]);
    final bool completed = allDone.isCompleted;
    if (found.isEmpty) {
      if (!completed) await allDone.future;
      if (found.isEmpty) {
        throw const MirrorException('无法获取版本指针（version.json）');
      }
    }
    found.sort((CatalogVersion a, CatalogVersion b) => b.v.compareTo(a.v));
    final CatalogVersion best = found.first;
    _bestId = best.nodeId;
    return CatalogVersion(
      v: best.v,
      sha: best.sha,
      file: best.file,
      provisional: !completed,
      nodeId: best.nodeId,
    );
  }

  /// 拉 MirrorHub `active-nodes.json`，过滤（verified + 支持 raw）→ 按延迟排序 → 取前 12。
  ///
  /// 返回动态节点数量；失败抛 [MirrorException]，调用方继续用保底池。
  Future<int> refreshFromHub({Duration timeout = const Duration(seconds: 8)}) async {
    final String body = await fetchText(
      owner: hubOwner,
      repo: hubRepo,
      ref: hubRef,
      path: hubNodesPath,
      timeout: timeout,
    );
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const MirrorException('MirrorHub 节点清单解析失败');
    }
    if (decoded is! Map) {
      throw const MirrorException('MirrorHub 节点清单格式不符');
    }
    final Map<String, dynamic> json = Map<String, dynamic>.from(decoded);
    if (json['attribution_text'] is String) {
      _attributionText = json['attribution_text'] as String;
    }
    if (json['attribution_url'] is String) {
      _attributionUrl = json['attribution_url'] as String;
    }

    final Set<String> builtinIds = _builtin.map((MirrorNode n) => n.id).toSet();
    final List<MirrorNode> picked = <MirrorNode>[];
    final List<dynamic> rawNodes =
        json['nodes'] is List ? (json['nodes'] as List<dynamic>) : const <dynamic>[];
    for (final dynamic item in rawNodes) {
      if (item is! Map) continue;
      final Map<String, dynamic> m = Map<String, dynamic>.from(item);
      if (m['verified'] != true) continue;
      final List<dynamic> caps = m['capabilities'] is List
          ? (m['capabilities'] as List<dynamic>)
          : const <dynamic>[];
      if (!caps.contains('raw')) continue;
      final String domain = m['domain']?.toString() ?? '';
      final String id = m['id']?.toString() ?? domain;
      if (domain.isEmpty || builtinIds.contains(id)) continue;
      picked.add(MirrorNode(
        id: id,
        name: m['name']?.toString() ?? domain,
        url: 'https://$domain',
        capabilities: caps.map((dynamic e) => e.toString()).toList(growable: false),
        latencyMs: m['latency_ms'] is num ? (m['latency_ms'] as num).toInt() : null,
        source: 'mirrorhub',
      ));
    }
    picked.sort((MirrorNode a, MirrorNode b) =>
        (a.latencyMs ?? 1 << 30).compareTo(b.latencyMs ?? 1 << 30));
    _dynamic
      ..clear()
      ..addAll(picked.take(maxDynamicNodes));
    _nodesUpdatedAt = DateTime.now();
    return _dynamic.length;
  }
}
