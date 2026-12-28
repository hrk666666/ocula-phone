// Linux 桌面自检（每次交付前跑一遍）。
//
// 运行（无显示器环境用 xvfb）：
//   cd phone_app
//   xvfb-run -a -s "-screen 0 1440x900x24" \
//     /opt/flutter-sdk/flutter/bin/flutter test integration_test/selfcheck_test.dart -d linux
//
// 覆盖两条链路：
// 1. 真实外网：真实清单仓库（GitHub raw / jsDelivr 镜像池）能拉到 `version.json` 与清单，
//    页面不出现「清单拉取失败」——验证 release 包的联网权限与镜像池可用；
// 2. 本地假仓库：本机起 HTTP 服务提供 4 部作品 + 公告/更新数据，走完整界面流程
//    （启动公告弹窗 → 游戏库 → 浏览列表 → 作品详情 → 设置/关于）。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:integration_test/integration_test.dart';
import 'package:vn_phone/app.dart';
import 'package:vn_phone/core/app/app_state_providers.dart';
import 'package:vn_phone/core/app/app_state_store.dart';
import 'package:vn_phone/core/game/local_game_repository.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/mirror_pool.dart';
import 'package:vn_phone/core/net/network_providers.dart';
import 'package:vn_phone/features/browse/game_detail_page.dart';
import 'package:vn_phone/features/library/library_providers.dart';
import 'package:vn_phone/features/shell/home_shell.dart';
import 'package:vn_phone/main.dart' as app;
import 'package:vn_phone/src/rust/frb_generated.dart';

/// 轮询等待条件成立（Live binding 下每次 pump 都会真实等待一小段时间）。
Future<void> waitFor(
  WidgetTester tester,
  bool Function() done, {
  Duration timeout = const Duration(seconds: 40),
  String reason = '',
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (done()) return;
    await tester.pump(const Duration(milliseconds: 120));
  }
  fail('等待超时${reason.isEmpty ? '' : '：$reason'}');
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(HomeShell)));

/// 定位仓库里的 `catalog/`（测试进程 cwd 可能是 phone_app 或仓库根）。
Directory _catalogDir() {
  for (final String candidate in <String>['../catalog', 'catalog']) {
    final Directory dir = Directory(candidate);
    if (File('${dir.path}/source/catalog.json').existsSync()) return dir;
  }
  throw StateError('找不到 catalog/source/catalog.json（cwd=${Directory.current.path}）');
}

/// 本地假仓库：按镜像 URL 模板 `<base>/<owner>/<repo>/<ref>/<path>` 提供清单与资源。
class _MockCatalogServer {
  _MockCatalogServer._(this.server, this.catalogDir, this.source);

  final HttpServer server;
  final Directory catalogDir;
  final Map<String, dynamic> source;

  static const String catalogFile = 'catalog.selfcheck.json';

  String get base => 'http://127.0.0.1:${server.port}';

