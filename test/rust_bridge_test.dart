import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/native/vn_core_service.dart';
import 'package:vn_phone/src/rust/frb_generated.dart';
import 'package:vn_phone/src/rust/manifest.dart';
import 'package:vn_phone/src/rust/pack.dart';
import 'package:vn_phone/src/rust/package.dart';

/// 验证 Flutter <-> Rust（flutter_rust_bridge）桥真正打通：
/// 需要先 `cargo build --release`（生成 target/release/libvn_core.so）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const VnCoreService svc = VnCoreService();
  const String fixture = 'test/fixtures/sample.vpkg';
  const String password = 'vn-sample-password';

  setUpAll(() async {
    await RustLib.init();
  });

  test('inspectPackage 读取明文清单', () async {
    final PackageInfo info = await svc.inspectPackage(fixture);
    expect(info.manifest.gameId, 'sample-game');
    expect(info.manifest.minClientVersionCode, 0);
    expect(info.entryCount, 4);
    expect(info.manifestBlake3, isNotEmpty);
  });

  test('extractPackage 按口令解密并逐文件落盘', () async {
    final Directory tmp = Directory.systemTemp.createTempSync('vn_core_test');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final ExtractReport report = await svc.extractPackage(
      packagePath: fixture,
      outputDir: tmp.path,
      password: password,
    );

    expect(report.gameId, 'sample-game');
    expect(report.filesWritten, 4);
    expect(File('${tmp.path}/game.txt').existsSync(), isTrue);
    expect(
      File('${tmp.path}/game.txt').readAsStringSync().contains('chunk001'),
      isTrue,
    );
    expect(File('${tmp.path}/bg/school.img').lengthSync(), 4096);
  });

  test('错口令被拒', () async {
    final Directory tmp = Directory.systemTemp.createTempSync('vn_core_test');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    await expectLater(
      svc.extractPackage(
        packagePath: fixture,
        outputDir: tmp.path,
        password: 'definitely-wrong',
      ),
      throwsA(isA<Object>()),
    );
  });

  test('packDirectory：目录打成 v3 加密壳后可被 inspectPackage 读出清单', () async {
    final Directory tmp = await Directory.systemTemp.createTemp('vn_pack_');
    addTearDown(() => tmp.delete(recursive: true));
    final Directory src = Directory('${tmp.path}/content');
    await src.create(recursive: true);
    await File('${src.path}/game.txt').writeAsString('title=demo\n');
    await Directory('${src.path}/scn').create();
    await File('${src.path}/scn/chunk001.txt').writeAsString('hello');

    final String pkg = '${tmp.path}/demo.vpkg';
    final PackReport report = await svc.packDirectory(
      srcDir: src.path,
      gameId: 'demo-pack',
      title: '示例',
      versionCode: 7,
      keyId: 'k01',
      password: 'pw',
      outPath: pkg,
    );
    expect(report.fileCount, 2);
    expect(report.blake3.length, 64);

    final PackageInfo info = await svc.inspectPackage(pkg);
    expect(info.manifest.gameId, 'demo-pack');
    expect(info.manifest.versionCode, 7);
    expect(info.manifest.minClientVersionCode, 261230);
    expect(info.entryCount, 2);
    final List<String> paths =
        info.manifest.fileList.map((ManifestEntry e) => e.path).toList();
    expect(paths, <String>['game.txt', 'scn/chunk001.txt']);
  });
}
