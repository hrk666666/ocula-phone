import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/mirror_pool.dart';

/// 可控的假传输层：按 host 配置延迟与响应，记录请求过的 URI。
class _FakeTransport implements MirrorTransport {
  final Map<String, Future<MirrorResponse> Function(Uri)> _handlers =
      <String, Future<MirrorResponse> Function(Uri)>{};
  final List<Uri> requested = <Uri>[];

  void serve(String host, int status, String body, {Duration delay = Duration.zero}) {
    _handlers[host] = (Uri _) async {
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      return MirrorResponse(status, body);
    };
  }

  @override
  Future<MirrorResponse> get(Uri uri, {Duration timeout = const Duration(seconds: 8)}) async {
    requested.add(uri);
    final Future<MirrorResponse> Function(Uri)? handler = _handlers[uri.host];
    if (handler == null) return const MirrorResponse(404, '');
    return handler(uri);
  }
}

const MirrorNode _nodeA = MirrorNode(
  id: 'node-a',
  name: 'A',
  url: 'https://a.test',
  urlTemplate: '{node_url}/{github_url}',
  latencyMs: 10,
);
const MirrorNode _nodeB = MirrorNode(
  id: 'node-b',
  name: 'B',
  url: 'https://b.test',
  urlTemplate: 'https://{node_url}/gh/{owner}/{repo}@{ref}/{path}',
  latencyMs: 20,
);

