/// 分发清单里的公告与应用更新模型（`catalog.<hash8>.json` 的 `notices` / `app`）。
///
/// 两段均为可选字段：老清单缺省时视为「没有公告 / 没有更新」，客户端行为不变。
/// 公告正文与更新说明都是 Markdown，由 `MarkdownView` 渲染；按钮完全由清单自定义，
/// 客户端只解释 [NoticeAction] 这一组动作语义。
library;

/// 公告按钮的动作语义（与 `catalog/scripts/publish.py` 的 `BUTTON_ACTIONS` 对齐）。
enum NoticeAction {
  /// 打开外部链接（公告正文里的网盘外链等），`url` 必填。
  link,

  /// 切到「浏览」页（看作品列表）。
  browse,

  /// 打开更新/关于页；若当前确有新版本，则引导到网盘下载。
  update,

  /// 关闭并标记已读。
  dismiss,

  /// 稍后提醒（一段时间内不再弹这条）。
  snooze,

  /// 复制 `url` 字段里的文本到剪贴板。
  copy,
}

NoticeAction parseNoticeAction(String raw) {
  switch (raw) {
    case 'link':
      return NoticeAction.link;
    case 'browse':
      return NoticeAction.browse;
    case 'update':
      return NoticeAction.update;
    case 'snooze':
      return NoticeAction.snooze;
    case 'copy':
      return NoticeAction.copy;
    case 'dismiss':
    default:
      return NoticeAction.dismiss;
  }
}

/// 公告按钮（`notices[].buttons[]`）。
class NoticeButton {
  const NoticeButton({
    required this.label,
    required this.action,
    this.url = '',
    this.style = 'text',
  });

  final String label;
  final NoticeAction action;
  final String url;

  /// `primary` / `tonal` / `text`，决定按钮外观强调层级。
  final String style;

  factory NoticeButton.fromJson(Map<String, dynamic> m) {
    return NoticeButton(
      label: m['label']?.toString() ?? '',
      action: parseNoticeAction(m['action']?.toString() ?? 'dismiss'),
      url: m['url']?.toString() ?? '',
      style: m['style']?.toString() ?? 'text',
    );
  }
}

/// 公告级别，决定卡片与弹窗的强调色。
enum NoticeLevel { info, important, critical }

NoticeLevel parseNoticeLevel(String raw) {
  switch (raw) {
    case 'important':
      return NoticeLevel.important;
    case 'critical':
      return NoticeLevel.critical;
    case 'info':
    default:
      return NoticeLevel.info;
  }
}

/// 一条公告（`notices[]`）。
class CatalogNotice {
  const CatalogNotice({
    required this.id,
    required this.title,
    required this.body,
    required this.publishedAt,
    this.level = NoticeLevel.info,
    this.pinned = false,
    this.minVersionCode,
    this.maxVersionCode,
    this.buttons = const <NoticeButton>[],
  });

  final String id;
  final String title;

  /// Markdown 正文。
  final String body;

  /// `YYYY-MM-DD`。
  final String publishedAt;
  final NoticeLevel level;
  final bool pinned;

  /// 可见版本范围（闭区间，null 表示不限）。
  final int? minVersionCode;
  final int? maxVersionCode;

  /// 自定义按钮；为空时客户端回退到单个「我知道了」。
  final List<NoticeButton> buttons;

  factory CatalogNotice.fromJson(Map<String, dynamic> m) {
    final List<NoticeButton> buttons = <NoticeButton>[];
    final dynamic rawButtons = m['buttons'];
    if (rawButtons is List) {
      for (final dynamic item in rawButtons) {
        if (item is Map) {
          final NoticeButton b =
              NoticeButton.fromJson(Map<String, dynamic>.from(item));
          if (b.label.isNotEmpty) buttons.add(b);
        }
      }
    }
    return CatalogNotice(
      id: m['id']?.toString() ?? '',
      title: m['title']?.toString() ?? '',
      body: m['body']?.toString() ?? '',
      publishedAt: m['publishedAt']?.toString() ?? '',
      level: parseNoticeLevel(m['level']?.toString() ?? 'info'),
      pinned: m['pinned'] == true,
      minVersionCode: _asInt(m['minVersionCode']),
      maxVersionCode: _asInt(m['maxVersionCode']),
      buttons: buttons,
    );
  }

  /// 当前客户端版本是否应显示这条公告。
  bool visibleFor(int versionCode) {
    if (minVersionCode != null && versionCode < minVersionCode!) return false;
    if (maxVersionCode != null && versionCode > maxVersionCode!) return false;
    return true;
  }
}

/// 应用更新信息（`app` 字段），下载统一走 [url] 网盘外链。
class AppRelease {
  const AppRelease({
    required this.package,
    required this.versionName,
    required this.versionCode,
    required this.url,
    this.minSupportedVersionCode = 0,
    this.force = false,
    this.notes = '',
    this.publishedAt = '',
  });

  final String package;
  final String versionName;
  final int versionCode;

  /// 网盘外链（App 只跳浏览器，不直连下载 APK）。
  final String url;

  /// 低于该 versionCode 的客户端必须更新；0 表示不设下限。
  final int minSupportedVersionCode;

  /// 是否强制更新（即使高于下限也强制）。
  final bool force;

  /// Markdown 更新日志。
  final String notes;
  final String publishedAt;

  factory AppRelease.fromJson(Map<String, dynamic> m) {
    return AppRelease(
      package: m['package']?.toString() ?? '',
      versionName: m['versionName']?.toString() ?? '',
      versionCode: _asInt(m['versionCode']) ?? 0,
      url: m['url']?.toString() ?? '',
      minSupportedVersionCode: _asInt(m['minSupportedVersionCode']) ?? 0,
      force: m['force'] == true,
      notes: m['notes']?.toString() ?? '',
      publishedAt: m['publishedAt']?.toString() ?? '',
    );
  }
}

int? _asInt(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}
