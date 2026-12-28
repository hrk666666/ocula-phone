import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/net/catalog.dart';
import '../../core/net/cover_cache.dart';

/// 列表封面 → 详情封面共享的 Hero tag（按作品 id 唯一）。
Object catalogCoverHeroTag(String gameId) => 'catalog-cover:$gameId';

/// 清单封面：缓存优先 + 后台静默更新（stale-while-revalidate）。
///
/// - 首帧命中本地缓存直接用 [Image.file] 渲染（秒开，弱网也能立刻看到旧图）；
/// - 命中后仍在后台拉取最新图并原子替换缓存，完成后无感切换；
/// - 未命中时显示占位，下载完成后落盘再渲染；
/// - 列表卡片与详情页各自包 Hero，本组件只负责图片来源，避免 tag 重复。
class GameCover extends ConsumerStatefulWidget {
  const GameCover({super.key, required this.game, required this.repo});

  final CatalogGame game;
  final CatalogRepository repo;

  @override
  ConsumerState<GameCover> createState() => _GameCoverState();
}

class _GameCoverState extends ConsumerState<GameCover> {
  File? _file;
  bool _refreshing = false;

  String get _key => CoverCache.keyFor(widget.game.cover);

  @override
  void initState() {
    super.initState();
    _file = _readCacheSync();
    // 首帧后启动后台刷新：命中缓存时静默更新，未命中时填充缓存。
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant GameCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.cover != widget.game.cover) {
      _file = _readCacheSync();
      _refresh();
    }
  }

  /// 同步读取缓存仅用于首帧；缓存实例未就绪时返回 null。
  File? _readCacheSync() {
    try {
      final CoverCache? cache = ref.read(coverCacheProvider).value;
      return cache?.cached(_key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh() async {
    if (_refreshing || !mounted) return;
    _refreshing = true;
    try {
      final CoverCache cache = await ref.read(coverCacheProvider.future);
      if (!mounted) return;
      // 缓存实例就绪后先同步命中一次：即使首帧 provider 未就绪，也能在
      // 任何网络请求之前立刻显示旧图（真正的 cache-first）。
      final File? hit = cache.cached(_key);
      if (hit != null && _file == null && mounted) {
        setState(() => _file = hit);
      }
      final List<Uri> uris = widget.repo.assetUris(widget.game.cover);
      if (uris.isEmpty || !mounted) return;
      final File? fresh = await cache.refresh(
        sourcePath: widget.game.cover,
        label: widget.game.title,
        uris: uris,
      );
      if (fresh != null && mounted) {
        setState(() => _file = fresh);
      }
    } catch (_) {
      // 刷新失败不影响已缓存图片展示。
    } finally {
      _refreshing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget placeholder = Container(
      color: cs.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined, color: cs.onSurfaceVariant),
    );
    final File? file = _file;
    if (file == null) return placeholder;
    return Image.file(
      file,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      gaplessPlayback: true,
    );
  }
}
