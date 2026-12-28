import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../core/game/local_game.dart';
import '../../core/game/local_game_repository.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';
import '../shell/shell_controller.dart';
import '../transfer/transfer_controller.dart';
import 'gallery_page.dart';
import 'library_providers.dart';
import 'saves_page.dart';

/// 选择加密压缩包（`.zip`，兼容旧 `.vpkg`）并导入（顶栏按钮与空态按钮共用）。
///
/// 之所以用 `.zip` 后缀：网盘会识别为标准压缩包，且包内文件为 AES-256 加密，
/// 用户点开解压会要求口令；口令不对外提供，避免云解压导致内容外泄与 DMCA 风险。
/// 导入时由手机端内置主密钥派生口令自动解密，用户无需也不应手动解压。
Future<void> pickAndImportVpkg(BuildContext context, WidgetRef ref) async {
  try {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>['zip', 'vpkg'],
      withData: false,
    );
    final String? path = result?.files.single.path;
    if (path == null) return;
    if (!context.mounted) return;
    final bool? done = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => _ImportDialog(packagePath: path),
    );
    if (done == true) {
      ref.invalidate(localGamesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('导入完成')),
        );
      }
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法打开文件选择器：$error')),
      );
    }
  }
}

/// 游戏库（首页）：已导入游戏列表、导入加密压缩包 `.zip`、传输到手环、删除。
class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<LocalGame>> games = ref.watch(localGamesProvider);

    return CustomScrollView(
      slivers: <Widget>[
        games.when(
          loading: () => const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (Object error, StackTrace _) => SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.error_outline,
              title: '读取游戏库失败',
              message: '$error',
              action: M3EButton(
                onPressed: () => ref.invalidate(localGamesProvider),
                icon: const Icon(Icons.refresh),
                label: const Text('重试'),
              ),
            ),
          ),
          data: (List<LocalGame> list) {
            if (list.isEmpty) {
              return SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.videogame_asset_outlined,
                  title: '还没有安装游戏',
                  message: '导入加密压缩包（.zip）后自动解密，再逐个传到手环。为避免 DMCA，游戏包通过网盘分发；请勿手动解压，直接导入即可。',
                  action: M3EButton(
                    onPressed: () => pickAndImportVpkg(context, ref),
                    icon: const Icon(Icons.file_open_outlined),
                    label: const Text('导入 .zip'),
                  ),
                ),
              );
            }
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.xl,
              ),
              sliver: SliverList.separated(
                itemCount: list.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
                itemBuilder: (BuildContext context, int index) {
                  if (index == 0) {
                    return _FocalHeader(
                      count: list.length,
                      onImport: () => pickAndImportVpkg(context, ref),
                    );
                  }
                  final LocalGame game = list[index - 1];
                  return _GameCard(
                    game: game,
                    onSend: () => _sendToBand(context, ref, game),
                    onSaves: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        settings: RouteSettings(name: '/saves/${game.id}'),
                        builder: (BuildContext _) => SavesPage(game: game),
                      ),
                    ),
                    onGallery: () => _openGallery(context, ref, game),
                    onSync: () => showDialog<void>(
                      context: context,
                      builder: (BuildContext ctx) =>
                          _ProgressSyncDialog(game: game),
                    ),
                    onDelete: () => _confirmDelete(context, ref, game),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _sendToBand(
      BuildContext context, WidgetRef ref, LocalGame game) async {
    ref.read(shellTabProvider.notifier).select(2);
    try {
      await ref.read(transferControllerProvider.notifier).sendGame(game);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
      }
    }
  }

  Future<void> _openGallery(
      BuildContext context, WidgetRef ref, LocalGame game) async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/gallery/${game.id}'),
        builder: (BuildContext _) => GalleryPage(game: game, repo: repo),
      ),
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, LocalGame game) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除游戏'),
        content: Text('将删除「${game.title}」的本地文件与清单（手环上的副本需另行删除）。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    await repo.delete(game.id);
    ref.invalidate(localGamesProvider);
  }
}

/// 首页焦点头图卡：承载真实数据与唯一主操作（已装数量 + 导入）。
///
/// 用稳定的 M3E filled 卡片替代 Liquid Glass：玻璃在滚动列表上逐帧合成会
/// 出现颜色闪烁，且 Row 内 Expanded 与导入按钮在窄屏会互相挤压。改为上下
/// 两段布局——信息行 + 整宽导入按钮，宽度稳定、不挤压、无重绘闪烁。
class _FocalHeader extends StatelessWidget {
  const _FocalHeader({required this.count, required this.onImport});

