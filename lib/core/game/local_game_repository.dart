import 'dart:convert';
import 'dart:io';

import '../../src/rust/package.dart';
import '../../src/rust/scan.dart';
import '../app/app_info.dart';
import '../band/game_transfer.dart';
import '../native/vn_core_service.dart';
import 'local_game.dart';

/// 手机端本地游戏仓库：管理「解密落地后的游戏目录 + 注册表」。
///
/// 存储布局（全部在应用私有目录，不依赖外部存储权限；与手环端 `internal://files/vn/`
/// 同构，便于两端对照排障）：
///   `rootDir/lib.json`                注册表 [{id,title,versionCode,fileCount,size,importedAt,keyId}]
///   `rootDir/g/<gameId>/res/...`      解密后的游戏文件（逐个小文件）
///   `rootDir/g/<gameId>/meta.json`    内容清单（path/size/blake3，传输时直接下发手环）
///
/// 导入流程与 `PHONE_DESIGN_v3` §4 对齐：inspect（明文清单 + manifest.b3 校验）
/// → extract（AES-256 解密 + 逐文件 BLAKE3 校验 + 幂等跳过）→ scanDir（生成清单）
/// → upsert 注册表 → 默认删除原 `.vpkg` 省空间。
/// 把 `261228` 这类 versionCode 还原成 `26.12.28` 展示文案。
String _formatVersionCode(int code) {
  final String s = code.toString();
  if (s.length == 6) {
    return '${int.parse(s.substring(0, 2))}.${int.parse(s.substring(2, 4))}.${int.parse(s.substring(4, 6))}';
  }
  return s;
}