void main() {
  group('MirrorNode URL 模板', () {
    test('内置节点：raw 直连、jsDelivr、通用代理各自拼法正确', () {
      final MirrorNode raw = kBuiltinMirrorNodes[0];
      expect(
        raw.rawUri(owner: 'o', repo: 'r', ref: 'main', path: 'version.json').toString(),
        'https://raw.githubusercontent.com/o/r/main/version.json',
      );

      final MirrorNode jsdelivr = kBuiltinMirrorNodes[1];
      expect(
        jsdelivr.rawUri(owner: 'o', repo: 'r', ref: 'v1', path: 'catalog.abcd1234.json').toString(),
        'https://cdn.jsdelivr.net/gh/o/r@v1/catalog.abcd1234.json',
      );

      final MirrorNode ghProxy = kBuiltinMirrorNodes[2];
      expect(
        ghProxy.rawUri(owner: 'o', repo: 'r', ref: 'main', path: 'version.json').toString(),
        'https://edgeone.gh-proxy.org/https://raw.githubusercontent.com/o/r/main/version.json',
      );
    });

    test('MirrorHub 节点（无 url_template）走 contract.raw', () {
      final MirrorNode hubNode = MirrorNode(
        id: 'hub-node',
        name: 'HubNode',
        url: 'https://hub.test',
        source: 'mirrorhub',
      );
      expect(
        hubNode.rawUri(owner: 'o', repo: 'r', ref: 'main', path: 'version.json').toString(),
        'https://hub.test/https://raw.githubusercontent.com/o/r/main/version.json',
      );
    });

    test('不含协议的模板用完整 url 填充 node_url', () {
      expect(
        _nodeA.rawUri(owner: 'o', repo: 'r', ref: 'main', path: 'p').toString(),
        'https://a.test/https://raw.githubusercontent.com/o/r/main/p',
      );
    });
  });

  group('内容文件先回先赢', () {
    test('快节点先回，被记忆为 best', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, 'fast', delay: const Duration(milliseconds: 10))
        ..serve('b.test', 200, 'slow', delay: const Duration(milliseconds: 200));
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA, _nodeB]);

      final String body = await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      expect(body, 'fast');
      expect(pool.bestNodeId, 'node-a');
    });

    test('全部失败抛 MirrorException', () async {
      final _FakeTransport t = _FakeTransport();
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA, _nodeB]);
      await expectLater(
        pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p'),
        throwsA(isA<MirrorException>()),
      );
    });
  });

  group('版本指针交叉校验', () {
    test('快但旧的节点不会胜出：取 v 最大者', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, jsonEncode(<String, dynamic>{'v': 1, 'sha': 'oldsha0000'}), delay: const Duration(milliseconds: 15))
        ..serve('b.test', 200, jsonEncode(<String, dynamic>{'v': 5, 'sha': 'newsha0000'}), delay: const Duration(milliseconds: 150));
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA, _nodeB]);

      final CatalogVersion ver = await pool.fetchVersionPointer(owner: 'o', repo: 'r');
      expect(ver.v, 5);
      expect(ver.sha, 'newsha0000');
      expect(ver.provisional, isFalse);
    });

    test('慢节点超出窗口：先返回窗口内最大值并标 provisional', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, jsonEncode(<String, dynamic>{'v': 2, 'sha': 'asha'}), delay: const Duration(milliseconds: 10))
        ..serve('b.test', 200, jsonEncode(<String, dynamic>{'v': 9, 'sha': 'bsha'}), delay: const Duration(milliseconds: 600));
      final MirrorPool pool = MirrorPool(
        transport: t,
        builtin: const <MirrorNode>[_nodeA, _nodeB],
        window: const Duration(milliseconds: 200),
      );

      final CatalogVersion ver = await pool.fetchVersionPointer(owner: 'o', repo: 'r');
      expect(ver.v, 2);
      expect(ver.provisional, isTrue);
    });

    test('坏 JSON 的节点被记为失败，不影响其它节点', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, 'not-json', delay: const Duration(milliseconds: 5))
        ..serve('b.test', 200, jsonEncode(<String, dynamic>{'v': 3, 'sha': 'sha3'}), delay: const Duration(milliseconds: 20));
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA, _nodeB]);

      final CatalogVersion ver = await pool.fetchVersionPointer(owner: 'o', repo: 'r');
      expect(ver.sha, 'sha3');
      expect(ver.nodeId, 'node-b');
    });
  });

  group('失败降权与冷却', () {
    test('连续失败达阈值进入冷却，后续请求不再打该节点', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 500, '')
        ..serve('b.test', 200, 'ok');
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA, _nodeB]);

      // 第一轮：a 失败（计数 1），b 成功
      await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      // 第二轮：a 再失败（计数 2 → 冷却），b 成功
      await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      final int before = t.requested.where((Uri u) => u.host == 'a.test').length;
      expect(before, 2);
      expect(pool.isAvailable(_nodeA), isFalse);
      expect(pool.isAvailable(_nodeB), isTrue);

      // 第三轮：a 已冷却，不再请求
      await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      expect(t.requested.where((Uri u) => u.host == 'a.test').length, before);
    });
  });

  group('MirrorHub 动态节点池', () {
    test('过滤未校验 / 不支持 raw，按延迟排序取前 12，去重内置', () async {
      final List<Map<String, dynamic>> nodes = <Map<String, dynamic>>[
        <String, dynamic>{'id': 'jsdelivr-cdn', 'domain': 'cdn.jsdelivr.net', 'verified': true, 'capabilities': <String>['raw'], 'latency_ms': 5},
        <String, dynamic>{'id': 'bad-verified', 'domain': 'bad.test', 'verified': false, 'capabilities': <String>['raw'], 'latency_ms': 1},
        <String, dynamic>{'id': 'no-raw', 'domain': 'noraw.test', 'verified': true, 'capabilities': <String>['release'], 'latency_ms': 2},
      ];
      for (int i = 0; i < 16; i++) {
        nodes.add(<String, dynamic>{
          'id': 'n$i',
          'domain': 'n$i.test',
          'name': 'Node $i',
          'verified': true,
          'capabilities': <String>['raw', 'release'],
          'latency_ms': 100 - i,
        });
      }
      final String body = jsonEncode(<String, dynamic>{
        'schema_version': '1',
        'attribution_text': '节点由 MirrorHub 提供',
        'attribution_url': 'https://github.com/mihsian77/MirrorHub',
        'nodes': nodes,
      });
      final _FakeTransport t = _FakeTransport()..serve('a.test', 200, body);
      final MirrorPool pool = MirrorPool(transport: t, builtin: <MirrorNode>[_nodeA, kBuiltinMirrorNodes[1]]);

      final int count = await pool.refreshFromHub();
      expect(count, 12);
      expect(pool.nodesUpdatedAt, isNotNull);
      final List<MirrorNode> dyn = pool.nodes.where((MirrorNode n) => n.source == 'mirrorhub').toList();
      expect(dyn.length, 12);
      // 快速节点（latency 小）在前：n15 = 85ms 最快
      expect(dyn.first.id, 'n15');
      expect(dyn.map((MirrorNode n) => n.id), isNot(contains('bad-verified')));
      expect(dyn.map((MirrorNode n) => n.id), isNot(contains('no-raw')));
      // 内置已含的 jsdelivr-cdn 不重复进入动态池
      expect(dyn.map((MirrorNode n) => n.id), isNot(contains('jsdelivr-cdn')));
      expect(pool.attributionText, '节点由 MirrorHub 提供');
    });
  });

  group('手动固定节点与自动策略', () {
    test('固定节点后只请求该节点，取消固定恢复自动', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, 'A')
        ..serve('b.test', 200, 'B');
      final MirrorPool pool = MirrorPool(
        transport: t,
        builtin: const <MirrorNode>[_nodeA, _nodeB],
      );

      pool.pinNode('node-b');
      expect(pool.pinnedNodeId, 'node-b');
      expect(pool.pinnedNode?.id, 'node-b');
      final String body = await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      expect(body, 'B');
      expect(t.requested.every((Uri u) => u.host == 'b.test'), isTrue);

      t.requested.clear();
      pool.pinNode(null);
      expect(pool.pinnedNodeId, isNull);
      await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      // 自动模式下两个节点都参与并发探测
      expect(t.requested.map((Uri u) => u.host), containsAll(<String>['a.test', 'b.test']));
    });

    test('未知节点 id 不会被固定', () {
      final MirrorPool pool = MirrorPool(
        transport: _FakeTransport(),
        builtin: const <MirrorNode>[_nodeA],
      );
      pool.pinNode('ghost');
      expect(pool.pinnedNodeId, isNull);
    });

    test('关闭自动选优后只请求第一个可用节点', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, 'A')
        ..serve('b.test', 200, 'B');
      final MirrorPool pool = MirrorPool(
        transport: t,
        builtin: const <MirrorNode>[_nodeA, _nodeB],
      );
      pool.autoSelectFastest = false;
      await pool.fetchText(owner: 'o', repo: 'r', ref: 'main', path: 'p');
      expect(t.requested.length, 1);
      expect(t.requested.first.host, 'a.test');
    });

    test('cacheBust 给 version.json 追加时间戳查询参数，普通请求不带', () async {
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, jsonEncode(<String, dynamic>{'v': 1, 'sha': 'sha1'}));
      final MirrorPool pool = MirrorPool(
        transport: t,
        builtin: const <MirrorNode>[_nodeA],
      );

      await pool.fetchVersionPointer(owner: 'o', repo: 'r');
      expect(t.requested.last.queryParameters.containsKey('_'), isFalse);

      t.requested.clear();
      await pool.fetchVersionPointer(owner: 'o', repo: 'r', cacheBust: true);
      expect(t.requested.last.queryParameters.containsKey('_'), isTrue);
      expect(t.requested.last.queryParameters['_']!.isNotEmpty, isTrue);
    });
  });

  group('CatalogRepository 版本化拉取', () {
    test('version.json 的 file 字段优先于 sha8 回退（发布脚本写的内容寻址文件名）', () async {
      const String sha = 'abcdef1234567890abcdef1234567890abcdef12';
      final String versionBody = jsonEncode(<String, dynamic>{
        'v': 3,
        'sha': sha,
        'file': 'catalog.deadbeef.json',
      });
      final String catalogBody = jsonEncode(<String, dynamic>{
        'schema': 2,
        'updated': '2026-12-19',
        'games': <Map<String, dynamic>>[],
      });
      final _FakeTransport t = _FakeTransport();
      t._handlers['a.test'] = (Uri uri) async {
        if (uri.path.endsWith('version.json')) {
          return MirrorResponse(200, versionBody);
        }
        if (uri.path.endsWith('catalog.deadbeef.json')) {
          return MirrorResponse(200, catalogBody);
        }
        return const MirrorResponse(404, '');
      };
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA]);
      final CatalogRepository repo = CatalogRepository(pool: pool, owner: 'o', repo: 'r');

      final CatalogSnapshot snap = await repo.load();
      expect(snap.version.file, 'catalog.deadbeef.json');
      expect(snap.catalog.games, isEmpty);

      final List<String> urls = t.requested.map((Uri u) => u.toString()).toList();
      expect(urls.any((String u) => u.contains('$sha/catalog.deadbeef.json')), isTrue);
      expect(urls.any((String u) => u.contains('catalog.abcdef12.json')), isFalse);
    });

    test('先取 version 指针，再用 sha 固定 ref 取 catalog.<sha8>.json', () async {
      const String sha = 'abcdef1234567890abcdef1234567890abcdef12';
      final String versionBody = jsonEncode(<String, dynamic>{'v': 7, 'sha': sha});
      final String catalogBody = jsonEncode(<String, dynamic>{
        'schema': 2,
        'updated': '2026-12-18T00:00:00Z',
        'games': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'senren-banka',
            'title': '千恋＊万花',
            'tags': <String>['恋爱', '喜剧'],
            'cover': 'games/senren-banka/cover.12345678.webp',
            'packageUrl': 'https://pan.quark.cn/s/xxxx',
            'latestVersion': '1.0.0',
            'package': <String, dynamic>{
              'size': 1024,
              'blake3': 'abc',
              'fileCount': 3,
              'encryption': 'aes-256-zip-ae2',
              'keyId': 'k01',
            },
          },
        ],
      });
      final _FakeTransport t = _FakeTransport()
        ..serve('a.test', 200, versionBody);

      // 同一 host 需按路径分流：version.json / catalog 分别应答
      t._handlers.clear();
      t._handlers['a.test'] = (Uri uri) async {
        if (uri.path.endsWith('version.json')) {
          return MirrorResponse(200, versionBody);
        }
        if (uri.path.endsWith('catalog.abcdef12.json')) {
          return MirrorResponse(200, catalogBody);
        }
        return const MirrorResponse(404, '');
      };
      final MirrorPool pool = MirrorPool(transport: t, builtin: const <MirrorNode>[_nodeA]);
      final CatalogRepository repo = CatalogRepository(pool: pool, owner: 'o', repo: 'r');

      final CatalogSnapshot snap = await repo.load();
      expect(snap.version.v, 7);
      expect(snap.catalog.games.length, 1);
      expect(snap.catalog.games.first.title, '千恋＊万花');
      expect(snap.catalog.games.first.pkg?.keyId, 'k01');

      // 请求里必须出现 sha 固定的 ref，绝不请求 @main
      final List<String> urls = t.requested.map((Uri u) => u.toString()).toList();
      expect(urls.any((String u) => u.contains('$sha/catalog.abcdef12.json')), isTrue);
      expect(urls.any((String u) => u.contains('@main/catalog')), isFalse);

      // 第二次 load 走内存缓存，不再发请求
      final int before = t.requested.length;
      await repo.load();
      expect(t.requested.length, before);

      // 资源 URL 走当前 best 节点
      final List<Uri> covers = repo.assetUris(snap.catalog.games.first.cover);
      expect(covers.first.toString(), contains('games/senren-banka/cover.12345678.webp'));
    });
  });
}
