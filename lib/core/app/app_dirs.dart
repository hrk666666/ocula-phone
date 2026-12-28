import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 解析应用私有文档目录（游戏、存档镜像、公告状态都落在这里的 `vn/` 下）。
///
/// - Android / iOS：走 `path_provider` 的系统实现（应用私有 Documents）。
/// - 桌面：直接用 XDG 数据目录（`$XDG_DATA_HOME/vn_phone` 或
///   `$HOME/.local/share/vn_phone`）。桌面环境里 `getApplicationDocumentsDirectory()`
///   依赖 `xdg-user-dir` 命令，缺失时会挂起/抛异常，Linux 自检与开发机都不稳。
Future<Directory> resolveAppDocsDir() async {
  if (Platform.isAndroid || Platform.isIOS) {
    return getApplicationDocumentsDirectory();
  }
  return desktopAppDocsDir();
}

/// 桌面数据目录：`$XDG_DATA_HOME/vn_phone` 或 `$HOME/.local/share/vn_phone`。
Directory desktopAppDocsDir() {
  final Map<String, String> env = Platform.environment;
  final String home = env['HOME'] ?? Directory.systemTemp.path;
  final String base = env['XDG_DATA_HOME'] ?? '$home/.local/share';
  final Directory dir = Directory('$base/vn_phone');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}
