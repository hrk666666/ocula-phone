import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';

import 'm3e_predictive_back.dart';

/// 全局页面转场表（Material Motion 三模式分工）：
///
/// - **Android**：[M3EPredictiveBackPageTransitionsBuilder] —— 按钮/程序返回走
///   M3 fade-forwards，Android 14+ 系统返回手势期间跟手预览目标页，
///   松手取消时以 M3E spatial 弹簧（380 / 0.8）从「当前进度 + 当前速度」
///   retarget 回弹、提交时从手指进度无缝衔接目标页完整转场（需 manifest 的
///   `enableOnBackInvokedCallback="true"` 与 targetSdk ≥ 34）。
/// - **其余平台**：[SharedAxisPageTransitionsBuilder] horizontal —— 同级/
///   层级页面共享 X 轴的空间连续感，由 animations 包提供。
///
/// 列表→详情的 Container Transform 由 [OpenContainer] 在列表卡片处发起；
/// 底部目的地切换的 Fade Through 由 `M3EFadeThrough` 承担。
const PageTransitionsTheme kM3ePageTransitionsTheme = PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    TargetPlatform.android: M3EPredictiveBackPageTransitionsBuilder(),
    TargetPlatform.iOS: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.fuchsia: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.linux: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.macOS: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
    TargetPlatform.windows: SharedAxisPageTransitionsBuilder(
      transitionType: SharedAxisTransitionType.horizontal,
    ),
  },
);
