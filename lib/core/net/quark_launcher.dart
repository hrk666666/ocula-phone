import 'package:url_launcher/url_launcher.dart';

/// 夸克系 App 的唤起方式（抓 `pan.quark.cn` 分享页 H5 的 JSSDK 还原）。
///
/// 分享页在手机浏览器里「用什么打开 → 左上角夸克网盘图标 + 下拉切换」，
/// 底层是 UC/夸克系的 `generateUCLink`：
///   `<scheme>://www.uc.cn/<appkey>?src_ch=<ch>&action=<action>&url=<encoded landingPage>`
/// 其中：
///   - 夸克网盘独立 App（`com.quark.clouddrive`）→ scheme `qkcloudlink`，
///     Android appkey `d28241335bda4522a538cc12052f89dd`
///   - 夸克 App（`com.quark.browser`）→ scheme `qklink`，
///     Android appkey `b20b84fd735a8dd3f7541129bacc4e9a`
/// `action=open_url` 让目标 App 直接打开 `url` 指向的分享页（landingPage）。
/// 未被宿主拦截时，Chrome 会把 `qkcloudlink://` 转成
/// `intent://...#Intent;scheme=qkcloudlink;package=com.quark.clouddrive;end`。
///
/// 这里从 App 内部直接按 scheme 唤起，跳过浏览器网址跳转；两个客户端都未安装
/// 时回退到系统浏览器打开原始 `https://pan.quark.cn/s/...` 分享页。
enum QuarkLaunchTarget { cloudDrive, quarkBrowser, browser }

class QuarkLaunchResult {
  const QuarkLaunchResult({required this.target, required this.ok});

  final QuarkLaunchTarget target;
  final bool ok;
}

/// 把 `https://pan.quark.cn/s/xxx` 包装成指定夸克客户端的 deep link。
Uri buildQuarkDeepLink(
  String shareUrl, {
  required QuarkLaunchTarget target,
}) {
  const String kCloudDriveAppKey = 'd28241335bda4522a538cc12052f89dd';
  const String kQuarkAppKey = 'b20b84fd735a8dd3f7541129bacc4e9a';
  final String encoded = Uri.encodeComponent(shareUrl);
  final String scheme = target == QuarkLaunchTarget.cloudDrive
      ? 'qkcloudlink'
      : 'qklink';
  final String appKey = target == QuarkLaunchTarget.cloudDrive
      ? kCloudDriveAppKey
      : kQuarkAppKey;
  return Uri.parse(
    '$scheme://www.uc.cn/$appKey?src_ch=ocula'
    '&action=open_url&url=$encoded',
  );
}

/// 优先唤起夸克网盘独立 App，其次夸克 App，都不可用则回退浏览器。
///
/// 只在 [shareUrl] 是 `pan.quark.cn` 分享链接时走 deep link；其它链接
/// （如官网、GitHub）保持普通浏览器打开，避免误拼。
Future<QuarkLaunchResult> launchQuarkShare(String shareUrl) async {
  final Uri? parsed = Uri.tryParse(shareUrl);
  if (parsed == null ||
      !(parsed.host == 'pan.quark.cn' || parsed.host.endsWith('.quark.cn'))) {
    final bool ok = await _launchWeb(parsed);
    return QuarkLaunchResult(target: QuarkLaunchTarget.browser, ok: ok);
  }

  for (final QuarkLaunchTarget target in <QuarkLaunchTarget>[
    QuarkLaunchTarget.cloudDrive,
    QuarkLaunchTarget.quarkBrowser,
  ]) {
    final Uri deepLink = buildQuarkDeepLink(shareUrl, target: target);
    try {
      if (await canLaunchUrl(deepLink)) {
        final bool ok = await launchUrl(
          deepLink,
          mode: LaunchMode.externalApplication,
        );
        if (ok) return QuarkLaunchResult(target: target, ok: true);
      }
    } catch (_) {
      // 未安装 / 系统拒绝唤起，继续尝试下一个客户端
    }
  }

  final bool ok = await _launchWeb(parsed);
  return QuarkLaunchResult(target: QuarkLaunchTarget.browser, ok: ok);
}

Future<bool> _launchWeb(Uri? uri) async {
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// 把 `261228` 还原成 `26.12.28` 展示文案。
String formatVersionCode(int code) {
  final String s = code.toString();
  if (s.length == 6) {
    return '${int.parse(s.substring(0, 2))}.${int.parse(s.substring(2, 4))}.${int.parse(s.substring(4, 6))}';
  }
  return s;
}

/// 版本说明里的兼容性提示文案（与更新日志 `app.notes` 保持一致）。
String compatibilityNotice(int minClientVersionCode) {
  final String ver = formatVersionCode(minClientVersionCode);
  return '这个更新与旧版不兼容：游戏包后缀已从 .vpkg 统一为 .zip，'
      '并写入最低版本要求 $ver（$minClientVersionCode）。'
      '旧版既识别不了新后缀、也过不了最低版本校验，无法导入新包；'
      '已安装的旧版配旧包仍可正常继续使用，但要玩新包请先更新手机端。';
}
