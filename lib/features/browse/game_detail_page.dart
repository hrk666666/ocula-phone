import 'package:material_ui/material_ui.dart';

import 'package:material_3_expressive/material_3_expressive.dart';

import '../../core/app/app_info.dart';
import '../../core/motion/m3e_hero.dart';
import '../../core/net/catalog.dart';
import '../../core/net/quark_launcher.dart';
import '../../core/net/game_meta.dart';
import '../../core/theme/app_theme.dart';
import '../about/about_page.dart';
import 'catalog_widgets.dart';
import 'game_cover.dart';

/// 作品详情页（列表卡片 → 详情）。
///
/// 由 [OpenContainer] 的 Container Transform 展开，返回时连续收回卡片；
/// 主 CTA 走 spring 按压预判。作品简介/角色等来自 `metaUrl`（内容寻址 JSON），
/// 加载失败不影响其它信息。
class GameDetailPage extends StatefulWidget {
  const GameDetailPage({super.key, required this.game, required this.repo});

  final CatalogGame game;
  final CatalogRepository repo;

  @override
  State<GameDetailPage> createState() => _GameDetailPageState();
}

class _GameDetailPageState extends State<GameDetailPage> {
  late final Future<GameMeta?> _meta = widget.repo.fetchMeta(widget.game);

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final CatalogGame game = widget.game;
    final GamePackage? pkg = game.pkg;
    final String title = game.title.isEmpty ? game.id : game.title;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: cs.surface,
        surfaceTintColor: cs.surface.withValues(alpha: 0),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        children: <Widget>[
          Center(
            child: M3EHero(
              tag: catalogCoverHeroTag(game.id),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.xl),
                child: SizedBox(
                  width: AppSize.detailCoverWidth,
                  height: AppSize.detailCoverHeight,
                  child: GameCover(game: game, repo: widget.repo),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            game.id,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          if (game.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: game.tags
                  .map((String tag) => GameTag(label: tag))
                  .toList(growable: false),
            ),
          ],
          FutureBuilder<GameMeta?>(
            future: _meta,
            builder: (BuildContext context, AsyncSnapshot<GameMeta?> snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Center(
                    child: SizedBox(
                      width: AppSize.icon,
                      height: AppSize.icon,
                      child: CircularProgressIndicator(),
                    ),
                  ),
                );
              }
              // 简介为可选增强信息，拉取失败静默降级，不阻断包体信息与下载。
              final GameMeta? meta = snap.data;
              if (meta == null) return const SizedBox.shrink();
              return _MetaSection(meta: meta);
            },
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            '包体信息',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          _DetailRow(label: '最新版本', value: game.latestVersion),
          if (pkg != null) ...<Widget>[
            _DetailRow(label: '包体大小', value: formatBytes(pkg.size)),
            _DetailRow(label: '文件数', value: '${pkg.fileCount}'),
            _DetailRow(label: '加密', value: pkg.encryption),
            _DetailRow(label: '密钥编号', value: pkg.keyId),
          ],
          if (game.minEngine.isNotEmpty)
            _DetailRow(label: '最低引擎', value: game.minEngine),
          if (game.minClientVersionCode > AppInfo.versionCode)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                '这个游戏包需要更高版本的目遇（最低 ${formatVersionCode(game.minClientVersionCode)}），'
                '请先更新手机端再下载导入。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.error,
                    ),
              ),
            ),
          const SizedBox(height: AppSpacing.xl),
          M3EButton.icon(
            onPressed: game.packageUrl.isEmpty
                ? null
                : () => _confirmAndOpen(context, game),
            enabled: game.packageUrl.isNotEmpty,
            size: M3EButtonSize.md,
            icon: const Icon(Icons.open_in_new),
            label: const Text('打开网盘下载'),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '为防止 DMCA，游戏包只通过网盘分发、不放开源仓库。下载 .zip 后不要解压，直接回「游戏库」导入会自动解密。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

/// 作品详情区（来自 `meta.<hash8>.json`）：副标题 / 开发 / 年份 / 简介 / 角色 / 统计。
class _MetaSection extends StatelessWidget {
  const _MetaSection({required this.meta});

  final GameMeta meta;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<String> facts = <String>[
      if (meta.developer.isNotEmpty) meta.developer,
      if (meta.year != null) '${meta.year}',
      if (meta.scenarios > 0) '${meta.scenarios} 个场景',
      if (meta.files > 0) '${meta.files} 个文件',
      if (meta.sizeBytes > 0) formatBytes(meta.sizeBytes),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (meta.subtitle.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          Text(
            meta.subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ],
        if (facts.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Text(
            facts.join(' · '),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ],
        if (meta.description.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          Text(
            meta.description,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
          ),
        ],
        if (meta.characters.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Text('角色', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: meta.characters
                .map((String c) => GameTag(label: c))
                .toList(growable: false),
          ),
        ],
        if (meta.license.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Text(
            meta.license,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ],
      ],
    );
  }
}

/// 跳转网盘下载前的确认弹窗：把「不要解压 / DMCA」放在用户真正要离开的时刻，
/// 避免下载完再问怎么解压。确认后走 [launchQuarkShare] 直接唤起网盘客户端。
Future<void> _confirmAndOpen(BuildContext context, CatalogGame game) async {
  // 源数据提前校验：清单里写明的最低手机端版本不够时，直接提示更新，
  // 不让用户下载一个自己导入不了的包。
  if (game.minClientVersionCode > AppInfo.versionCode) {
    if (!context.mounted) return;
    final bool? goUpdate = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('需要先更新手机端'),
        content: Text(
          '「${game.title}」的游戏包需要目遇 ${formatVersionCode(game.minClientVersionCode)} '
          '及以上版本，当前是 ${AppInfo.versionName}。\n\n'
          '请先到「设置 → 关于 → 检查更新」更新手机端，再回来下载导入。\n'
          '为防止 DMCA，游戏包只通过网盘分发，不要解压压缩包。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('去检查更新'),
          ),
        ],
      ),
    );
    if (goUpdate == true && context.mounted) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const AboutPage(),
        ),
      );
    }
    return;
  }
  final ThemeData theme = Theme.of(context);
  final ColorScheme cs = theme.colorScheme;
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxl,
      ),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.lg,
          ),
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
                    child: Icon(Icons.download_outlined, size: 18, color: cs.primary),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Text('下载游戏包', style: theme.textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '为防止 DMCA，游戏包只通过夸克网盘分发、不放开源仓库。',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '下载后不要解压这个 .zip 压缩包，直接回「游戏库」点击导入，会自动解密并解包。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('前往夸克网盘'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  await _openPackageUrl(context, game.packageUrl);
}

Future<void> _openPackageUrl(BuildContext context, String url) async {
  final QuarkLaunchResult result = await launchQuarkShare(url);
  if (!result.ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('无法打开夸克网盘，请确认已安装夸克或夸克网盘 App')),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: AppSize.detailLabelWidth,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
