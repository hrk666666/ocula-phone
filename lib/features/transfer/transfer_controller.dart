import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/band/game_transfer.dart';
import '../../core/game/local_game.dart';
import '../../core/game/local_game_repository.dart';
import '../library/library_providers.dart';

/// 传输会话的 Riverpod 门面：把 [GameTransfer]（ChangeNotifier）包成不可变
/// 状态流，页面只 watch 这个 provider。引擎实例随 provider 生命周期释放。
class TransferController extends Notifier<GameTransferState> {
  GameTransfer? _engine;
  bool _disposed = false;

  @override
  GameTransferState build() {
    ref.onDispose(() {
      _disposed = true;
      _engine?.dispose();
      _engine = null;
    });
    return const GameTransferState();
  }

  GameTransfer get engine {
    GameTransfer? t = _engine;
    if (t != null) return t;
    t = GameTransfer();
    t.addListener(() {
      if (!_disposed) state = t!.state;
    });
    _engine = t;
    return t;
  }

  Future<void> connect() => engine.connect();

  Future<void> disconnect() => engine.disconnect();

  Future<void> cancel() => engine.cancel();

  /// 把已导入的游戏传到手环：清单来自导入时生成的 `meta.json`，
  /// 手环按 blake3 返回 `have` 后只补差（增量/续传）。
  Future<bool> sendGame(LocalGame game) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final List<BandGameFile> files = await repo.readFiles(game.id);
    if (files.isEmpty) {
      throw StateError('游戏 ${game.id} 缺少内容清单，请重新导入');
    }
    return engine.sendGame(
      gameId: game.id,
      title: game.title,
      versionCode: game.versionCode,
      rootDir: repo.contentDirOf(game.id),
      files: files,
    );
  }

  /// 拉取手环上某游戏的进度与存档，并落到手机本地（`g/<id>/p.json` + `saves.json`）。
  /// 返回手环回的 `game_progress` 消息（空表表示没读到）。
  Future<Map<String, dynamic>> pullProgress(String gameId) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final Map<String, dynamic> message = await engine.fetchProgress(gameId);
    final dynamic progress = message['progress'];
    if (progress is Map) {
      await repo.saveProgress(gameId, Map<String, dynamic>.from(progress));
    }
    final dynamic saves = message['saves'];
    if (saves is List) {
      await repo.saveSaves(gameId, List<dynamic>.from(saves));
    }
    return message;
  }

  /// 把手机本地进度推回手环（覆盖手环上的 `p.json`）。
  Future<bool> pushProgress(String gameId) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final Map<String, dynamic>? progress = await repo.readProgress(gameId);
    if (progress == null) return false;
    return engine.pushProgress(gameId: gameId, progress: progress);
  }

  /// 读取手环 8 槽元信息（失败抛 [BandLinkException]，由页面提示）。
  Future<List<dynamic>> fetchSaveIndex(String gameId) =>
      engine.fetchSaveIndex(gameId);

  /// 取手环某槽完整存档（空槽 null；链路错误抛异常）。
  Future<Map<String, dynamic>?> fetchSaveSlot(String gameId, int index) =>
      engine.fetchSaveSlot(gameId, index);

  /// 把手机本地镜像里的第 [index] 槽推到手环（写入`s/<n>.json` + 索引）。
  Future<bool> pushSaveSlot(String gameId, int index) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final List<dynamic> slots = await repo.readSaves(gameId);
    if (index < 0 || index >= slots.length) return false;
    final dynamic entry = slots[index];
    if (entry is! Map) return false;
    return engine.pushSaveSlot(
      gameId: gameId,
      index: index,
      entry: Map<String, dynamic>.from(entry),
    );
  }

  /// 把手环上的第 [index] 槽下载到手机镜像（空槽抛 [StateError]）。
  Future<void> pullSlotToPhone(String gameId, int index) async {
    final Map<String, dynamic>? entry = await engine.fetchSaveSlot(gameId, index);
    if (entry == null) throw StateError('手环上的该槽为空');
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final List<dynamic> slots = await repo.readSaves(gameId);
    slots[index] = entry;
    await repo.saveSaves(gameId, slots);
  }

  /// 手机侧镜像的 8 槽存档（不访问手环）。
  Future<List<dynamic>> localSaves(String gameId) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    return repo.readSaves(gameId);
  }

  /// 删除手环上的第 [index] 槽，并清掉手机镜像同槽。
  Future<bool> deleteSaveSlot(String gameId, int index) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final bool ok = await engine.deleteSaveSlot(gameId, index);
    if (ok) {
      final List<dynamic> slots = await repo.readSaves(gameId);
      if (index >= 0 && index < slots.length) {
        slots[index] = null;
        await repo.saveSaves(gameId, slots);
      }
    }
    return ok;
  }
}

final transferControllerProvider =
    NotifierProvider<TransferController, GameTransferState>(
  TransferController.new,
);
