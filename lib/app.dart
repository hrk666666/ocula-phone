import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import 'core/motion/m3e_transitions.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/shell/home_shell.dart';
import 'features/shell/startup_gate.dart';

/// 应用根：M3E 主题 + 受控亮度（跟随系统 / 浅色 / 深色）+ 外壳。
///
/// 页面转场统一走 [kM3ePageTransitionsTheme]：Android 为预测式返回（手势跟手 +
/// Shared Element），其余平台为 M3E shared axis X。
class VnPhoneApp extends ConsumerWidget {
  const VnPhoneApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final M3EThemeData data = M3EThemeData.light(seedColor: kSeedColor);
    final AppThemeController themeController = ref.watch(themeControllerProvider);
    return M3EMaterialApp(
      title: '目遇',
      debugShowCheckedModeBanner: false,
      // M3E 主题：种子色派生全部语义色角色。
      data: data,
      // 亮度由 [AppThemeController] 统一控制（默认跟随系统，可在外观页切换），
      // 关闭 autoTheming 让 controller 的 brightnessOverride 生效。
      autoTheming: false,
      controller: themeController,
      // 不自适应动态取色（避免额外平台依赖，后续可开启）。
      dynamicColoring: false,
      theme: data.toThemeData().copyWith(
        pageTransitionsTheme: kM3ePageTransitionsTheme,
      ),
      darkTheme: data.deriveDarkTemplate().toThemeData().copyWith(
        pageTransitionsTheme: kM3ePageTransitionsTheme,
      ),
      // StartupGate 在首帧后检查公告与新版本（来自 vn-catalog），按需弹窗。
      home: const StartupGate(child: HomeShell()),
    );
  }
}
