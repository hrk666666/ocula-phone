import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app/app_info.dart';
import '../../core/app/app_state_providers.dart';
import '../../core/app/app_state_store.dart';
import '../../core/app/update_check.dart';
import '../../core/app/update_controller.dart';
import '../../core/markdown/markdown_view.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/net/catalog.dart';
import '../../core/net/network_providers.dart';
import '../../core/net/notice.dart';
import '../notice/notice_actions.dart';
import '../../core/theme/app_theme.dart';

/// 更新与关于页（独立路由）：版本信息、检查更新、更新日志（Markdown）、
/// 网盘下载、忽略版本、自动检查开关与分发仓库信息。
class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key, this.autoCheck = true});

  /// 进入页面自动检查更新；测试可关掉以离线渲染。
  final bool autoCheck;

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  bool _checking = false;
  UpdateCheckResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.autoCheck) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    final UpdateCheckResult result =
        await ref.read(updateCheckProvider.notifier).run();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = result;
    });
  }

  Future<void> _skip(AppRelease release) async {
    await ref.read(appStateProvider.notifier).skipVersion(release.versionCode);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已忽略 ${release.versionName}，不再提示更新')),
    );
  }

  Future<void> _restoreSkip() async {
    await ref.read(appStateProvider.notifier).skipVersion(0);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已恢复更新提示')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AppState appState =
        ref.watch(appStateProvider).value ?? const AppState();
    final CatalogSnapshot? snapshot =
        _result?.snapshot ?? ref.watch(catalogProvider).value;
    final AppRelease? release = snapshot?.catalog.app;
    final UpdateDecision decision = decideUpdate(
      release,
      currentVersionCode: AppInfo.versionCode,
      skippedVersionCode: appState.skippedVersionCode,
    );
    final bool newerAvailable =
        release != null && release.versionCode > AppInfo.versionCode;
    final String? error = _result != null && !_result!.ok ? _result!.error : null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: cs.surface,
        surfaceTintColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            M3EHero(
              tag: settingsHeroTag('about'),
              child: Icon(Icons.system_update_alt, color: cs.onSurfaceVariant),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Text('更新与关于'),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xxl),
        children: <Widget>[
          // ---- 应用标识 ----
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.lg),
            child: Row(
              children: <Widget>[
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(
                    Icons.remove_red_eye_outlined,
                    size: 34,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '目遇',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        '版本 ${AppInfo.versionName} (${AppInfo.versionCode})',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        '目遇手环引擎 ${AppInfo.versionName} · 目遇之而成色',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ---- 更新状态卡片 ----
          Card(
            elevation: 0,
            color: cs.surfaceContainerHigh,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.lg),
              child: _buildUpdateCard(
                context,
                theme: theme,
                cs: cs,
                release: release,
                decision: decision,
                newerAvailable: newerAvailable,
                error: error,
                appState: appState,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _checking ? null : _check,
                    icon: _checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    label: Text(_checking ? '检查中…' : '检查更新'),
                  ),
                ),
              ],
            ),
          ),

          // ---- 在线设置 ----
          _Section(
            title: '在线设置',
            children: <Widget>[
              SwitchListTile(
                secondary: Icon(Icons.system_update_alt,
                    color: cs.onSurfaceVariant),
                title: const Text('自动检查更新'),
                subtitle: const Text('启动时提示新版本（下载统一走网盘外链）'),
                value: appState.autoCheckUpdate,
                onChanged: (bool value) =>
                    ref.read(appStateProvider.notifier).setAutoCheck(value),
              ),
              SwitchListTile(
                secondary:
                    Icon(Icons.campaign_outlined, color: cs.onSurfaceVariant),
                title: const Text('公告提醒'),
                subtitle: const Text('启动时弹出未读公告（已读状态保存在本机）'),
                value: appState.noticeEnabled,
                onChanged: (bool value) =>
                    ref.read(appStateProvider.notifier).setNoticeEnabled(value),
              ),
            ],
          ),

          // ---- 关于 ----
          _Section(
            title: '关于',
            children: <Widget>[
              _InfoTile(
                icon: Icons.public,
                title: '分发仓库',
                subtitle: AppInfo.catalogUrl.replaceFirst('https://', ''),
                onTap: () => openExternalUrl(AppInfo.catalogUrl, context: context),
              ),
              _InfoTile(
                icon: Icons.tag,
                title: '应用包名',
                subtitle: AppInfo.packageName,
              ),
              _InfoTile(
                icon: Icons.verified_user_outlined,
                title: '发布签名',
                subtitle:
                    'SHA-256 405c8fcd…（APK 与手环 rpk 同证书，互联校验用）',
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.lg, AppSpacing.sm, 0),
            child: Text(
              '公告、更新日志与作品清单均来自分发仓库；应用不内置游戏本体，'
              '新版本与作品包都通过网盘链接获取。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpdateCard(
    BuildContext context, {
    required ThemeData theme,
    required ColorScheme cs,
    required AppRelease? release,
    required UpdateDecision decision,
    required bool newerAvailable,
    required String? error,
    required AppState appState,
  }) {
    if (_checking && _result == null) {
      return Row(
        children: <Widget>[
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: AppSpacing.md),
          Text('正在检查更新…', style: theme.textTheme.bodyMedium),
        ],
      );
    }
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.cloud_off_outlined, color: cs.error),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '检查更新失败',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            error,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton.tonalIcon(
            onPressed: _checking ? null : _check,
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
          ),
        ],
      );
    }
    if (decision.hasUpdate) {
      final AppRelease r = decision.release!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.system_update_alt, color: cs.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '发现新版本 ${r.versionName}',
                  style: theme.textTheme.titleMedium?.copyWith(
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
          if (r.publishedAt.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              '发布于 ${r.publishedAt}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
          if (r.notes.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            MarkdownView(markdown: r.notes, compact: true),
          ],
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              FilledButton.icon(
                onPressed: r.url.isEmpty
                    ? null
                    : () => openExternalUrl(r.url, context: context),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('前往网盘下载'),
              ),
              if (!decision.mandatory)
                TextButton(
                  onPressed: () => _skip(r),
                  child: const Text('忽略此版本'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '下载：浏览器打开网盘链接保存 APK 后安装（应用不直连下载）',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    if (newerAvailable && release != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.block, color: cs.onSurfaceVariant),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '已忽略 ${release.versionName}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '不再提示这个版本；可在下方恢复。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: _restoreSkip,
            child: const Text('恢复更新提示'),
          ),
        ],
      );
    }
    return Row(
      children: <Widget>[
        Icon(Icons.check_circle_outline, color: cs.primary),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '已是最新版本',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _lastCheckText(appState, _result),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _lastCheckText(AppState appState, UpdateCheckResult? result) {
    final DateTime? at = result?.checkedAt ?? appState.lastCheckAt;
    if (at == null) return '尚未检查过';
    final DateTime t = at.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '上次检查：${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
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
      padding: const EdgeInsets.fromLTRB(0, AppSpacing.lg, 0, AppSpacing.xs),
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

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, color: cs.onSurfaceVariant),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: onTap != null
          ? Icon(Icons.open_in_new, size: 18, color: cs.onSurfaceVariant)
          : null,
      onTap: onTap,
    );
  }
}
