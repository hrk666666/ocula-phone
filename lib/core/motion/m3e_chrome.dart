import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'm3e_spring.dart';

/// 顶栏 / 底栏的「收放」方向。
enum ChromeEdge { top, bottom }

/// 沉浸开关：true 时顶栏向上缩回、底栏向下缩回，false 时反向滑出。
///
/// 采用 [M3ESpringMotion.spatialDefault]（380 / 0.8）驱动，收起与展开从
/// 当前值 + 当前速度 retarget，严格「从哪来回哪去」。
///
/// 收放用 [SizeTransition] 真正收缩占位（顶栏靠顶对齐向上收、底栏靠底对齐
/// 向下收），body 连续延展，而非 Offstage / 条件渲染的瞬间显隐，因此那一块
/// 不会出现空档闪烁。
class ChromeCollapseNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool collapsed) {
    if (state == collapsed) return;
    state = collapsed;
  }
}

final chromeCollapseProvider =
    NotifierProvider<ChromeCollapseNotifier, bool>(
      ChromeCollapseNotifier.new,
    );

/// 可收放的顶栏 / 底栏容器。
///
/// 收起时沿 [edge] 方向平滑缩回并淡出，禁止命中；展开时按同一弹簧反向滑出。
/// 收缩过程中 body 会自动延展占位，无重排跳变。
class M3ECollapsibleChrome extends StatelessWidget {
  const M3ECollapsibleChrome({
    super.key,
    required this.edge,
    required this.collapsed,
    required this.child,
  });

  final ChromeEdge edge;
  final bool collapsed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double target = collapsed ? 1.0 : 0.0;
    return M3ESpringSpatial(
      value: target,
      spring: M3ESpringMotion.spatialDefault,
      builder: (BuildContext context, double t, Widget? childWidget) {
        // t: 0 = 完全展开，1 = 完全收起；sizeFactor 反向。
        final double factor = (1.0 - t).clamp(0.0, 1.0);
        final double opacity = factor;
        return SizeTransition(
          sizeFactor: AlwaysStoppedAnimation<double>(factor),
          alignment:
              edge == ChromeEdge.top ? Alignment.topCenter : Alignment.bottomCenter,
          child: Opacity(
            opacity: opacity,
            child: IgnorePointer(ignoring: collapsed, child: childWidget),
          ),
        );
      },
      child: child,
    );
  }
}
