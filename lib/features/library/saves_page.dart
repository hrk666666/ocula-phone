import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/game/local_game.dart';
import '../../core/motion/m3e_hero.dart';
import '../transfer/transfer_controller.dart';
import '../../core/theme/app_theme.dart';

/// 存档管理（手环 8 槽 × 手机镜像双端查看 / 迁移）。
///
/// - 列表来自手环 `get_save_index`（只读 `s/index.json`，<1KB，不含 gameState）；
/// - 「保存到手机」按需 `get_save_slot` 拉完整条目，落到 `g/<id>/saves.json` 对应槽；
/// - 「写入手环」把手机镜像该槽 `set_save_slot` 写回 `s/<n>.json` + 索引；
/// - 「删除」调用 `delete_save_slot` 并同步清空手机镜像。
class SavesPage extends ConsumerStatefulWidget {
  const SavesPage({super.key, required this.game});

  final LocalGame game;

  @override
  ConsumerState<SavesPage> createState() => _SavesPageState();
}

class _SavesPageState extends ConsumerState<SavesPage> {
  static const int _slotCount = 8;

  List<dynamic> _band = List<dynamic>.filled(_slotCount, null, growable: true);
  List<dynamic> _local = List<dynamic>.filled(_slotCount, null, growable: true);
  bool _loading = true;
  String? _bandError;
  final Set<int> _busy = <int>{};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final TransferController c = ref.read(transferControllerProvider.notifier);
    List<dynamic> local = List<dynamic>.filled(_slotCount, null, growable: true);
    List<dynamic> band = List<dynamic>.filled(_slotCount, null, growable: true);
    String? error;
    try {
      local = await c.localSaves(widget.game.id);
    } catch (e) {
      error = '读取手机镜像失败：$e';
    }
    try {
      band = await c.fetchSaveIndex(widget.game.id);
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _local = local;
      _band = band;
      _bandError = error;
      _loading = false;
    });
  }

  Future<void> _run(
    int index,
    Future<void> Function(TransferController c) action,
    String okMessage,
  ) async {
    if (_busy.contains(index)) return;
    setState(() => _busy.add(index));
    try {
      await action(ref.read(transferControllerProvider.notifier));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(okMessage)),
      );
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int bandCount = List<dynamic>.of(_band).whereType<Map>().length;
    final int localCount = List<dynamic>.of(_local).whereType<Map>().length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: cs.surface,
        surfaceTintColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
        leading: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.sm),
          child: M3EHero(
            tag: libraryGameHeroTag(widget.game.id),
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
        ),
        title: Text(
          '存档管理 · ${widget.game.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
              children: <Widget>[
                Text(
                  '手环 $bandCount 槽有存档 · 手机镜像 $localCount 槽',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                ),
                if (_bandError != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Card(
                    elevation: 0,
                    color: cs.errorContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.link_off, color: cs.onErrorContainer),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Text(
                              '无法读取手环存档：$_bandError',
                              style: TextStyle(color: cs.onErrorContainer),
                            ),
                          ),
                          TextButton(
                            onPressed: _reload,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                for (int i = 0; i < _slotCount; i++) _slotCard(context, i),
              ],
            ),
    );
  }

  String _dateOf(dynamic meta) {
    if (meta is! Map) return '';
    final String date = meta['date']?.toString() ?? '';
    if (date.isNotEmpty) return date;
    final dynamic ts = meta['ts'];
    if (ts is num && ts > 0) {
      final DateTime dt = DateTime.fromMillisecondsSinceEpoch(ts.toInt());
      String two(int v) => v.toString().padLeft(2, '0');
      return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
    }
    return '';
  }

  Widget _slotCard(BuildContext context, int index) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Map<dynamic, dynamic>? bandMeta =
        _band[index] is Map ? _band[index] as Map : null;
    final Map<dynamic, dynamic>? localEntry =
        _local[index] is Map ? _local[index] as Map : null;
    final bool busy = _busy.contains(index);

    final String chapter = bandMeta?['chapterName']?.toString() ?? '';
    final String preview = bandMeta?['preview']?.toString() ?? '';
    final String date = _dateOf(bandMeta);
    final bool hasBand = bandMeta != null;
    final bool hasLocal = localEntry != null;

    final List<PopupMenuEntry<String>> items = <PopupMenuEntry<String>>[
      if (hasBand)
        const PopupMenuItem<String>(
          value: 'pull',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.download_outlined),
            title: Text('保存到手机'),
          ),
        ),
      if (hasLocal)
        const PopupMenuItem<String>(
          value: 'push',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.upload_outlined),
            title: Text('写入手环'),
          ),
        ),
      if (hasBand)
        const PopupMenuItem<String>(
          value: 'delete',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline),
            title: Text('删除手环存档'),
          ),
        ),
    ];

    return Card(
      elevation: 0,
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: hasBand ? cs.primaryContainer : cs.surfaceContainerHighest,
          foregroundColor: hasBand ? cs.onPrimaryContainer : cs.onSurfaceVariant,
          child: Text('${index + 1}'),
        ),
        title: Text(
          hasBand ? (chapter.isEmpty ? '存档' : chapter) : '空槽',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (hasBand && (date.isNotEmpty || preview.isNotEmpty))
              Text(
                <String>[date, preview].where((String s) => s.isNotEmpty).join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            Text(
              '手机镜像：${hasLocal ? '有' : '无'}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: hasLocal ? cs.primary : cs.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        trailing: busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : (items.isEmpty
                ? null
                : PopupMenuButton<String>(
                    tooltip: '存档操作',
                    iconColor: cs.onSurfaceVariant,
                    onSelected: (String value) {
                      final String gid = widget.game.id;
                      if (value == 'pull') {
                        _run(
                          index,
                          (TransferController c) => c.pullSlotToPhone(gid, index),
                          '已保存到手机镜像',
                        );
                      } else if (value == 'push') {
                        _run(
                          index,
                          (TransferController c) async {
                            final bool ok = await c.pushSaveSlot(gid, index);
                            if (!ok) throw StateError('写入手环失败');
                          },
                          '已写入手环',
                        );
                      } else if (value == 'delete') {
                        _run(
                          index,
                          (TransferController c) async {
                            final bool ok = await c.deleteSaveSlot(gid, index);
                            if (!ok) throw StateError('删除手环存档失败');
                          },
                          '已删除手环存档',
                        );
                      }
                    },
                    itemBuilder: (BuildContext context) => items,
                  )),
      ),
    );
  }
}
