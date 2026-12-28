import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app/app_info.dart';
import '../../core/app/app_state_providers.dart';
import '../../core/app/app_state_store.dart';
import '../../core/app/update_check.dart';
import '../../core/app/update_controller.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/net/catalog.dart';
import '../../core/net/mirror_pool.dart';
import '../../core/net/network_providers.dart';
import '../about/about_page.dart';
import '../notice/notice_center_page.dart';
import 'appearance_page.dart';
import 'network_page.dart';
import 'storage_page.dart';
import '../../core/theme/app_theme.dart';

/// 设置主页：只放分组入口，各功能在独立子页。
/// 丰富的设置项（网络与节点、存储、外观）各开一页，避免首页拥挤。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppState appState =
        ref.watch(appStateProvider).value ?? const AppState();
    final Catalog? catalog = ref.watch(catalogProvider).value?.catalog;
    final int unread = catalog == null
        ? 0
        : unreadNoticeCount(catalog.notices, appState, AppInfo.versionCode);
    ref.watch(updateCheckProvider);
    final UpdateDecision decision = decideUpdate(
      catalog?.app,
      currentVersionCode: AppInfo.versionCode,
      skippedVersionCode: appState.skippedVersionCode,
    );

    final MirrorStatus mirror = ref.watch(mirrorStatusProvider);

    return CustomScrollView(
      slivers: <Widget>[
        SliverList.list(children: <Widget>[
          _Section(
            title: '消息与更新',
            children: <Widget>[
              _Entry(
                heroKey: 'notice',
                icon: Icons.campaign_outlined,
                title: '公告与消息',
                subtitle: unread > 0 ? '有 $unread 条未读公告' : '暂无未读公告',
                badge: unread > 0 ? '$unread' : null,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NoticeCenterPage(),
                  ),
                ),
              ),
              _Entry(
                heroKey: 'about',
                icon: Icons.system_update_alt,
                title: '更新与关于',
                subtitle: decision.hasUpdate
                    ? '发现新版本 ${decision.release!.versionName}'
                        '${decision.mandatory ? '（必须更新）' : ''}'
                    : '当前版本 ${AppInfo.versionName} (${AppInfo.versionCode})',
                badge: decision.hasUpdate ? '新' : null,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AboutPage(),
                  ),
                ),
              ),
            ],
          ),
          _Section(
            title: '应用',
            children: <Widget>[
              _Entry(
                heroKey: 'network',
                icon: Icons.hub_outlined,
                title: '网络与节点',
                subtitle: mirror.pinnedNodeId == null
                    ? '自动选优 · 保底 ${kBuiltinMirrorNodes.length} + 动态 ${mirror.dynamicCount}'
                    : '已固定节点 · 点击管理',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NetworkPage(),
                  ),
                ),
              ),
              _Entry(
                heroKey: 'storage',
                icon: Icons.storage_outlined,
                title: '存储与缓存',
                subtitle: '数据目录、封面缓存清理与发布签名',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const StoragePage(),
                  ),
                ),
              ),
              _Entry(
                heroKey: 'appearance',
                icon: Icons.palette_outlined,
                title: '外观',
                subtitle: '跟随系统 / 浅色 / 深色',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AppearancePage(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ]),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs, bottom: AppSpacing.sm),
            child: Text(
              title,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: cs.primary,
                  ),
            ),
          ),
          Card(
            elevation: 0,
            color: cs.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.heroKey,
    this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? heroKey;
  final VoidCallback? onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String? badgeText = badge;
    final Widget leading = Icon(icon, color: cs.onSurfaceVariant);
    return ListTile(
      leading: heroKey == null
          ? leading
          : M3EHero(tag: settingsHeroTag(heroKey!), child: leading),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (badgeText != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
              decoration: BoxDecoration(
                color: cs.error,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: cs.onError,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          if (onTap != null) ...<Widget>[
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
          ],
        ],
      ),
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}
