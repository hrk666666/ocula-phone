import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/game/local_game.dart';
import '../../core/game/local_game_repository.dart';
import '../../core/motion/m3e_chrome.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';

/// CG / 背景 / 立绘画廊：直接浏览已解密落盘的本机图片（不联网、不走手环）。
///
/// 图片清单来自导入时生成的 `meta.json`，按 `ev/`（事件 CG）、`bg/`（背景）、
/// `ch/`（立绘）分类；点击可全屏缩放查看，进入/退出全屏时顶栏与底栏平滑收放。
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key, required this.game, required this.repo});

  final LocalGame game;
  final LocalGameRepository repo;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  static const List<_GalleryKind> _kinds = <_GalleryKind>[
    _GalleryKind('ev/', '事件 CG'),
    _GalleryKind('bg/', '背景'),
    _GalleryKind('ch/', '立绘'),
  ];

  String _prefix = 'ev/';
  List<String> _images = const <String>[];
  bool _loading = true;
  bool _immersive = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final List<String> images =
        await widget.repo.listImages(widget.game.id, prefix: _prefix);
    if (!mounted) return;
    setState(() {
      _images = images;
      _loading = false;
    });
  }

  void _select(String prefix) {
    if (prefix == _prefix) return;
    setState(() => _prefix = prefix);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String title = widget.game.title;

    return Scaffold(
      body: Column(
        children: <Widget>[
          M3ECollapsibleChrome(
            edge: ChromeEdge.top,
            collapsed: _immersive,
            child: AppBar(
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
              title: Text('画廊 · $title', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.sm),
            child: SegmentedButton<String>(
              segments: _kinds
                  .map((_GalleryKind k) => ButtonSegment<String>(
                        value: k.prefix,
                        label: Text(k.label),
                      ))
                  .toList(growable: false),
              selected: <String>{_prefix},
              onSelectionChanged: (Set<String> selected) {
                if (selected.isNotEmpty) _select(selected.first);
              },
            ),
          ),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_images.isEmpty) {
      return const EmptyState(
        icon: Icons.image_outlined,
        title: '这个分类没有图片',
        message: '游戏内容导入后，图片会按分类出现在这里。',
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xl),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.72,
      ),
      itemCount: _images.length,
      itemBuilder: (BuildContext context, int index) {
        final String rel = _images[index];
        final File file = File('${widget.repo.contentDirOf(widget.game.id)}/$rel');
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: InkWell(
              onTap: () => _preview(context, file, rel),
              child: M3EHero(
                tag: galleryImageHeroTag('${widget.game.id}:$rel'),
                child: Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: 360,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _setShellChrome(bool collapsed) {
    // 顶层 App 有 ProviderScope 时同步收起 shell 底栏；独立 widget 测试无
    // ProviderScope，忽略即可，画廊自身顶栏仍按 _immersive 平滑收放。
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(chromeCollapseProvider.notifier)
          .set(collapsed);
    } on FlutterError {
      // 无 ProviderScope。
    }
  }

  Future<void> _preview(BuildContext context, File file, String rel) async {
    // 进入全屏预览：顶栏向上缩回（shell 底栏同步向下缩回）；关闭时反向滑出。
    setState(() => _immersive = true);
    _setShellChrome(true);
    await showDialog<void>(
      context: context,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.87),
      builder: (BuildContext ctx) {
        return Dialog.fullscreen(
          backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => Navigator.of(ctx).pop(),
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Center(
                      child: M3EHero(
                        tag: galleryImageHeroTag('${widget.game.id}:$rel'),
                        child: Image.file(
                          file,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.broken_image_outlined,
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimary
                                .withValues(alpha: 0.54),
                            size: AppSize.touchTarget,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                child: Text(
                  rel,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context)
                            .colorScheme
                            .onPrimary
                            .withValues(alpha: 0.70),
                      ),
                ),
              ),
            ],
          ),
        );
      },
    );
    _setShellChrome(false);
    if (mounted) {
      setState(() => _immersive = false);
    }
  }
}

class _GalleryKind {
  const _GalleryKind(this.prefix, this.label);

  final String prefix;
  final String label;
}