/// 导入失败的可读异常（页面直接展示 message）。
class GameImportException implements Exception {
  const GameImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LocalGameRepository {
  LocalGameRepository({required this.rootDir, VnCoreService? core})
      : _core = core ?? const VnCoreService();

  /// 游戏根目录（生产为 `<appDocs>/vn`，测试注入临时目录）。
  final String rootDir;

  final VnCoreService _core;

  String get _libraryPath => '$rootDir/lib.json';

  /// 某游戏解密产物目录（作为传输 rootDir 传给 [GameTransfer.sendGame]）。
  String contentDirOf(String gameId) => '$rootDir/g/$gameId/res';

  String _filesPath(String gameId) => '$rootDir/g/$gameId/meta.json';

  /// 读取注册表（按导入时间倒序）。
  Future<List<LocalGame>> list() async {
    final File file = File(_libraryPath);
    if (!await file.exists()) return <LocalGame>[];
    try {
      final dynamic decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return <LocalGame>[];
      final dynamic games = decoded['games'];
      if (games is! List) return <LocalGame>[];
      final List<LocalGame> out = <LocalGame>[];
      for (final dynamic item in games) {
        if (item is Map) {
          out.add(LocalGame.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      out.sort((LocalGame a, LocalGame b) => b.importedAt.compareTo(a.importedAt));
      return out;
    } catch (_) {
      // 注册表损坏时回退空表，不阻塞后续导入
      return <LocalGame>[];
    }
  }

  Future<void> _saveLibrary(List<LocalGame> games) async {
    await Directory(rootDir).create(recursive: true);
    await File(_libraryPath).writeAsString(
      jsonEncode(<String, dynamic>{
        'version': 1,
        'games': games.map((LocalGame g) => g.toJson()).toList(),
      }),
    );
  }

  /// 导入一个 `.vpkg`（加密 ZIP）：解密解压 → 生成清单 → 注册 → 删原包。
  ///
  /// [password] 为空时按 `manifest.gameId` + `manifest.keyId` 由内置主密钥
  /// 派生（用户无感）；显式传入仅用于测试样例包。
  /// [onStage] 用于页面上报当前阶段文案（无百分比，Rust 侧为同步调用）。
  Future<LocalGame> importPackage({
    required String packagePath,
    String? password,
    bool deleteSource = true,
    void Function(String stage)? onStage,
  }) async {
    onStage?.call('读取包信息');
    final PackageInfo info;
    try {
      info = await _core.inspectPackage(packagePath);
    } catch (error) {
      throw GameImportException(
        '不是有效的加密压缩包（清单校验失败）：$error。'
        '请确认下载完整、未手动解压，且手机端已是最新版本后重新导入。',
      );
    }
    final String gameId = info.manifest.gameId;
    if (gameId.isEmpty) {
      throw const FormatException('包缺少 gameId');
    }
    // 最低客户端版本校验：新包在 manifest.json 里写明 minClientVersionCode，
    // 低于它的旧客户端拒绝导入并提示升级，避免后缀/格式变化在旧端产生不可预料的问题。
    final int minClient = info.manifest.minClientVersionCode;
    if (minClient > AppInfo.versionCode) {
      throw GameImportException(
        '这个游戏包需要更高版本的目遇（最低 ${_formatVersionCode(minClient)}）才能导入，'
        '请先在「设置 → 关于 → 检查更新」更新手机端。'
        '不要解压压缩包，更新后直接导入即可自动解密。',
      );
    }
    final String contentDir = contentDirOf(gameId);
    await Directory(contentDir).create(recursive: true);

    onStage?.call('解密并解压');
    final String pass =
        password ?? await _core.packagePassword(gameId, info.manifest.keyId);
    try {
      await _core.extractPackage(
        packagePath: packagePath,
        outputDir: contentDir,
        password: pass,
      );
    } catch (error) {
      throw GameImportException('解密失败（口令错误或包已损坏）：$error');
    }

    onStage?.call('生成内容清单');
    final List<ScannedFile> scanned = await _core.scanDir(contentDir);
    final List<Map<String, dynamic>> filesJson = <Map<String, dynamic>>[];
    int totalSize = 0;
    for (final ScannedFile f in scanned) {
      final int size = f.size.toInt();
      totalSize += size;
      filesJson.add(<String, dynamic>{
        'path': f.path,
        'size': size,
        'blake3': f.blake3,
      });
    }
    await File(_filesPath(gameId)).writeAsString(jsonEncode(filesJson));

    onStage?.call('写入游戏库');
    final LocalGame entry = LocalGame(
      id: gameId,
      title: info.manifest.title.isEmpty ? gameId : info.manifest.title,
      versionCode: info.manifest.versionCode,
      fileCount: scanned.length,
      sizeBytes: totalSize,
      importedAt: DateTime.now().millisecondsSinceEpoch,
      keyId: info.manifest.keyId,
    );
    final List<LocalGame> games = await list();
    final int idx = games.indexWhere((LocalGame g) => g.id == gameId);
    if (idx >= 0) {
      games[idx] = entry;
    } else {
      games.add(entry);
    }
    await _saveLibrary(games);

    if (deleteSource) {
      try {
        await File(packagePath).delete();
      } catch (_) {
        // 删原包失败不影响导入结果（空间未释放而已）
      }
    }
    return entry;
  }

  /// 读取某游戏的内容清单（传输前生成 `startGameTransfer.files`）。
  Future<List<BandGameFile>> readFiles(String gameId) async {
    final File file = File(_filesPath(gameId));
    if (!await file.exists()) return <BandGameFile>[];
    try {
      final dynamic decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return <BandGameFile>[];
      final List<BandGameFile> out = <BandGameFile>[];
      for (final dynamic item in decoded) {
        if (item is Map) {
          out.add(BandGameFile.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return out;
    } catch (_) {
      return <BandGameFile>[];
    }
  }

  /// 清单与当前磁盘是否一致（导入后用户手工删过文件时返回 false）。
  Future<bool> verifyLocal(String gameId) async {
    final List<BandGameFile> files = await readFiles(gameId);
    if (files.isEmpty) return false;
    for (final BandGameFile f in files) {
      final File handle = File('${contentDirOf(gameId)}/${f.path}');
      if (!await handle.exists()) return false;
      if (await handle.length() != f.size) return false;
    }
    return true;
  }

  /// 本地保存的进度（与手环端 `p.json` 同结构：`{scnId,lineIndex,ts,bookmarks}`）。
  Future<Map<String, dynamic>?> readProgress(String gameId) async {
    final File file = File('$rootDir/g/$gameId/p.json');
    if (!await file.exists()) return null;
    try {
      final dynamic decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  /// 保存进度（来自手环的 `get_game_progress` 或本地生成）。
  Future<void> saveProgress(String gameId, Map<String, dynamic> progress) async {
    final Directory dir = Directory('$rootDir/g/$gameId');
    await dir.create(recursive: true);
    await File('${dir.path}/p.json').writeAsString(jsonEncode(progress));
  }

  /// 手机侧镜像的 8 槽存档：与手环 `saves` 数组同构（槽位下标一致，`null` = 空槽）。
  /// 文件 `<rootDir>/g/<gameId>/saves.json`，仅保存从手环下载/待推送的完整条目。
  Future<List<dynamic>> readSaves(String gameId) async {
    final List<dynamic> empty = List<dynamic>.filled(8, null, growable: true);
    final File file = File('$rootDir/g/$gameId/saves.json');
    if (!await file.exists()) return empty;
    try {
      final dynamic decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return empty;
      final List<dynamic> out = List<dynamic>.filled(8, null, growable: true);
      for (int i = 0; i < 8 && i < decoded.length; i++) {
        out[i] = decoded[i];
      }
      return out;
    } catch (_) {
      return empty;
    }
  }

  Future<void> saveSaves(String gameId, List<dynamic> slots) async {
    final Directory dir = Directory('$rootDir/g/$gameId');
    await dir.create(recursive: true);
    final List<dynamic> fixed = List<dynamic>.filled(8, null, growable: true);
    for (int i = 0; i < 8 && i < slots.length; i++) {
      fixed[i] = slots[i];
    }
    await File('${dir.path}/saves.json').writeAsString(jsonEncode(fixed));
  }

  /// 列出本地已解密资源里的图片（相对路径，已排序）。
  /// [prefix] 为空列全部；`ev/` 为事件 CG，`bg/` 为背景，`ch/` 为立绘。
  Future<List<String>> listImages(String gameId, {String prefix = ''}) async {
    const List<String> exts = <String>['.jpg', '.jpeg', '.png', '.webp'];
    final String p = prefix.toLowerCase();
    final List<BandGameFile> files = await readFiles(gameId);
    final List<String> out = <String>[];
    for (final BandGameFile f in files) {
      final String path = f.path;
      final String lower = path.toLowerCase();
      if (p.isNotEmpty && !lower.startsWith(p)) continue;
      if (!exts.any(lower.endsWith)) continue;
      out.add(path);
    }
    out.sort();
    return out;
  }

  /// 删除某游戏（目录 + 清单 + 注册表条目）。
  Future<void> delete(String gameId) async {
    try {
      await Directory('$rootDir/g/$gameId').delete(recursive: true);
    } catch (_) {}
    final List<LocalGame> games = await list();
    games.removeWhere((LocalGame g) => g.id == gameId);
    await _saveLibrary(games);
  }
}
