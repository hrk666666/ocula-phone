import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/m3e_hero.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';

/// 外观（独立路由）：主题模式三档切换（跟随系统 / 浅色 / 深色）+ 当前色板。
///
/// 切换作用于全应用，由 [AppThemeController] 统一驱动；色板随选中的亮暗实时
/// 派生，所见即所得。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AppThemeMode mode = ref.watch(themeControllerProvider).mode;

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            backgroundColor: cs.surface,
            surfaceTintColor: cs.surface.withValues(alpha: 0),
            pinned: true,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                M3EHero(
                  tag: settingsHeroTag('appearance'),
                  child: Icon(Icons.palette_outlined, color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('外观', style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
          ),
          SliverList.list(children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
              child: M3ECard(
                variant: M3ECardVariant.filled,
                expanded: true,
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('主题模式',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.sm),
                    Text('切换后全应用即时生效，跟随系统会随系统亮暗自动变化。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            )),
                    const SizedBox(height: AppSpacing.md),
                    M3ESegmentedButton<AppThemeMode>(
                      segments: const <M3ESegment<AppThemeMode>>[
                        M3ESegment(value: AppThemeMode.system, label: '跟随系统'),
                        M3ESegment(value: AppThemeMode.light, label: '浅色'),
                        M3ESegment(value: AppThemeMode.dark, label: '深色'),
                      ],
                      selected: <AppThemeMode>{mode},
                      onSelectionChanged: (Set<AppThemeMode> picked) {
                        if (picked.isEmpty) return;
                        ref.read(themeControllerProvider).setMode(picked.first);
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      children: <Widget>[
                        _Swatch(color: cs.primary, label: '主色'),
                        _Swatch(color: cs.secondary, label: '次色'),
                        _Swatch(color: cs.tertiary, label: '强调'),
                        _Swatch(color: cs.surfaceContainerHighest, label: '容器'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
              child: Text(
                '品牌种子色 #7C4DFF 派生全部语义色；组件统一从 colorScheme 取色，'
                '不写死十六进制值。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.lg),
      child: Column(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}
