import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import 'm3e_spring.dart';

/// 底部目的地切换：**方向感知的横向连贯动画**（Shared Axis X 语义 + M3E 弹簧物理）。
///
/// 与无方向的 [M3EFadeThrough] 不同，这里把「相邻目的地」的空间顺序映射为
/// 横向运动方向，切换具备正确次序：
/// - 索引增大（从左到右点）：新页从右侧滑入、旧页向左侧滑出；
/// - 索引减小（从右到左点）：新页从左侧滑入、旧页向右侧滑出。
///
/// 进度由 [M3ESpringMotion.spatialDefault]（380 / 0.8）驱动，带轻微过冲；
/// 位移继承过冲以呈现物理惯性，透明度则由同一进度的 clamp 得到（无过冲，
/// 符合 effects 临界阻尼约定）。快速连点时不重置进度，而是从「当前值 + 当前
/// 速度」retarget 到 1，反向切换也能沿原路连续收回，不跳回起点。
///
/// 四个主目的地的 Element/State 全部保活（滚动位置、输入内容不丢），
/// 非当前页 `TickerMode` 关闭，不空转动画。
class M3EDirectionalTabs extends StatefulWidget {
  const M3EDirectionalTabs({
    super.key,
    required this.index,
    required this.children,
    this.travelRatio = 0.22,
  });

  final int index;
  final List<Widget> children;

  /// 横向位移占屏宽的比例，默认 22%（与 M3 Shared Axis X 的克制位移一致）。
  final double travelRatio;

  @override
  State<M3EDirectionalTabs> createState() => _M3EDirectionalTabsState();
}

class _M3EDirectionalTabsState extends State<M3EDirectionalTabs>
    with SingleTickerProviderStateMixin {
  late final MotionController<double> _progress = MotionController<double>(
    motion: M3ESpringMotion.motion(M3ESpringMotion.spatialDefault),
    vsync: this,
    initialValue: 1.0,
    converter: const SingleMotionConverter(),
    velocityTracking: const VelocityTracking.on(),
  );

  int? _previous;

  /// +1：索引增大，新页从右进、旧页往左出；-1：索引减小，方向相反。
  int _direction = 1;

  @override
  void initState() {
    super.initState();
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
  void didUpdateWidget(covariant M3EDirectionalTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    final bool wasIdle = _previous == null;
    _previous = oldWidget.index;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    if (M3ESpringMotion.shouldReduceMotion(context)) {
      _progress
        ..stop()
        ..value = 1.0;
      setState(() => _previous = null);
      return;
    }
    // 空闲时从 0 起；动画中连点则保留当前进度与速度，直接 retarget 到 1。
    if (wasIdle) _progress.value = 0.0;
    _progress.animateTo(1.0);
  }

  @override
  void dispose() {
    _progress.removeStatusListener(_onStatus);
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final double travel = width * widget.travelRatio;
    final int? previous = _previous;
    final bool animating = previous != null;

    final List<Widget> slots = <Widget>[];
    Widget? currentSlot;
    for (int i = 0; i < widget.children.length; i++) {
      final bool isCurrent = i == widget.index;
      final bool isPrevious = animating && i == previous;
      final bool visible = isCurrent || isPrevious;

      final Widget moved = ListenableBuilder(
        listenable: _progress,
        builder: (BuildContext context, Widget? _) {
          final double t = _progress.value;
          final double dx = isCurrent
              ? _direction * (1 - t) * travel
              : (isPrevious ? -_direction * t * travel : 0.0);
          final double opacity = isCurrent
              ? t.clamp(0.0, 1.0)
              : (isPrevious ? (1 - t).clamp(0.0, 1.0) : 1.0);
          return Transform.translate(
            offset: Offset(dx, 0),
            child: Opacity(opacity: opacity, child: widget.children[i]),
          );
        },
      );

      // 稳定 key：currentSlot 绘制时会移到 Stack 末尾，若无 key，Flutter 会按
      // 位置复用 Element，导致各目的地 State（滚动位置、输入内容）错位或丢失。
      final Widget guarded = KeyedSubtree(
        key: ValueKey<int>(i),
        child: Offstage(
          offstage: !visible,
          child: IgnorePointer(
            ignoring: !isCurrent,
            child: TickerMode(enabled: isCurrent, child: moved),
          ),
        ),
      );
      if (isCurrent) {
        currentSlot = guarded;
      } else {
        slots.add(guarded);
      }
    }
    if (currentSlot != null) slots.add(currentSlot);
    return Stack(fit: StackFit.expand, children: slots);
  }
}
