import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/m3e_hero.dart';
import '../../core/game/local_game_repository.dart';
import '../../core/net/cover_cache.dart';
import '../../core/theme/app_theme.dart';
import '../../features/library/library_providers.dart';

/// 存储与数据（独立路由）：数据目录、发布签名、封面缓存清理。
///
/// 缓存清理直接内嵌在本页（概览 + 单项删除 + 全部清空），不再单列「图片缓存」
/// 入口，避免与「清理缓存」重复。缓存采用「缓存优先 + 后台静默更新」：
/// 删除后下次进入作品列表会按需重新下载。
class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  List<CoverCacheEntry> _entries = const <CoverCacheEntry>[];
  int _totalBytes = 0;
  bool _loading = true;
  CoverCache? _cache;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final CoverCache cache = await ref.read(coverCacheProvider.future);
      final List<CoverCacheEntry> entries = await cache.entries();
      final int total = await cache.totalBytes();
      if (!mounted) return;
      setState(() {
        _cache = cache;
        _entries = entries;
        _totalBytes = total;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _clearOne(CoverCacheEntry entry) async {
    final CoverCache? cache = _cache;
    if (cache == null) return;
    await cache.clearOne(entry.key);
    await _load();
  }

  Future<void> _clearAll() async {
    final CoverCache? cache = _cache;
    if (cache == null) return;
    await cache.clearAll();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<LocalGameRepository> repoAsync =
        ref.watch(localGameRepositoryProvider);

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            backgroundColor: cs.surface,
            surfaceTintColor: cs.surface.withValues(alpha: 0),
            pinned: true,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                M3EHero(
                  tag: settingsHeroTag('storage'),
                  child: Icon(Icons.storage_outlined, color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('存储与数据',
                    style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
          ),
          SliverList.list(children: <Widget>[
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.folder_outlined, color: cs.primary),
                      const SizedBox(width: AppSpacing.md),
                      Text('数据目录',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    repoAsync.when(
                      data: (LocalGameRepository r) => r.rootDir,
                      loading: () => '正在解析…',
                      error: (Object e, _) => '解析失败：$e',
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text('游戏解密包、存档与状态文件均保存在此目录。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          )),
                ],
              ),
            ),
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.verified_user_outlined, color: cs.primary),
                      const SizedBox(width: AppSpacing.md),
                      Text('发布签名',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('APK 与手环 rpk 使用同一证书签名。',
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Text('SHA-256: 405c8fcd…b043ff711',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFamily: 'monospace',
                          )),
                ],
              ),
            ),
            // 缓存清理：概览 + 全部清理按钮（与单项删除同属一个功能，不再单列页面）
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.cleaning_services_outlined, color: cs.primary),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text('封面缓存',
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                      if (_entries.isNotEmpty)
                        TextButton.icon(
                          onPressed: _clearAll,
                          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                          label: const Text('全部清理'),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _loading
                        ? '正在统计…'
                        : '${_entries.length} 张封面 · ${_fmtSize(_totalBytes)}',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          color: cs.primary,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    '封面优先从本地秒开，后台静默更新；清理后按需重新下载。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Center(
                  child: Text('暂无缓存封面',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          )),
                ),
              )
            else ...<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
                child: Text('已缓存封面（点右侧删除单项）',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: cs.primary,
                        )),
              ),
              ..._entries.map((CoverCacheEntry e) => Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xs),
                    child: M3ECard(
                      variant: M3ECardVariant.filled,
                      expanded: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                      child: ListTile(
                        leading: Icon(Icons.image_outlined, color: cs.primary),
                        title: Text(e.label.isEmpty ? e.key : e.label,
                            overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${_fmtSize(e.bytes)} · ${_fmtTime(e.cachedAt)}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                        ),
                        trailing: IconButton(
                          tooltip: '删除此项',
                          icon: Icon(Icons.delete_outline, color: cs.error),
                          onPressed: () => _clearOne(e),
                        ),
                      ),
                    ),
                  )),
            ],
            const SizedBox(height: AppSpacing.xl),
          ]),
        ],
      ),
    );
  }

  String _fmtSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }

  String _fmtTime(DateTime t) {
    final DateTime local = t.toLocal();
    return '${local.month}/${local.day} ${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
      child: M3ECard(
        variant: M3ECardVariant.filled,
        expanded: true,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: child,
      ),
    );
  }
}
