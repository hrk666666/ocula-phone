import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app/app_state_providers.dart';
import '../../core/net/notice.dart';
import '../../core/net/quark_launcher.dart';
import '../about/about_page.dart';
import '../shell/shell_controller.dart';

/// 按钮动作执行后的界面后续（由弹窗/详情页决定怎么收尾）。
enum NoticeActionKind { dismiss, snooze, openLink, copy, browse, update }

class NoticeActionResult {
  const NoticeActionResult(this.kind, {this.message});

  final NoticeActionKind kind;

  /// 需要提示给用户的短消息（如「链接已复制」）。
  final String? message;
}

/// 执行公告按钮：[NoticeAction] 的持久化与外部动作在这里完成，
/// 界面导航（关闭弹窗 / 切底栏 / 打开更新页）留给调用方。
Future<NoticeActionResult> performNoticeButton({
  required WidgetRef ref,
  required CatalogNotice notice,
  required NoticeButton button,
}) async {
  final AppStateNotifier notifier = ref.read(appStateProvider.notifier);
  switch (button.action) {
    case NoticeAction.snooze:
      // 稍后提醒：不标已读，24 小时后再弹
      await notifier.snooze(notice.id);
      return const NoticeActionResult(NoticeActionKind.snooze);
    case NoticeAction.dismiss:
      await notifier.markRead(notice.id);
      return const NoticeActionResult(NoticeActionKind.dismiss);
    case NoticeAction.link:
      await notifier.markRead(notice.id);
      await openExternalUrl(button.url);
      return const NoticeActionResult(NoticeActionKind.openLink);
    case NoticeAction.copy:
      await notifier.markRead(notice.id);
      await Clipboard.setData(ClipboardData(text: button.url));
      return const NoticeActionResult(NoticeActionKind.copy, message: '链接已复制');
    case NoticeAction.browse:
      await notifier.markRead(notice.id);
      return const NoticeActionResult(NoticeActionKind.browse);
    case NoticeAction.update:
      await notifier.markRead(notice.id);
      return const NoticeActionResult(NoticeActionKind.update);
  }
}

/// 打开 http(s) 链接：夸克网盘分享链接优先直接唤起夸克网盘 / 夸克客户端，
/// 其余链接走系统浏览器，失败时给出提示。
Future<bool> openExternalUrl(String url, {BuildContext? context}) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('链接无效')),
      );
    }
    return false;
  }
  final bool ok = (uri.host == 'pan.quark.cn' || uri.host.endsWith('.quark.cn'))
      ? (await launchQuarkShare(url)).ok
      : await _launchWeb(uri);
  if (!ok && context != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('无法打开链接，请确认已安装夸克或夸克网盘 App')),
    );
  }
  return ok;
}

Future<bool> _launchWeb(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// 按钮动作之后的界面导航：切底栏 / 进入更新页 / 关闭当前弹窗或页面。
///
/// [popCurrent] 为 true 时 dismiss/snooze/browse 会先关闭当前页面或弹窗
/// （公告弹窗、公告详情页都走这里）。
void applyNoticeResult(
  BuildContext context,
  WidgetRef ref,
  NoticeActionResult? result, {
  bool popCurrent = true,
}) {
  if (result == null) return;
  final NavigatorState navigator = Navigator.of(context);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  switch (result.kind) {
    case NoticeActionKind.browse:
      if (popCurrent) navigator.maybePop();
      ref.read(shellTabProvider.notifier).select(1);
      break;
    case NoticeActionKind.update:
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const AboutPage()),
      );
      break;
    case NoticeActionKind.dismiss:
    case NoticeActionKind.snooze:
      if (popCurrent) navigator.maybePop();
      break;
    case NoticeActionKind.copy:
    case NoticeActionKind.openLink:
      break;
  }
  final String? message = result.message;
  if (message != null) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}
