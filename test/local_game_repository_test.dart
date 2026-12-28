import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/band/game_transfer.dart';
import 'package:vn_phone/core/game/local_game.dart';
import 'package:vn_phone/core/game/local_game_repository.dart';
import 'package:vn_phone/core/native/vn_core_service.dart';
import 'package:vn_phone/src/rust/frb_generated.dart';

/// 本地游戏仓库测试：用 Rust 真实解密样例包 `sample.vpkg`（口令见 fixture）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String fixture = 'test/fixtures/sample.vpkg';
  const String password = 'vn-sample-password';

  late Directory root;

  setUpAll(() async {
    await RustLib.init();
  });

  setUp(() {
    root = Directory.systemTemp.createTempSync('vn_repo_test');
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  String copyFixture() {
    final File dst = File('${root.path}/sample.vpkg');
    File(fixture).copySync(dst.path);
    return dst.path;
  }

  test('importPackage：解密落地 → 生成清单 → 注册 → 删原包', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: '${root.path}/vn');
    final String pkg = copyFixture();

    final LocalGame game = await repo.importPackage(
      packagePath: pkg,
      password: password,
    );

    expect(game.id, 'sample-game');
    expect(game.title, isNotEmpty);
    expect(game.fileCount, 4);
    expect(game.sizeBytes, greaterThan(0));
    expect(File(pkg).existsSync(), isFalse, reason: '默认删包省空间');

    // 解密产物落在 content/ 下
    for (final String rel in <String>['game.txt', 'scn/chunk001.txt', 'bg/school.img', 'ch/heroine.img']) {
      expect(File('${repo.contentDirOf('sample-game')}/$rel').existsSync(), isTrue, reason: rel);
    }
    expect(File('${repo.contentDirOf('sample-game')}/bg/school.img').lengthSync(), 4096);

    final List<BandGameFile> files = await repo.readFiles('sample-game');
    expect(files.length, 4);
    final BandGameFile bg = files.firstWhere((BandGameFile f) => f.path == 'bg/school.img');
    expect(bg.size, 4096);
    expect(bg.blake3, hasLength(64));
    expect(await repo.verifyLocal('sample-game'), isTrue);

    final List<LocalGame> listed = await repo.list();
    expect(listed.length, 1);
    expect(listed.first.id, 'sample-game');
  });

  test('重复导入同一包：幂等跳过已存在文件并更新注册表', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: '${root.path}/vn');
    await repo.importPackage(packagePath: copyFixture(), password: password);
    await repo.importPackage(packagePath: copyFixture(), password: password);

    final List<LocalGame> listed = await repo.list();
    expect(listed.length, 1);
    expect(listed.first.fileCount, 4);

    final List<BandGameFile> files = await repo.readFiles('sample-game');
    expect(files.length, 4);
  });

  test('错口令：导入失败且不写注册表', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: '${root.path}/vn');
    final String pkg = copyFixture();
    await expectLater(
      repo.importPackage(packagePath: pkg, password: 'wrong-password'),
      throwsA(isA<GameImportException>()),
    );
    expect(await repo.list(), isEmpty);
    // 失败不删原包，便于用户重试
    expect(File(pkg).existsSync(), isTrue);
  });

  test('派生口令：packagePassword 按 gameId/keyId 确定性生成', () async {
    const VnCoreService core = VnCoreService();
    final String a = await core.packagePassword('game-a', 'k01');
    final String b = await core.packagePassword('game-a', 'k01');
    final String c = await core.packagePassword('game-b', 'k01');
    expect(a, hasLength(64));
    expect(a, b);
    expect(a, isNot(c));
  });

  test('delete：删除目录、清单与注册表条目', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: '${root.path}/vn');
    await repo.importPackage(packagePath: copyFixture(), password: password);
    await repo.delete('sample-game');

    expect(await repo.list(), isEmpty);
    expect(Directory('${root.path}/vn/sample-game').existsSync(), isFalse);
    expect(await repo.readFiles('sample-game'), isEmpty);
  });

  test('progress 读写：落到 g/<id>/p.json，与手环同结构', () async {
    final LocalGameRepository repo = LocalGameRepository(rootDir: '${root.path}/vn');
    expect(await repo.readProgress('prog-game'), isNull);
    await repo.saveProgress('prog-game', <String, dynamic>{
      'scnId': 'scn/001.txt',
      'lineIndex': 12,
      'ts': 1700000000000,
      'bookmarks': <dynamic>[],
    });
    final Map<String, dynamic>? p = await repo.readProgress('prog-game');
    expect(p?['scnId'], 'scn/001.txt');
    expect(p?['lineIndex'], 12);
    expect(File('${root.path}/vn/g/prog-game/p.json').existsSync(), isTrue);
  });
}
