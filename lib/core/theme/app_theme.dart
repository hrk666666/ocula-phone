import 'package:material_ui/material_ui.dart';

/// 品牌种子色。M3E 的配色体系（[M3EColorScheme.fromSeed]）由它派生全部
/// 语义色角色，页面不得散落硬编码颜色字面量。
// ignore-design: 品牌种子色，仅在主题定义层出现一次；组件一律取 colorScheme 角色。
const Color kSeedColor = Color(0xFF7C4DFF);

/// 设计 token 单一来源（SSOT）。
///
/// 每个 token family 只有一套 t-shirt 尺度，禁止在页面里另起并行数值系列。
/// ui-standards-tokens Iron Law 2：不允许 legacy 数值 scale 与 canonical scale 并存。
abstract final class AppSpacing {
  const AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 40;
  static const double massive = 96;
}

abstract final class AppRadius {
  const AppRadius._();

  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;
  static const double full = 999;
}

abstract final class AppSize {
  const AppSize._();

  static const double iconSm = 16;
  static const double icon = 24;
  static const double iconLg = 32;
  static const double touchTarget = 48;
  static const double coverWidth = 84;
  static const double coverHeight = 112;
  static const double detailCoverWidth = 168;
  static const double detailCoverHeight = 224;
  static const double detailLabelWidth = 88;
}

/// 语义色角色约定（与 M3E token 对齐）：
///
/// - 页面底色：`colorScheme.surface`
/// - 主文本：`colorScheme.onSurface`
/// - 次文本：`colorScheme.onSurfaceVariant`
/// - 分区容器：`colorScheme.surfaceContainer`
/// - 分隔线：`colorScheme.outlineVariant`
/// - 主操作：`colorScheme.primary` / `onPrimary`
/// - 危险操作：`colorScheme.error` / `onError`
///
/// 组件内部一律从 `Theme.of(context).colorScheme` 或 `M3ETheme.of(context)`
/// 取角色，不写死十六进制值。
abstract final class AppTheme {
  const AppTheme._();

  static const double pagePadding = AppSpacing.lg;
  static const double cardRadius = AppRadius.xl;
  static const double sectionGap = AppSpacing.xl;
}
