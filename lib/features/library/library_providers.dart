import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/app/app_dirs.dart';
import '../../core/game/local_game.dart';
import '../../core/game/local_game_repository.dart';

/// 本地游戏仓库（应用私有目录 `<appDocs>/games`，首次使用时解析路径）。
final localGameRepositoryProvider =
    FutureProvider<LocalGameRepository>((Ref ref) async {
  final Directory dir = await resolveAppDocsDir();
  return LocalGameRepository(rootDir: '${dir.path}/vn');
});

/// 已导入游戏列表。导入/删除后 `ref.invalidate(localGamesProvider)` 刷新。
final localGamesProvider = FutureProvider<List<LocalGame>>((Ref ref) async {
  final LocalGameRepository repo =
      await ref.watch(localGameRepositoryProvider.future);
  return repo.list();
});
