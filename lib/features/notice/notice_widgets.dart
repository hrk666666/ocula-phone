import 'package:material_ui/material_ui.dart';

import '../../core/net/notice.dart';

/// 公告详情的 Hero 共享标签（列表卡片 → 详情页标题）。
String noticeHeroTag(String noticeId) => 'notice-$noticeId';

/// 公告级别对应的强调色。
Color noticeLevelColor(ColorScheme cs, NoticeLevel level) {
  switch (level) {
    case NoticeLevel.critical:
      return cs.error;
    case NoticeLevel.important:
      return cs.tertiary;
    case NoticeLevel.info:
      return cs.primary;
  }
}

IconData _levelIcon(NoticeLevel level) {
  switch (level) {
    case NoticeLevel.critical:
      return Icons.report_problem_outlined;
    case NoticeLevel.important:
      return Icons.campaign_outlined;
    case NoticeLevel.info:
      return Icons.info_outline;
  }
}

/// 公告级别徽标（圆形底色 + 图标）。
class NoticeLevelBadge extends StatelessWidget {
  const NoticeLevelBadge({super.key, required this.level, this.size = 32});

  final NoticeLevel level;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color color = noticeLevelColor(cs, level);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Icon(_levelIcon(level), size: size * 0.56, color: color),
    );
  }
}

/// 按清单里的 `style` 生成对应强调层级的按钮。
class NoticeActionButton extends StatelessWidget {
  const NoticeActionButton({
    super.key,
    required this.button,
    required this.onPressed,
  });

  final NoticeButton button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final Widget label = Text(button.label);
    switch (button.style) {
      case 'primary':
        return FilledButton(onPressed: onPressed, child: label);
      case 'tonal':
        return FilledButton.tonal(onPressed: onPressed, child: label);
      default:
        return TextButton(onPressed: onPressed, child: label);
    }
  }
}
