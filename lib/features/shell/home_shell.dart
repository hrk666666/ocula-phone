import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../core/motion/m3e_chrome.dart';
import '../../core/motion/m3e_directional_tabs.dart';
import '../../core/motion/m3e_spring.dart';
import '../../core/net/catalog.dart';
import '../../core/net/network_providers.dart';
import '../browse/browse_page.dart';
import '../library/library_page.dart';
import '../settings/settings_page.dart';
import '../transfer/transfer_page.dart';
import 'shell_controller.dart';

/// 应用外壳：可收放的顶栏 + 方向感知的四个主目的地 + 可收放的底部 M3E 导航栏。
///
/// 顶栏与底栏统一托管在 [Column] 而非 [Scaffold.appBar]/[bottomNavigationBar]
/// 固定槽位：收起时由 [M3ECollapsibleChrome] 用 spring 驱动 [SizeTransition]
/// 真正收缩占位（顶栏向上、底栏向下），中间 [Expanded] 的 body 连续延展，
/// 因此那一块不会出现瞬间显隐或留白闪烁，展开时沿同一弹簧对称滑出。
///
/// 目的地切换走 [M3EDirectionalTabs]（方向感知横向连贯动画，State 保活），
/// 顶栏标题随索引做同方向的 spring 连贯过渡。
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int index = ref.watch(shellTabProvider);
    final bool collapsed = ref.watch(chromeCollapseProvider);

    return Scaffold(
      body: Column(
        children: <Widget>[
          M3ECollapsibleChrome(
            edge: ChromeEdge.top,
            collapsed: collapsed,
            child: _ShellTopBar(index: index),
          ),
          Expanded(
            child: M3EDirectionalTabs(
              index: index,
              children: const <Widget>[
                LibraryPage(),
                BrowsePage(),
                TransferPage(),
                SettingsPage(),
              ],
            ),
          ),
          M3ECollapsibleChrome(
            edge: ChromeEdge.bottom,
            collapsed: collapsed,
            child: M3ENavigationBar(
              selectedIndex: index,
              onDestinationSelected: (int i) =>
                  ref.read(shellTabProvider.notifier).select(i),
              destinations: const <M3ENavigationBarDestination>[
                M3ENavigationBarDestination(
                  icon: Icon(Icons.videogame_asset_outlined),
                  selectedIcon: Icon(Icons.videogame_asset),
                  label: '游戏库',
                ),
                M3ENavigationBarDestination(
                  icon: Icon(Icons.explore_outlined),
                  selectedIcon: Icon(Icons.explore),
                  label: '浏览',
                ),
                M3ENavigationBarDestination(
                  icon: Icon(Icons.swap_vert_outlined),
                  selectedIcon: Icon(Icons.swap_vert),
                  label: '传输',
                ),
                M3ENavigationBarDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: '设置',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一顶栏：标题随目的地做同方向的 spring 连贯过渡，actions 按目的地提供。
class _ShellTopBar extends ConsumerStatefulWidget {
  const _ShellTopBar({required this.index});

  final int index;

  @override
  ConsumerState<_ShellTopBar> createState() => _ShellTopBarState();
}

class _ShellTopBarState extends ConsumerState<_ShellTopBar>
    with SingleTickerProviderStateMixin {
  static const List<String> _titles = <String>[
    '游戏库',
    '资源浏览',
    '传输',
    '设置',
  ];

  late final MotionController<double> _progress = MotionController<double>(
    motion: M3ESpringMotion.motion(M3ESpringMotion.spatialDefault),
    vsync: this,
    initialValue: 1.0,
    converter: const SingleMotionConverter(),
    velocityTracking: const VelocityTracking.on(),
  );

  int _shown = 0;
  int? _previous;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _shown = widget.index;
    _progress.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) &&
        _previous != null &&
        mounted) {
      setState(() => _previous = null);
    }
  }

  @override
  void didUpdateWidget(covariant _ShellTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    _previous = _shown;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    _shown = widget.index;
    if (M3ESpringMotion.shouldReduceMotion(context)) {
      _progress
        ..stop()
        ..value = 1.0;
      setState(() => _previous = null);
      return;
    }
    _progress.value = 0.0;
    _progress.animateTo(1.0);
  }

  @override
  void dispose() {
    _progress.removeStatusListener(_onStatus);
    _progress.dispose();
    super.dispose();
  }

  List<Widget>? _actions(BuildContext context) {
    switch (widget.index) {
      case 0:
        return <Widget>[
          IconButton(
            tooltip: '导入 .zip',
            icon: const Icon(Icons.file_open_outlined),
            onPressed: () => pickAndImportVpkg(context, ref),
          ),
        ];
      case 1:
        final AsyncValue<CatalogSnapshot> catalog = ref.watch(catalogProvider);
        return <Widget>[
          IconButton(
            tooltip: '刷新清单',
            icon: const Icon(Icons.refresh),
            onPressed: catalog.isLoading
                ? null
                : () => ref.read(catalogProvider.notifier).refresh(),
          ),
        ];
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int? previous = _previous;
    final double width = MediaQuery.sizeOf(context).width;
    final double travel = width * 0.06;

    Widget titleFor(int i, {required bool isCurrent}) => ListenableBuilder(
          listenable: _progress,
          builder: (BuildContext context, Widget? _) {
            final double t = _progress.value;
            final double dx = isCurrent
                ? _direction * (1 - t) * travel
                : -_direction * t * travel;
            final double opacity =
                isCurrent ? t.clamp(0.0, 1.0) : (1 - t).clamp(0.0, 1.0);
            return Transform.translate(
              offset: Offset(dx, 0),
              child: Opacity(
                opacity: opacity,
                child: Text(
                  _titles[i],
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            );
          },
        );

    final List<Widget> titles = <Widget>[];
    if (previous != null) {
      titles.add(Positioned.fill(
        child: Align(
          alignment: Alignment.centerLeft,
          child: titleFor(previous, isCurrent: false),
        ),
      ));
    }
    titles.add(Positioned.fill(
      child: Align(
        alignment: Alignment.centerLeft,
        child: titleFor(_shown, isCurrent: true),
      ),
    ));

    return AppBar(
      backgroundColor: cs.surface,
      surfaceTintColor: cs.surface.withValues(alpha: 0),
      title: SizedBox(
        height: kToolbarHeight,
        child: Stack(children: titles),
      ),
      actions: _actions(context),
    );
  }
}
