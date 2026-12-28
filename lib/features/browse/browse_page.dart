import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/motion/m3e_hero.dart';
import '../../core/motion/m3e_spring.dart';
import '../../core/net/catalog.dart';
import '../../core/net/network_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';
import 'catalog_widgets.dart';
import 'game_cover.dart';
import 'game_detail_page.dart';

/// 资源浏览：GitHub 版本化清单（`version.json` → `catalog.<sha8>.json`）驱动的作品列表。
///
/// 卡片→详情只对封面图做精准 Hero 往返（[M3EHero] / [catalogCoverHeroTag]），
/// 不整卡 morph；卡片本身有 spring 按压预判；包体仍在网盘，详情页给外链后回 App 导入。
class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});

  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<CatalogSnapshot> catalog = ref.watch(catalogProvider);

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: SearchBar(
              hintText: '搜索作品、标签',
              elevation: const WidgetStatePropertyAll<double>(0),
              backgroundColor:
                  WidgetStatePropertyAll<Color>(cs.surfaceContainerHigh),
              leading: Icon(Icons.search, color: cs.onSurfaceVariant),
              onChanged: (String value) {
                setState(() => _query = value.trim());
              },
            ),
          ),
        ),
        ...catalog.when(
          loading: () => const <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (Object error, StackTrace _) => <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: '清单拉取失败',
                message: '$error',
                action: FilledButton.icon(
                  onPressed: () => ref.read(catalogProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
              ),
            ),
          ],
          data: (CatalogSnapshot snapshot) => _buildList(context, snapshot),
        ),
      ],
    );
  }

  List<Widget> _buildList(BuildContext context, CatalogSnapshot snapshot) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<CatalogGame> games = _filter(snapshot.catalog.games);
    if (games.isEmpty) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.inbox_outlined,
            title: _query.isEmpty ? '清单里还没有游戏' : '没有匹配「$_query」的作品',
            message: _query.isEmpty
                ? '发布端把清单推到 GitHub 后，这里会出现可下载的作品与封面。'
                : null,
          ),
        ),
      ];
    }
    return <Widget>[
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        sliver: SliverList.separated(
          itemCount: games.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
          itemBuilder: (BuildContext context, int index) =>
              _GameCard(key: ValueKey<String>(games[index].id), game: games[index]),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.xs,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          child: Text(
            '清单 v${snapshot.version.v} · ${snapshot.catalog.updated}'
            '${snapshot.version.provisional ? ' · 版本校验可能未取全' : ''}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ),
      ),
    ];
  }

  List<CatalogGame> _filter(List<CatalogGame> games) {
    if (_query.isEmpty) return games;
    final String q = _query.toLowerCase();
    return games.where((CatalogGame g) {
      if (g.title.toLowerCase().contains(q)) return true;
      if (g.id.toLowerCase().contains(q)) return true;
      return g.tags.any((String t) => t.toLowerCase().contains(q));
    }).toList(growable: false);
  }
}

class _GameCard extends ConsumerWidget {
  const _GameCard({super.key, required this.game});

  final CatalogGame game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final CatalogRepository repo = ref.watch(catalogRepositoryProvider);
    final GamePackage? pkg = game.pkg;

    return M3ESpringPress(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: '/game/${game.id}'),
          builder: (_) => GameDetailPage(game: game, repo: repo),
        ),
      ),
      borderRadius: AppRadius.xl,
      semanticLabel: '打开 ${game.title.isEmpty ? game.id : game.title} 详情',
      child: Container(
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              M3EHero(
                tag: catalogCoverHeroTag(game.id),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox(
                    width: AppSize.coverWidth,
                    height: AppSize.coverHeight,
                    child: GameCover(game: game, repo: repo),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      game.title.isEmpty ? game.id : game.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (game.tags.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: game.tags
                            .map((String tag) => GameTag(label: tag))
                            .toList(growable: false),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      pkg == null
                          ? '版本 ${game.latestVersion}'
                          : '版本 ${game.latestVersion} · ${formatBytes(pkg.size)} · ${pkg.fileCount} 个文件',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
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
