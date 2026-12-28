import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/markdown/markdown_view.dart';
import '../../core/net/notice.dart';
import 'notice_actions.dart';
import 'notice_widgets.dart';
import '../../core/theme/app_theme.dart';

/// 启动时的公告弹窗：Markdown 正文 + 清单自定义的按钮。
///
/// 返回被点击按钮的 [NoticeActionResult]（按返回键/点遮罩关闭时为 null，
/// 调用方应把 null 当作「已读」处理，避免下次启动重复弹同一条）。
Future<NoticeActionResult?> showNoticeDialog(
  BuildContext context,
  WidgetRef ref,
  CatalogNotice notice,
) {
  return showDialog<NoticeActionResult>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext dialogContext) =>
        _NoticeDialogBody(ref: ref, notice: notice),
  );
}

class _NoticeDialogBody extends StatelessWidget {
  const _NoticeDialogBody({required this.ref, required this.notice});

  final WidgetRef ref;
  final CatalogNotice notice;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final List<NoticeButton> buttons = notice.buttons.isNotEmpty
        ? notice.buttons
        : const <NoticeButton>[
            NoticeButton(label: '我知道了', action: NoticeAction.dismiss),
          ];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.xxl),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  NoticeLevelBadge(level: notice.level),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      notice.pinned ? '置顶公告' : '公告',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  if (notice.publishedAt.isNotEmpty)
                    Text(
                      notice.publishedAt,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                notice.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Flexible(
                child: SingleChildScrollView(
                  child: MarkdownView(
                    markdown: notice.body,
                    compact: true,
                    onLinkTap: (String url) => openExternalUrl(url, context: context),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final NoticeButton button in buttons)
                      NoticeActionButton(
                        button: button,
                        onPressed: () async {
                          final NoticeActionResult result =
                              await performNoticeButton(
                            ref: ref,
                            notice: notice,
                            button: button,
                          );
                          if (!context.mounted) return;
                          if (result.kind == NoticeActionKind.copy) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(result.message ?? '已复制')),
                            );
                            return;
                          }
                          Navigator.of(context).pop(result);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
