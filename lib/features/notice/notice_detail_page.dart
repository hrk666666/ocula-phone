import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app/app_state_providers.dart';
import '../../core/markdown/markdown_view.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/net/notice.dart';
import 'notice_actions.dart';
import 'notice_widgets.dart';
import '../../core/theme/app_theme.dart';

/// 公告详情页（独立路由）：标题从列表卡片 Hero 展开，正文 Markdown 渲染。
///
/// 进入即标记已读；底部按钮由清单定义（与启动弹窗同一套动作语义）。
class NoticeDetailPage extends ConsumerStatefulWidget {
  const NoticeDetailPage({super.key, required this.notice});

  final CatalogNotice notice;

  @override
  ConsumerState<NoticeDetailPage> createState() => _NoticeDetailPageState();
}

class _NoticeDetailPageState extends ConsumerState<NoticeDetailPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appStateProvider.notifier).markRead(widget.notice.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final CatalogNotice notice = widget.notice;
    final List<NoticeButton> buttons = notice.buttons.isNotEmpty
        ? notice.buttons
        : const <NoticeButton>[
            NoticeButton(label: '我知道了', action: NoticeAction.dismiss),
          ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: cs.surface,
        surfaceTintColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
        title: const Text('公告'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.xxl),
        children: <Widget>[
          Row(
            children: <Widget>[
              NoticeLevelBadge(level: notice.level),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  <String>[
                    if (notice.pinned) '置顶',
                    if (notice.publishedAt.isNotEmpty) notice.publishedAt,
                  ].join(' · '),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          M3EHero(
            tag: noticeHeroTag(notice.id),
            child: Material(
              type: MaterialType.transparency,
              child: Text(
                notice.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          MarkdownView(
            markdown: notice.body,
            onLinkTap: (String url) => openExternalUrl(url, context: context),
          ),
          const SizedBox(height: AppSpacing.xl),
          for (final NoticeButton button in buttons) ...<Widget>[
            SizedBox(
              width: double.infinity,
              child: NoticeActionButton(
                button: button,
                onPressed: () async {
                  final NoticeActionResult result =
                      await performNoticeButton(ref: ref, notice: notice, button: button);
                  if (!context.mounted) return;
                  applyNoticeResult(context, ref, result);
                },
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
        ],
      ),
    );
  }
}
