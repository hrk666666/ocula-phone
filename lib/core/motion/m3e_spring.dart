import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:motor/motor.dart';

import '../theme/app_theme.dart';

/// M3E 弹簧物理动效入口。
///
/// Material 3 Expressive 的核心变化是「弹簧物理取代 easing+duration」，且
/// **spatial 与 effects 必须用不同弹簧**：
///
/// - spatial（位置 / 尺寸 / 圆角 / 缩放）：[M3EMotion.expressiveSpatialDefault]
///   等 expressive 弹簧，damping < 1，带轻微过冲，制造物理触感；
/// - effects（颜色 / 透明度 / elevation）：[M3EMotion.effectsFast] 等 standard
///   弹簧，damping = 1.0，临界阻尼无过冲，只做平滑淡入淡出。
///
/// 任何交互态动效一律走这里的 spring 入口，不得手写
/// `AnimatedContainer(duration: ...)` 或 `CurvedAnimation` 冒充物理动效。
abstract final class M3ESpringMotion {
  const M3ESpringMotion._();

  /// 空间默认弹簧（380 / 0.8）：尺寸、位置、圆角变形。
  static const M3ESpring spatialDefault = M3EMotion.expressiveSpatialDefault;

  /// 空间按压弹簧（380 / 0.55）：按压挤压、松手回弹。
  static const M3ESpring spatialPress = M3EMotion.expressiveSpatialPress;

  /// 空间快捷弹簧（800 / 0.6）：轻量位移动效。
  static const M3ESpring spatialFast = M3EMotion.expressiveSpatialFast;

  /// 效果快捷弹簧（3800 / 1.0）：state layer、透明度，无过冲。
  static const M3ESpring effectsFast = M3EMotion.effectsFast;

  /// 效果默认弹簧（1600 / 1.0）：颜色、elevation 过渡，无过冲。
  static const M3ESpring effectsDefault = M3EMotion.effectsDefault;

  /// 把 M3E 弹簧 token 转成 motor 的物理 [Motion]。
  static Motion motion(M3ESpring spring) =>
      SpringMotion(spring.toDescription());

  /// Hero 飞行用的对称曲线。
  ///
  /// Hero 在未显式设置 [Hero.reverseCurve] 时走 `curve.flipped`，那是曲线关于
  /// (0.5, 0.5) 的中心镜像，不是数学逆函数；非对称曲线（easeOut / elasticOut）
  /// 依赖它会造成往返路径不对称。选对称曲线 [Curves.easeInOut] 后
  /// `flipped == 自身 == 逆函数`，正向与逆向严格同路径、同速度分布。
  /// 两处 Hero 仍显式写出 curve 与 reverseCurve，不依赖 null 默认。
  static const Curve heroSymmetricCurve = Curves.easeInOut;

  /// 系统「减少动态效果」开启时，直接跳到目标值，不跑弹簧。
  static bool shouldReduceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);
}

/// 空间属性弹簧动画：用 expressive 弹簧驱动一个 double 值（缩放 / 位移 / 圆角）。
///
/// 与 [M3ESpringEffects] 分开，避免把过冲弹簧用在透明度或颜色上。
class M3ESpringSpatial extends StatelessWidget {
  const M3ESpringSpatial({
    super.key,
    required this.value,
    required this.builder,
    this.spring = M3ESpringMotion.spatialDefault,
    this.child,
  });

  final double value;
  final ValueWidgetBuilder<double> builder;
  final M3ESpring spring;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SingleMotionBuilder(
      value: value,
      motion: M3ESpringMotion.motion(spring),
      active: !M3ESpringMotion.shouldReduceMotion(context),
      builder: builder,
      child: child,
    );
  }
}

/// 效果属性弹簧动画：用 standard effects 弹簧（无过冲）驱动透明度 / 颜色插值。
class M3ESpringEffects extends StatelessWidget {
  const M3ESpringEffects({
    super.key,
    required this.value,
    required this.builder,
    this.spring = M3ESpringMotion.effectsFast,
    this.child,
  });

  final double value;
  final ValueWidgetBuilder<double> builder;
  final M3ESpring spring;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SingleMotionBuilder(
      value: value,
      motion: M3ESpringMotion.motion(spring),
      active: !M3ESpringMotion.shouldReduceMotion(context),
      builder: builder,
      child: child,
    );
  }
}

/// 按压弹簧容器：按压时 spatial 挤压回弹、effects 铺开 state layer。
///
/// 两条独立弹簧链：
/// - 缩放 1 → [pressScale] → 1 走 [M3ESpringMotion.spatialPress]（有过冲）；
/// - state layer 透明度 0 → [stateLayerOpacity] → 0 走
///   [M3ESpringMotion.effectsFast]（临界阻尼，无过冲）。
///
/// 适用于列表卡片、关键 CTA 等需要「按压预判」的交互表面。
class M3ESpringPress extends StatefulWidget {
  const M3ESpringPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressScale = 0.96,
    this.stateLayerOpacity = 0.08,
    this.borderRadius = AppRadius.xxl,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressScale;
  final double stateLayerOpacity;
  final double borderRadius;
  final String? semanticLabel;

  @override
  State<M3ESpringPress> createState() => _M3ESpringPressState();
}

class _M3ESpringPressState extends State<M3ESpringPress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null || widget.onLongPress != null;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double targetScale = enabled && _pressed ? widget.pressScale : 1.0;
    final double targetLayer =
        enabled && _pressed ? widget.stateLayerOpacity : 0.0;

    return Semantics(
      label: widget.semanticLabel,
      button: enabled,
      // 用 Listener 的 pointer down/up/cancel 驱动按压态：GestureDetector.onTapDown
      // 在 Flutter 中是 tap 确认（抬手）时才回调，按下瞬间不会触发，无法「预判」。
      // pointer down 即挤压，松手/取消则以当前值 + 当前速度 retarget 回弹。
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: enabled ? (_) => _setPressed(true) : null,
        onPointerUp: enabled ? (_) => _setPressed(false) : null,
        onPointerCancel: enabled ? (_) => _setPressed(false) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: M3ESpringSpatial(
            value: targetScale,
            spring: M3ESpringMotion.spatialPress,
            builder: (BuildContext context, double scale, Widget? child) =>
                Transform.scale(
              scale: scale,
              child: M3ESpringEffects(
                value: targetLayer,
                spring: M3ESpringMotion.effectsFast,
                builder: (BuildContext context, double layer, Widget? inner) =>
                    ClipRRect(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: <Widget>[
                      inner!,
                      if (layer > 0.001)
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: cs.onSurface.withValues(alpha: layer),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                child: child,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
