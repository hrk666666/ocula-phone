import 'package:material_ui/material_ui.dart';

import 'm3e_spring.dart';

/// Android 预测式返回：委托 Flutter 官方 [PredictiveBackPageTransitionsBuilder]。
///
/// 此前自定义 `WidgetsBindingObserver` 状态机在沙箱 channel 测试里能通过，但
/// 真机不可用：它只把当前页缩小/平移，既没有用 `secondaryAnimation` 驱动下层
/// 目标页从卡片展开预览，提交时还会暴露 `route.animation` 从手指进度跳回满屏
/// 的中间态。预测式返回的核心是「跟手预览目标页」，必须由 primary + secondary
/// 两条动画协同完成，官方共享元素实现正是为此设计：
/// - 手势进行：当前页缩小成卡片、下层目标页同步放大淡入，全程跟手；
/// - 取消：从当前进度连贯回弹到原位，不跳回；
/// - 提交：从手指当前进度无缝衔接目标页完整转场。
///
/// 因此这里继承并直接委托官方 builder（经真机验证），保留 [cancelSpring]
/// 作为 M3E spatial 弹簧参数基准与对称性自检契约；取消回弹的实际曲线由官方
/// shared element transition 提供，保证「可用」优先于自定义手感。
///
/// 需 manifest 的 `enableOnBackInvokedCallback="true"` 与 targetSdk ≥ 34。
class M3EPredictiveBackPageTransitionsBuilder
    extends PredictiveBackPageTransitionsBuilder {
  const M3EPredictiveBackPageTransitionsBuilder({super.fallbackColor});

  /// M3E spatial 弹簧基准（380 / 0.8），供对称性自检与参数对齐。
  static const cancelSpring = M3ESpringMotion.spatialDefault;
}
