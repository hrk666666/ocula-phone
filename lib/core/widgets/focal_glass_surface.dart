import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../motion/m3e_spring.dart';
import '../theme/app_theme.dart';

/// 焦点表面：全应用仅在首页头图卡使用一次，制造「一眼可辨」的品牌记忆点。
///
/// 克制原则：Liquid Glass 不铺开到列表项、设置页或普通卡片；M3E 的系统
/// 一致性继续由 [M3EMaterialApp] 保证。减少动态效果时退回最小磨砂质量。
class FocalGlassSurface extends StatelessWidget {
  const FocalGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = AppRadius.xxl,
  });

  final Widget child;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final bool reduce = M3ESpringMotion.shouldReduceMotion(context);
    return AdaptiveGlass(
      shape: LiquidRoundedSuperellipse(borderRadius: borderRadius),
      settings: const LiquidGlassSettings(blur: 8),
      quality: reduce ? GlassQuality.minimal : GlassQuality.standard,
      child: child,
    );
  }
}
