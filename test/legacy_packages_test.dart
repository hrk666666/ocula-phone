import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/band/game_transfer.dart';
import 'package:vn_phone/core/game/local_game.dart';
import 'package:vn_phone/core/game/local_game_repository.dart';
import 'package:vn_phone/src/rust/frb_generated.dart';

/// 真实发布包（dist/vpkg，由 tools/legacy/pack.py 产出）的手机端导入测试：
/// 走真实口令派生 + AES 解密 + 逐文件 BLAKE3 校验 + 注册表，确保「下载的包能装」。
///
/// dist/vpkg 不存在时跳过（先运行 tools/legacy/convert.py → pack.py）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String reportPath = '../dist/vpkg/report.json';
  final File reportFile = File(reportPath);
  final bool ready = reportFile.existsSync();

  if (!ready) {
    test('跳过：未找到 dist/vpkg/report.json', () {
      // ignore: avoid_print
      print('未找到 $reportPath，先运行 python3 tools/legacy/convert.py 与 pack.py');
    });
    return;
  }

  final Map<String, dynamic> report =
      (jsonDecode(reportFile.readAsStringSync()) as Map<String, dynamic>)['games']
          as Map<String, dynamic>;
  final Map<String, dynamic> gamesConfig = <String, dynamic>{};
  // 合并 legacy 与社区两套作品元数据（社区包由 build_community.py 产出）。
  final List<File> configFiles = <File>[
    File('../tools/legacy/games.json'),
    File('../tools/community/games_community.json'),
  ];
  for (final File cfg in configFiles) {
    if (!cfg.existsSync()) continue;
    final Map<String, dynamic> sourceDoc =
        jsonDecode(cfg.readAsStringSync()) as Map<String, dynamic>;
    for (final dynamic g in sourceDoc['games'] as List<dynamic>) {
      final Map<String, dynamic> m = g as Map<String, dynamic>;
      gamesConfig[m['id'] as String] = m;
    }
  }

  late Directory root;

  setUpAll(() async {
    await RustLib.init();
  });

  setUp(() {
    root = Directory.systemTemp.createTempSync('vn_legacy_import');
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  for (final String gid in report.keys) {
    test('真实包导入：$gid', () async {
      final Map<String, dynamic> meta = gamesConfig[gid] as Map<String, dynamic>;
      final Map<String, dynamic> rep = report[gid] as Map<String, dynamic>;
      final String version = meta['version'] as String;
      final File pkg = File('../dist/vpkg/$gid-$version.vpkg');
      expect(pkg.existsSync(), isTrue, reason: '缺少包 ${pkg.path}');

      final LocalGameRepository repo = LocalGameRepository(rootDir: '${root.path}/vn');

      final LocalGame game = await repo.importPackage(
        packagePath: pkg.path,
        deleteSource: false,
      );

      expect(game.id, gid);
      expect(game.title, meta['title']);
      expect(game.versionCode, meta['versionCode']);
      expect(game.keyId, 'k01');
      expect(game.fileCount, rep['fileCount']);
      expect(game.sizeBytes, rep['totalSize']);
      expect(File(pkg.path).existsSync(), isTrue, reason: 'deleteSource=false 应保留原包');

      // 解密落地的 game.txt 与新内容包格式一致（外置 base 指向该游戏目录）
      final String contentDir = repo.contentDirOf(gid);
      final Map<String, dynamic> cfg =
          jsonDecode(File('$contentDir/game.txt').readAsStringSync()) as Map<String, dynamic>;
      expect(cfg['id'], gid);
      expect(cfg['title'], meta['title']);
      expect((cfg['resources'] as Map<String, dynamic>)['base'], 'internal://files/vn/g/$gid/res');

      // 传输用内容清单与包内条目数一致
      final List<BandGameFile> files = await repo.readFiles(gid);
      expect(files.length, rep['fileCount']);
      expect(await repo.verifyLocal(gid), isTrue);
      expect(files.any((BandGameFile f) => f.path == 'game.txt'), isTrue);
      expect(files.any((BandGameFile f) => f.path.startsWith('scn/')), isTrue);

      // 重复导入幂等：不重复注册，不产生多余文件
      final LocalGame again = await repo.importPackage(
        packagePath: pkg.path,
        deleteSource: false,
      );
      expect(again.id, gid);
      expect(again.fileCount, rep['fileCount']);
      final List<LocalGame> listed = await repo.list();
      expect(listed.length, 1);
      expect(listed.first.id, gid);
    });
  }
}