  static Future<_MockCatalogServer> start() async {
    final Directory dir = _catalogDir();
    final Map<String, dynamic> source =
        jsonDecode(File('${dir.path}/source/catalog.json').readAsStringSync())
            as Map<String, dynamic>;
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final _MockCatalogServer mock = _MockCatalogServer._(server, dir, source);
    server.listen(mock._handle);
    return mock;
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final List<String> segs = req.uri.pathSegments;
      // 前 3 段是 owner / repo / ref，后缀才是仓库内路径
      final String rest = segs.length > 3 ? segs.sublist(3).join('/') : '';
      if (rest == 'version.json') {
        _json(req, <String, dynamic>{
          'schema': 2,
          'v': 1,
          'sha': '1111111111111111111111111111111111111111',
          'file': catalogFile,
          'updated': '2026-12-20',
        });
      } else if (rest == catalogFile) {
        _json(req, source);
      } else if (rest.startsWith('games/')) {
        final File file = File('${catalogDir.path}/$rest');
        if (!file.existsSync()) {
          req.response.statusCode = 404;
        } else {
          req.response.headers.contentType =
              rest.endsWith('.webp') ? ContentType('image', 'webp') : ContentType.json;
          req.response.add(file.readAsBytesSync());
        }
      } else {
        req.response.statusCode = 404;
      }
    } catch (_) {
      req.response.statusCode = 500;
    }
    await req.response.close();
  }

  void _json(HttpRequest req, Object body) {
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('真实网络：启动后能拉取线上清单，浏览页不报错', (WidgetTester tester) async {
    await app.main();
    await waitFor(
      tester,
      () => find.text('还没有安装游戏').evaluate().isNotEmpty,
      reason: '游戏库应结束加载并显示空态',
    );

    await tester.tap(find.text('浏览'));
    await tester.pump(const Duration(milliseconds: 300));

    // 等清单请求结束：成功或失败（AsyncValue 不再是 loading）
    await waitFor(tester, () {
      final AsyncValue<CatalogSnapshot> state =
          _container(tester).read(catalogProvider);
      return !state.isLoading;
    }, reason: '线上清单请求未结束');

    final AsyncValue<CatalogSnapshot> state =
        _container(tester).read(catalogProvider);
    expect(find.text('清单拉取失败'), findsNothing);
    expect(state.hasError, isFalse, reason: '清单请求失败：${state.error}');

    final CatalogSnapshot snapshot = state.requireValue;
    // 线上清单当前可能是空仓库（发布前）也可能已有作品，两种都要能正常渲染
    if (snapshot.catalog.games.isEmpty) {
      await waitFor(
        tester,
        () => find.text('清单里还没有游戏').evaluate().isNotEmpty,
        reason: '空清单应显示空态',
      );
    } else {
      await waitFor(
        tester,
        () => find.text(snapshot.catalog.games.first.title).evaluate().isNotEmpty,
        reason: '清单里的作品应渲染为卡片',
      );
    }
  });

  testWidgets('本地假仓库：公告弹窗 → 浏览列表 → 详情 → 设置/关于', (WidgetTester tester) async {
    final _MockCatalogServer mock = await tester.runAsync(_MockCatalogServer.start)
        as _MockCatalogServer;
    final Directory temp =
        Directory.systemTemp.createTempSync('vn_selfcheck_');
    addTearDown(() async {
      await mock.stop();
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    await tester.runAsync(() async {
      try {
        await RustLib.init();
      } catch (_) {
        // 上一个用例里的 app.main() 已经初始化过 Rust 桥，这里复用即可
      }
    });

    final MirrorPool pool = MirrorPool(builtin: <MirrorNode>[
      MirrorNode(
        id: 'selfcheck-local',
        name: '本地自检节点',
        url: mock.base,
        urlTemplate: '{node_url}/{owner}/{repo}/{ref}/{path}',
        latencyMs: 1,
      ),
    ]);

    final List<Override> overrides = <Override>[
      mirrorPoolProvider.overrideWithValue(pool),
      localGameRepositoryProvider.overrideWith(
        (Ref ref) async => LocalGameRepository(rootDir: '${temp.path}/vn'),
      ),
      appStateStoreProvider.overrideWith(
        (Ref ref) async => AppStateStore(rootDir: '${temp.path}/vn'),
      ),
    ];

    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: const VnPhoneApp(),
    ));

    // 1) 启动闸门弹出未读公告（清单 notices 第一条）
    final String noticeTitle =
        (mock.source['notices'] as List<dynamic>).first['title'].toString();
    await waitFor(
      tester,
      () => find.text(noticeTitle).evaluate().isNotEmpty,
      reason: '启动后应弹出未读公告「$noticeTitle」',
    );
    await tester.tap(find.text('我知道了'));
    await waitFor(
      tester,
      () => find.text(noticeTitle).evaluate().isEmpty,
      reason: '点「我知道了」应关闭公告弹窗',
    );

    // 2) 游戏库空态
    expect(find.text('还没有安装游戏'), findsOneWidget);

    // 3) 浏览页：4 部作品来自本地假仓库
    await tester.tap(find.text('浏览'));
    await tester.pump(const Duration(milliseconds: 400));
    final List<String> titles = (mock.source['games'] as List<dynamic>)
        .map((dynamic g) => (g as Map<String, dynamic>)['title'].toString())
        .toList();
    // 列表是懒加载 SliverList，视口外卡片不在树上：先等第一张出现，再逐张滚动到位。
    await waitFor(
      tester,
      () => find.text(titles.first).evaluate().isNotEmpty,
      reason: '浏览页应渲染清单首部作品：${titles.first}',
    );
    final Finder scrollable = find.byType(Scrollable).first;
    for (final String title in titles) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget, reason: '作品标题未渲染：$title');
    }
    expect(find.text('清单拉取失败'), findsNothing);

    // 4) 进入详情（共享元素转场后独立路由），展示 meta 的开发商
    await tester.scrollUntilVisible(find.text(titles[2]), 200, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.tap(find.text(titles[2]));
    await waitFor(
      tester,
      () => find.byType(GameDetailPage).evaluate().isNotEmpty,
      reason: '应进入作品详情页',
    );
    final String metaUrl =
        (mock.source['games'] as List<dynamic>)[2]['metaUrl'].toString();
    final String metaBody = File('${mock.catalogDir.path}/$metaUrl').readAsStringSync();
    final String developer =
        (jsonDecode(metaBody) as Map<String, dynamic>)['developer'].toString();
    await waitFor(
      tester,
      () => find.textContaining(developer).evaluate().isNotEmpty,
      reason: '详情页应展示开发商 $developer',
    );

    await tester.pageBack();
    await waitFor(
      tester,
      () => find.byType(GameDetailPage).evaluate().isEmpty,
      reason: '返回应回到浏览页',
    );

    // 5) 设置 → 更新与关于
    await tester.tap(find.text('设置'));
    await tester.pump(const Duration(milliseconds: 400));
    await waitFor(
      tester,
      () => find.text('更新与关于').evaluate().isNotEmpty,
      reason: '设置页应有「更新与关于」入口',
    );
    await tester.tap(find.text('更新与关于'));
    await waitFor(
      tester,
      () => find.text('版本 26.12.22 (261222)').evaluate().isNotEmpty,
      reason: '关于页应显示当前版本',
    );
    expect(find.textContaining('清单拉取失败'), findsNothing);
  });
}
