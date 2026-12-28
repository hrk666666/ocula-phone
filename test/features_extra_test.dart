import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vn_phone/core/band/band_link.dart';
import 'package:vn_phone/core/band/game_transfer.dart';
import 'package:vn_phone/core/game/local_game.dart';
import 'package:vn_phone/core/game/local_game_repository.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/game_meta.dart';
import 'package:vn_phone/features/library/gallery_page.dart';
import 'package:vn_phone/features/library/library_providers.dart';
import 'package:vn_phone/features/library/saves_page.dart';
import 'package:vn_phone/features/transfer/transfer_controller.dart';

const LocalGame _game = LocalGame(
  id: 'demo',
  title: '演示作品',
  versionCode: 1,
  fileCount: 5,
  sizeBytes: 100,
  importedAt: 1,
);

String _rootOf(Directory temp) => '${temp.path}/vn';

Future<void> _writeMeta(LocalGameRepository repo, List<String> paths) async {
  final Directory dir = Directory('${repo.rootDir}/g/demo');
  await dir.create(recursive: true);
  await File('${dir.path}/meta.json').writeAsString(jsonEncode(<Map<String, dynamic>>[
    for (final String p in paths)
      <String, dynamic>{'path': p, 'size': 1, 'blake3': 'x'}
  ]));
}

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('vn_phone_extra_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('手机镜像存档：8 槽归一化、空槽为 null、可回读', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: _rootOf(temp));
    await repo.saveSaves('demo', <dynamic>[
      null,
      <String, dynamic>{
        'date': '2026-12-20 10:00',
        'chapterName': '第三章',
        'ts': 1760000000000,
        'gameState': <String, dynamic>{'line': 12},
      },
    ]);
    final List<dynamic> slots = await repo.readSaves('demo');
    expect(slots.length, 8);
    expect(slots[0], isNull);
    expect((slots[1] as Map)['chapterName'], '第三章');
    expect(((slots[1] as Map)['gameState'] as Map)['line'], 12);
    expect(slots[7], isNull);

    // 覆盖写：多余槽位被截断到 8
    await repo.saveSaves('demo', List<dynamic>.filled(12, 'x'));
    expect((await repo.readSaves('demo')).length, 8);
  });

  test('本地图片清单：按前缀与扩展名过滤并排序', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: _rootOf(temp));
    await _writeMeta(repo, <String>[
      'ev/b.png',
      'ev/a.jpg',
      'ev/note.txt',
      'bg/c.webp',
      'ch/d.png',
      'scn/001.txt',
    ]);

    expect(
      await repo.listImages('demo'),
      <String>['bg/c.webp', 'ch/d.png', 'ev/a.jpg', 'ev/b.png'],
    );
    expect(await repo.listImages('demo', prefix: 'bg/'), <String>['bg/c.webp']);
    expect(await repo.listImages('demo', prefix: 'ch/'), <String>['ch/d.png']);
    expect(await repo.listImages('missing'), isEmpty);
  });

  test('GameMeta.parse 读取详情字段与统计', () {
    final GameMeta meta = GameMeta.parse(jsonEncode(<String, dynamic>{
      'schema': 1,
      'id': 'demo',
      'title': '演示作品',
      'subtitle': '副标题',
      'developer': '社',
      'year': 2016,
      'tags': <String>['恋爱'],
      'description': '简介文本',
      'characters': <String>['角色甲', ''], 
      'stats': <String, dynamic>{'scenarios': 112, 'files': 922, 'sizeBytes': 1024},
      'license': '仅供学习',
    }));
    expect(meta.developer, '社');
    expect(meta.year, 2016);
    expect(meta.characters, <String>['角色甲']);
    expect(meta.scenarios, 112);
    expect(meta.sizeBytes, 1024);
    expect(meta.license, '仅供学习');

    expect(() => GameMeta.parse('not json'), throwsA(isA<CatalogException>()));
    expect(() => GameMeta.parse('[1,2]'), throwsA(isA<CatalogException>()));
  });

  testWidgets('画廊页：按分类切换，没有图片时显示空态', (WidgetTester tester) async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: _rootOf(temp));
    await tester.runAsync(() async {
      await _writeMeta(repo, <String>['bg/c.jpg']);
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: GalleryPage(game: _game, repo: repo)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
    });

    // 默认分类 ev/ 无图
    expect(find.text('这个分类没有图片'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('背景'));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
    });

    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('这个分类没有图片'), findsNothing);
  });

  testWidgets('存档页：手环不可用时展示错误条与 8 个空槽', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final LocalGameRepository repo = LocalGameRepository(rootDir: _rootOf(temp));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localGameRepositoryProvider.overrideWith((Ref ref) async => repo),
          transferControllerProvider.overrideWith(
            () => _FakeTransferController(repo),
          ),
        ],
        child: const MaterialApp(home: SavesPage(game: _game)),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(find.textContaining('无法读取手环存档'), findsOneWidget);
    expect(find.textContaining('手环 0 槽有存档'), findsOneWidget);
    expect(find.text('空槽'), findsNWidgets(8));
  });
}

/// 不触达真实通道的控制器：本地镜像读仓库，手环命令一律回「不可用」。
class _FakeTransferController extends TransferController {
  _FakeTransferController(this.repo);

  final LocalGameRepository repo;

  @override
  GameTransferState build() => const GameTransferState();

  @override
  Future<List<dynamic>> localSaves(String gameId) => repo.readSaves(gameId);

  @override
  Future<List<dynamic>> fetchSaveIndex(String gameId) async {
    throw BandLinkException('当前平台不支持手环传输（仅 Android，且需集成穿戴 SDK）');
  }
}
