import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

/// 主题模式三档：跟随系统 / 强制浅色 / 强制深色。
enum AppThemeMode { system, light, dark }

/// 共享的主题亮度控制器：由 `VnPhoneApp` 交给 `M3EMaterialApp`，
/// 外观页用它切换三档，作用于全应用而非局部。
///
/// `M3EMaterialApp` 在 `autoTheming: true` 时 `resolveBrightness` 忽略
/// `brightnessOverride`，因此这里关闭 autoTheming，由本控制器自行跟踪平台
/// 亮度：system 档把 override 同步为当前平台亮度并在系统切换时跟随，
/// light/dark 档锁定绝对值。
class AppThemeController extends M3EThemeController
    with WidgetsBindingObserver {
  AppThemeController() {
    WidgetsBinding.instance.addObserver(this);
    _syncPlatform();
  }

  AppThemeMode _mode = AppThemeMode.system;
  AppThemeMode get mode => _mode;

  void _syncPlatform() {
    setBrightness(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
  }

  void setMode(AppThemeMode mode) {
    _mode = mode;
    switch (mode) {
      case AppThemeMode.system:
        _syncPlatform();
      case AppThemeMode.light:
        setBrightness(Brightness.light);
      case AppThemeMode.dark:
        setBrightness(Brightness.dark);
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (_mode == AppThemeMode.system) _syncPlatform();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final themeControllerProvider = Provider<AppThemeController>((Ref ref) {
  final AppThemeController controller = AppThemeController();
  ref.onDispose(controller.dispose);
  return controller;
});
