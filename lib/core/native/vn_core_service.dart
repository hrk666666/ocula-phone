import '../../src/rust/api.dart' as rust;
import '../../src/rust/package.dart';
import '../../src/rust/pack.dart';
import '../../src/rust/scan.dart';

/// vn_core 的 Dart 门面：隔离调用方与 frb 生成的 API。
///
/// 页面/状态层只依赖本类，不直接 import `src/rust/*`，以便后续替换实现
/// （例如 mock 或平台通道）而不改动业务代码。
class VnCoreService {
  const VnCoreService();

  /// 只读包信息（解析明文 manifest、校验 manifest.json.b3）。
  Future<PackageInfo> inspectPackage(String packagePath) =>
      rust.inspectPackage(packagePath: packagePath);

  /// 解密并逐文件解压到 [outputDir]。
  ///
  /// [force] 为 false 时，已存在且 BLAKE3 一致的文件会跳过（幂等/断点续解）。
  Future<ExtractReport> extractPackage({
    required String packagePath,
    required String outputDir,
    required String password,
    bool force = false,
  }) => rust.extractPackage(
    packagePath: packagePath,
    outputDir: outputDir,
    password: password,
    force: force,
  );

  /// 按 `gameId` + `keyId` 派生包口令（主密钥在 Rust 侧，Dart 不接触）。
  Future<String> packagePassword(String gameId, String keyId) =>
      rust.packagePassword(gameId: gameId, keyId: keyId);

  /// 扫描已解密目录，生成内容清单（相对路径 / 字节数 / BLAKE3）。
  ///
  /// 手环 `startGameTransfer` 的 `files` 字段直接吃这个结果，
  /// 无需 Dart 侧重复读盘算哈希。
  Future<List<ScannedFile>> scanDir(String root) => rust.scanDir(root: root);

  /// 把内容目录打成 `.vpkg`（发布侧 / 导出用；口令由 [packagePassword] 派生）。
  Future<PackReport> packDirectory({
    required String srcDir,
    required String gameId,
    required String title,
    required int versionCode,
    required String keyId,
    required String password,
    required String outPath,
  }) =>
      rust.packDir(
        srcDir: srcDir,
        gameId: gameId,
        title: title,
        versionCode: versionCode,
        keyId: keyId,
        password: password,
        outPath: outPath,
      );
}