  final int count;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return M3ECard(
      variant: M3ECardVariant.filled,
      expanded: true,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_stories_outlined, color: cs.primary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$count 部已装',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '传进手环离线看',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: M3EButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('导入 .zip'),
            ),
          ),
        ],
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({
    required this.game,
    required this.onSend,
    required this.onSaves,
    required this.onGallery,
    required this.onSync,
    required this.onDelete,
  });

  final LocalGame game;
  final VoidCallback onSend;
  final VoidCallback onSaves;
  final VoidCallback onGallery;
  final VoidCallback onSync;
  final VoidCallback onDelete;

  String get _sizeText {
    final int bytes = game.sizeBytes;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
        child: Row(
          children: <Widget>[
            M3EHero(
              tag: libraryGameHeroTag(game.id),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.auto_stories_outlined, color: cs.onPrimaryContainer),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    game.title,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'v${game.versionCode} · ${game.fileCount} 个文件 · $_sizeText',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            M3EButton(
              onPressed: onSend,
              icon: const Icon(Icons.watch_outlined),
              label: const Text('传输'),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              iconColor: cs.onSurfaceVariant,
              onSelected: (String value) {
                if (value == 'saves') onSaves();
                if (value == 'gallery') onGallery();
                if (value == 'sync') onSync();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                const PopupMenuItem<String>(
                  value: 'saves',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.schedule_outlined),
                    title: Text('存档管理'),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'gallery',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.photo_library_outlined),
                    title: Text('画廊'),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'sync',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.sync),
                    title: Text('同步进度'),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'delete',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline),
                    title: Text('删除'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 导入对话框：展示阶段文案，确认后调用 Repository 解密落地。
class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog({required this.packagePath});

  final String packagePath;

  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  String _stage = '';
  String? _error;
  bool _busy = false;
  bool _done = false;

  String get _fileName {
    final int idx = widget.packagePath.lastIndexOf('/');
    return idx >= 0 ? widget.packagePath.substring(idx + 1) : widget.packagePath;
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
      _stage = '准备导入';
    });
    try {
      final LocalGameRepository repo =
          await ref.read(localGameRepositoryProvider.future);
      final LocalGame game = await repo.importPackage(
        packagePath: widget.packagePath,
        onStage: (String stage) {
          if (mounted) setState(() => _stage = stage);
        },
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = true;
        _stage = '已导入 ${game.title}（${game.fileCount} 个文件）';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('导入加密包'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(_fileName, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.md),
          if (_busy)
            Row(
              children: <Widget>[
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: Text(_stage)),
              ],
            )
          else if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: cs.error),
            )
          else if (_done)
            Text(_stage, style: TextStyle(color: cs.primary))
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '不要解压这个压缩包，直接导入会自动解密并逐文件落盘，完成后删除原包。',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '为防止 DMCA，游戏包只通过网盘分发，不放在开源仓库；压缩包已加密，无解压口令，请勿在网盘云解压。',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(_done),
          child: Text(_done ? '完成' : '取消'),
        ),
        if (!_done)
          FilledButton(
            onPressed: _busy ? null : _start,
            child: const Text('开始导入'),
          ),
      ],
    );
  }
}

/// 进度同步对话框：显示手机本地与手环两侧的进度，支持双向覆盖。
class _ProgressSyncDialog extends ConsumerStatefulWidget {
  const _ProgressSyncDialog({required this.game});

  final LocalGame game;

  @override
  ConsumerState<_ProgressSyncDialog> createState() => _ProgressSyncDialogState();
}

class _ProgressSyncDialogState extends ConsumerState<_ProgressSyncDialog> {
  Map<String, dynamic>? _local;
  Map<String, dynamic>? _remote;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    final LocalGameRepository repo =
        await ref.read(localGameRepositoryProvider.future);
    final Map<String, dynamic>? p = await repo.readProgress(widget.game.id);
    if (mounted) setState(() => _local = p);
  }

  static String describe(Map<String, dynamic>? p) {
    if (p == null) return '暂无';
    final String scn =
        (p['scnId']?.toString() ?? '').replaceAll(RegExp(r'\.txt$'), '');
    final int line =
        p['lineIndex'] is num ? (p['lineIndex'] as num).toInt() + 1 : 1;
    final int ts = p['ts'] is num ? (p['ts'] as num).toInt() : 0;
    final String time = ts > 0
        ? DateTime.fromMillisecondsSinceEpoch(ts).toIso8601String().substring(0, 16)
        : '';
    return '${scn.isEmpty ? '—' : scn} · 第 $line 行${time.isEmpty ? '' : ' · $time'}';
  }

  Future<void> _pull() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final Map<String, dynamic> msg = await ref
          .read(transferControllerProvider.notifier)
          .pullProgress(widget.game.id);
      final dynamic progress = msg['progress'];
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (progress is Map) {
          _remote = Map<String, dynamic>.from(progress);
          _local = _remote;
          _message = '已从手环同步并保存到手机';
        } else {
          _message = '手环上没有该游戏的进度（或未连接）';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '拉取失败：$error';
      });
    }
  }

  Future<void> _push() async {
    if (_local == null) {
      setState(() => _message = '手机本地没有可推送的进度');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final bool ok = await ref
          .read(transferControllerProvider.notifier)
          .pushProgress(widget.game.id);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = ok ? '已写入到手环' : '推送失败（未连接或手环拒绝）';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '推送失败：$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('进度同步'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('${widget.game.title}（${widget.game.id}）',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.md),
          Text('手机：${describe(_local)}',
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.xs),
          Text('手环：${describe(_remote)}',
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.md),
          if (_message != null)
            Text(_message!, style: TextStyle(color: cs.primary)),
          Text(
            '同步通过传输通道（get/set_game_progress）完成，需要手环已连接。',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: _busy ? null : _pull,
          child: const Text('从手环拉取'),
        ),
        FilledButton(
          onPressed: _busy ? null : _push,
          child: const Text('推送到手环'),
        ),
      ],
    );
  }
}
