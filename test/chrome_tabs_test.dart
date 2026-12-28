import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vn_phone/app.dart';
import 'package:vn_phone/core/motion/m3e_chrome.dart';
import 'package:vn_phone/core/motion/m3e_directional_tabs.dart';
import 'package:vn_phone/core/motion/m3e_hero.dart';
import 'package:vn_phone/core/motion/m3e_spring.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/mirror_pool.dart';
import 'package:vn_phone/core/net/network_providers.dart';

CatalogSnapshot _snapshot() {
  const CatalogGame game = CatalogGame(
    id: 'demo-game',
    title: '演示作品',
    tags: <String>['校园'],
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

double _translateX(WidgetTester tester, String text) {
  final Transform t = tester.widget<Transform>(
    find.ancestor(
      of: find.text(text),
      matching: find.byType(Transform),
    ).first,
  );
  return t.transform.entry(0, 3);
}

void main() {
  testWidgets('方向性 Tab：索引增大时新页自右进入，减小时自左进入',
      (tester) async {
    late StateSetter setOuter;
    int index = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            setOuter = setState;
            return Scaffold(
              body: M3EDirectionalTabs(
                index: index,
                children: const <Widget>[
                  Center(child: Text('PAGE_A')),
                  Center(child: Text('PAGE_B')),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 0 → 1（索引增大）：新页 PAGE_B 从右进入，dx > 0。
    setOuter(() => index = 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_translateX(tester, 'PAGE_B'), greaterThan(0));
    await tester.pumpAndSettle();

    // 1 → 0（索引减小）：新页 PAGE_A 从左进入，dx < 0。
    setOuter(() => index = 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_translateX(tester, 'PAGE_A'), lessThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('顶栏标题随目的地连贯切换，四个标题都能显示', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('游戏库'), findsWidgets);

    const Map<String, String> navToTitle = <String, String>{
      '浏览': '资源浏览',
      '传输': '传输',
      '设置': '设置',
    };
    for (final MapEntry<String, String> entry in navToTitle.entries) {
      await tester.tap(find.text(entry.key).last);
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsWidgets);
    }
  });

  testWidgets('顶栏/底栏平滑收放：收起时占位收缩，展开时恢复', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(seconds: 1));

    final Finder bottomChrome = find.ancestor(
      of: find.byType(M3ENavigationBar),
      matching: find.byType(M3ECollapsibleChrome),
    );
    final double expandedBarHeight = tester.getSize(bottomChrome).height;
    expect(expandedBarHeight, greaterThan(0));

    final BuildContext ctx = tester.element(find.byType(M3ENavigationBar));
    final ProviderContainer container = ProviderScope.containerOf(ctx);
    container.read(chromeCollapseProvider.notifier).set(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final double collapsedBarHeight = tester.getSize(bottomChrome).height;
    expect(collapsedBarHeight, lessThan(expandedBarHeight));
    expect(collapsedBarHeight, lessThan(8));

    container.read(chromeCollapseProvider.notifier).set(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final double restoredBarHeight = tester.getSize(bottomChrome).height;
    expect(restoredBarHeight, closeTo(expandedBarHeight, 1.0));
  });

  testWidgets('精准共享元素 Hero：设置入口图标与子页图标使用同一对称 tag',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('网络与节点'), findsOneWidget);

    final List<Hero> heroes = tester
        .widgetList<Hero>(find.byType(Hero))
        .where((Hero h) => h.tag == settingsHeroTag('network'))
        .toList();
    expect(heroes.length, greaterThanOrEqualTo(1));
    expect(heroes.first.curve, M3ESpringMotion.heroSymmetricCurve);
    expect(heroes.first.reverseCurve, M3ESpringMotion.heroSymmetricCurve);
  });
}
