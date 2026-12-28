import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app/app_info.dart';
import '../../core/app/app_state_providers.dart';
import '../../core/app/app_state_store.dart';
import '../../core/app/update_check.dart';
import '../../core/markdown/markdown_view.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/net/catalog.dart';
import '../../core/net/network_providers.dart';
import '../../core/net/notice.dart';
import '../about/about_page.dart';
import 'notice_actions.dart';
import 'notice_detail_page.dart';
import 'notice_widgets.dart';
import '../../core/theme/app_theme.dart';

/// 公告中心：新版本提示 + 全部公告（置顶优先，日期倒序），下拉强制刷新。
class NoticeCenterPage extends ConsumerWidget {
  const NoticeCenterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<CatalogSnapshot> catalogAsync = ref.watch(catalogProvider);
    final AppState appState =
        ref.watch(appStateProvider).value ?? const AppState();

    Future<void> refresh() => ref.read(catalogProvider.notifier).refresh();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: cs.surface,
        surfaceTintColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            M3EHero(
              tag: settingsHeroTag('notice'),
              child: Icon(Icons.campaign_outlined, color: cs.onSurfaceVariant),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Text('公告与消息'),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: refresh,
          ),
        ],
      ),
      body: catalogAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => _ErrorState(
          message: '$error',
          onRetry: refresh,
        ),
        data: (CatalogSnapshot snapshot) {
          final List<CatalogNotice> notices =
              sortedNotices(snapshot.catalog.notices, AppInfo.versionCode);
          final UpdateDecision decision = decideUpdate(
            snapshot.catalog.app,
            currentVersionCode: AppInfo.versionCode,
            skippedVersionCode: appState.skippedVersionCode,
          );
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xxl),
              children: <Widget>[
                if (decision.hasUpdate) ...<Widget>[
                  _UpdateBanner(
                    decision: decision,
                    onDownload: () => openExternalUrl(
                        decision.release!.url,
                        context: context),
                    onDetails: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AboutPage(),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (notices.isEmpty && !decision.hasUpdate)
                  const _EmptyNotices(),
                for (final CatalogNotice notice in notices)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: _NoticeCard(
                      notice: notice,
                      unread: !appState.isRead(notice.id),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NoticeDetailPage(notice: notice),
                        ),
                      ),
                    ),
                  ),
                if (notices.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Center(
                    child: Text(
                      '公告与更新来自分发仓库 · 下拉刷新',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({
    required this.decision,
    required this.onDownload,
    required this.onDetails,
  });

  final UpdateDecision decision;
  final VoidCallback onDownload;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AppRelease release = decision.release!;
    return Card(
      elevation: 0,
      color: cs.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.system_update_alt, color: cs.onPrimaryContainer),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    '发现新版本 ${release.versionName}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (decision.mandatory)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: cs.error,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '必须更新',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onError,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '当前版本 ${AppInfo.versionName} (${AppInfo.versionCode})',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onPrimaryContainer.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: onDownload,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('前往网盘下载'),
                ),
                TextButton(
                  onPressed: onDetails,
                  child: const Text('更新详情'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.notice,
    required this.unread,
    required this.onTap,
  });

  final CatalogNotice notice;
  final bool unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final String summary = markdownToPlainText(notice.body);
    return Card(
      elevation: 0,
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.md, AppSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              NoticeLevelBadge(level: notice.level),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: M3EHero(
                            tag: noticeHeroTag(notice.id),
                            child: Material(
                              type: MaterialType.transparency,
                              child: Text(
                                notice.title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (unread)
                          Padding(
                            padding: const EdgeInsets.only(left: AppSpacing.sm, top: AppSpacing.sm),
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: cs.error,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      <String>[
                        if (notice.pinned) '置顶',
                        if (notice.publishedAt.isNotEmpty) notice.publishedAt,
                      ].join(' · '),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (summary.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyNotices extends StatelessWidget {
  const _EmptyNotices();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.massive),
      child: Column(
        children: <Widget>[
          Icon(Icons.notifications_none, size: 48, color: cs.onSurfaceVariant),
          const SizedBox(height: AppSpacing.md),
          Text(
            '暂无公告',
            style: theme.textTheme.titleMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '有新公告或版本更新时会出现在这里',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_outlined, size: 48, color: cs.error),
            const SizedBox(height: AppSpacing.md),
            Text(
              '无法获取公告',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}
