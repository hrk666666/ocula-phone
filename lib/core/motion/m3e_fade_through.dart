import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

/// 底部目的地切换：**Fade Through**（animations 包 Material Motion）。
///
/// 所有槽位固定套用 [FadeThroughTransition]，只改两个 animation 参数：
/// - 当前页：`animation = _enter`（0→1 淡入并缩放 0.92→1.0），
///   `secondaryAnimation = _zero`（保持完全可见）；
/// - 上一页：`animation = _one`（完全可见），
///   `secondaryAnimation = _exit`（0→1 触发内层反向淡出）；
/// - 其余页：保持完全可见，由 `Offstage` 隐藏。
///
/// 包装链对所有子页完全一致（只改参数），因此切换时不会重建子树，
/// 四个主目的地的 Element/State（滚动位置、输入内容）全部保留；
/// 非当前页 `TickerMode` 关闭，不空转动画。
class M3EFadeThrough extends StatefulWidget {
  const M3EFadeThrough({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<M3EFadeThrough> createState() => _M3EFadeThroughState();
}

class _M3EFadeThroughState extends State<M3EFadeThrough>
    with SingleTickerProviderStateMixin {
  /// 与 M3 fade-through 时间轴对齐（总时长 [M3EMotion.medium2] = 300ms）。
  static const Animation<double> _zero = AlwaysStoppedAnimation<double>(0);
  static const Animation<double> _one = AlwaysStoppedAnimation<double>(1);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: M3EMotion.medium2,
  );

  int? _previous;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previous != null) {
      setState(() => _previous = null);
    }
  }

  @override
  void didUpdateWidget(covariant M3EFadeThrough oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _previous = oldWidget.index;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool animating = _controller.isAnimating;
    final Color transparentSurface =
        Theme.of(context).colorScheme.surface.withValues(alpha: 0);

    final List<Widget> slots = <Widget>[];
    Widget? currentSlot;
    for (int i = 0; i < widget.children.length; i++) {
      final bool isCurrent = i == widget.index;
      final bool isPrevious = animating && i == _previous;
      final bool visible = isCurrent || isPrevious;
      // 当前页淡入、上一页淡出，其余静止；同一 controller 驱动一进一出。
      final Animation<double> enter = isCurrent && animating ? _controller : _one;
      final Animation<double> exit = isPrevious ? _controller : _zero;

      final Widget slot = KeyedSubtree(
        key: ValueKey<int>(i),
        child: FadeThroughTransition(
          animation: enter,
          secondaryAnimation: exit,
          fillColor: transparentSurface,
          child: Offstage(
            offstage: !visible,
            child: IgnorePointer(
              ignoring: !isCurrent,
              child: TickerMode(
                enabled: isCurrent,
                child: widget.children[i],
              ),
            ),
          ),
        ),
      );
      if (isCurrent) {
        currentSlot = slot;
      } else {
        slots.add(slot);
      }
    }
    // 当前页最后绘制（过渡期间压在旧页之上）。
    if (currentSlot != null) slots.add(currentSlot);
    return Stack(fit: StackFit.expand, children: slots);
  }
}
