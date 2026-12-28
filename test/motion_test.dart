import 'package:animations/animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vn_phone/app.dart';
import 'package:vn_phone/core/motion/m3e_fade_through.dart';
import 'package:vn_phone/core/motion/m3e_predictive_back.dart';
import 'package:vn_phone/core/motion/m3e_transitions.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/mirror_pool.dart';
import 'package:vn_phone/core/net/network_providers.dart';
import 'package:vn_phone/features/shell/home_shell.dart';

/// 固定内容清单（封面留空，避免 widget 测试发起网络图片请求）。
CatalogSnapshot _snapshot() {
  const CatalogGame game = CatalogGame(
    id: 'demo-game',
    title: '演示作品',
    tags: <String>['校园', '恋爱'],
    cover: '',
    metaUrl: '',
    latestVersion: '1.0.0',
    packageUrl: 'https://pan.quark.cn/s/demo',
    pkg: GamePackage(
      size: 1048576,
      blake3: 'deadbeef',
      fileCount: 12,
      encryption: 'aes-256-zip-ae2',
      keyId: 'k01',
    ),
    minEngine: '26.6.1',
  );
  return CatalogSnapshot(
    catalog: const Catalog(
      schema: 2,
      updated: '2026-12-19',
      games: <CatalogGame>[game],
    ),
    version: const CatalogVersion(v: 1, sha: 'abcdef1234567890'),
    fetchedAt: DateTime(2026, 12, 19),
  );
}

class _FakeCatalogNotifier extends CatalogNotifier {
  @override
  Future<CatalogSnapshot> build() async => _snapshot();
}

ProviderScope _app() {
  return ProviderScope(
    overrides: [
      catalogProvider.overrideWith(_FakeCatalogNotifier.new),
      catalogRepositoryProvider.overrideWithValue(
        CatalogRepository(pool: MirrorPool()),
      ),
    ],
    child: const VnPhoneApp(),
  );
}

void main() {
  testWidgets('转场表：Android 用预测式返回，其余平台用 animations shared axis X', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    final PageTransitionsTheme ptt = kM3ePageTransitionsTheme;
    expect(
      ptt.builders[TargetPlatform.android],
      isA<M3EPredictiveBackPageTransitionsBuilder>(),
    );
    expect(
      ptt.builders[TargetPlatform.iOS],
      isA<SharedAxisPageTransitionsBuilder>(),
    );

    final BuildContext ctx = tester.element(find.byType(HomeShell));
    expect(
      Theme.of(ctx).pageTransitionsTheme.builders[TargetPlatform.android],
      isA<M3EPredictiveBackPageTransitionsBuilder>(),
    );
  });

  testWidgets('底栏切换为 fade-through：两页过渡期间同时在场，结束后仅新页可见', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('浏览'));
    await tester.pump();
    // 淡出阶段（<90ms）旧页与新页都在树上且未被 Offstage。
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('游戏库'), findsWidgets);
    expect(find.text('资源浏览'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('资源浏览'), findsOneWidget);
    // 切换结束后旧页进入 Offstage：默认 finder 跳过。
    expect(find.text('还没有安装游戏'), findsNothing);
  });

  testWidgets('fade-through 保留子页状态（搜索框内容切回来还在）', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('浏览'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(SearchBar), '千恋');
    await tester.pump();

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('网络与节点'), findsOneWidget);

    await tester.tap(find.text('浏览'));
    await tester.pumpAndSettle();
    expect(find.text('千恋'), findsOneWidget);
  });

  testWidgets('点击作品卡片进入详情路由，返回后回到列表', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('浏览'));
    await tester.pumpAndSettle();
    expect(find.text('演示作品'), findsOneWidget);

    await tester.tap(find.text('演示作品'));
    await tester.pumpAndSettle();
    expect(find.text('打开网盘下载'), findsOneWidget);
    expect(find.text('aes-256-zip-ae2'), findsOneWidget);
    expect(find.text('1.0 MB'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('打开网盘下载'), findsNothing);
    expect(find.text('演示作品'), findsOneWidget);
  });

  testWidgets('M3EFadeThrough 独立测试：切页后旧页 Offstage、状态不丢', (tester) async {
    int index = 0;
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            setOuter = setState;
            return Scaffold(
              body: M3EFadeThrough(
                index: index,
                children: const <Widget>[
                  Center(child: Text('页面 A')),
                  Center(child: Text('页面 B')),
                ],
              ),
            );
          },
        ),
      ),
    );
    expect(find.text('页面 A'), findsOneWidget);
    expect(find.text('页面 B'), findsNothing);

    setOuter(() => index = 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // 过渡中两页都在场。
    expect(find.text('页面 A'), findsOneWidget);
    expect(find.text('页面 B'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('页面 A'), findsNothing);
    expect(find.text('页面 B'), findsOneWidget);
  });
}
