import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app/app_info.dart';
import '../../core/app/app_state_providers.dart';
import '../../core/markdown/markdown_view.dart';
import '../../core/net/notice.dart';
import '../notice/notice_actions.dart';
import '../../core/theme/app_theme.dart';

/// 发现新版本弹窗：展示 Markdown 更新日志 + 网盘下载入口。
///
/// [mandatory] 为 true 时不可关闭（无「稍后」「忽略」按钮、点遮罩/返回键无效），
/// 只有「前往网盘下载」与（换机等场景）返回键被拦截。
Future<void> showUpdateDialog(
  BuildContext context,
  WidgetRef ref, {
  required AppRelease release,
  required bool mandatory,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !mandatory,
    builder: (BuildContext dialogContext) => PopScope<void>(
      canPop: !mandatory,
      // 强制更新时拦截系统返回并给出明确预判反馈；非强制时正常弹出并保留
      // Android 14+ 的预测式返回预览。
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && mandatory && dialogContext.mounted) {
          ScaffoldMessenger.of(dialogContext).showSnackBar(
            const SnackBar(content: Text('此版本必须更新后才能继续使用')),
          );
        }
      },
      child: _UpdateDialogBody(
        ref: ref,
        release: release,
        mandatory: mandatory,
        dialogContext: dialogContext,
      ),
    ),
  );
}

class _UpdateDialogBody extends StatelessWidget {
  const _UpdateDialogBody({
    required this.ref,
    required this.release,
    required this.mandatory,
    required this.dialogContext,
  });

  final WidgetRef ref;
  final AppRelease release;
  final bool mandatory;
  final BuildContext dialogContext;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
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
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.system_update_alt,
                        size: 18, color: cs.primary),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      '发现新版本',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  if (mandatory)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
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
              const SizedBox(height: AppSpacing.sm),
              Text(
                'v${release.versionName}',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '当前版本 ${AppInfo.versionName} (${AppInfo.versionCode})',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (release.notes.trim().isNotEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    child: MarkdownView(
                      markdown: release.notes,
                      compact: true,
                      onLinkTap: (String url) =>
                          openExternalUrl(url, context: context),
                    ),
                  ),
                )
              else
                const SizedBox(height: AppSpacing.xs),
              const SizedBox(height: AppSpacing.md),
              Text(
                '安装包由网盘链接提供，下载后手动安装',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (!mandatory)
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('稍后'),
                      ),
                    if (!mandatory)
                      TextButton(
                        onPressed: () async {
                          await ref
                              .read(appStateProvider.notifier)
                              .skipVersion(release.versionCode);
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                        },
                        child: const Text('忽略此版本'),
                      ),
                    FilledButton.icon(
                      onPressed: release.url.isEmpty
                          ? null
                          : () => openExternalUrl(release.url,
                              context: dialogContext),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('前往网盘下载'),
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
