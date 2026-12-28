import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/motion/m3e_hero.dart';
import '../../core/net/mirror_pool.dart';
import '../../core/net/network_providers.dart';
import '../../core/theme/app_theme.dart';

/// 网络与节点（独立路由）：镜像节点管理、固定/自动切换、自动拉池与测速
/// 开关、强制刷新清单穿透 CDN、来源声明。
///
/// 手动管理与自动策略并存：
/// - 固定模式下只走用户选中的节点；
/// - 自动模式下按 [autoSelectFastest] 决定并发测速选优或按内置顺序。
class NetworkPage extends ConsumerStatefulWidget {
  const NetworkPage({super.key});

  @override
  ConsumerState<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends ConsumerState<NetworkPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(mirrorStatusProvider.notifier).bootstrap();
    });
  }

  Future<void> _pin(String? id) async {
    await ref.read(mirrorStatusProvider.notifier).pinNode(id);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final MirrorStatus status = ref.watch(mirrorStatusProvider);
    final MirrorPool pool = ref.watch(mirrorPoolProvider);
    final List<MirrorNode> nodes = pool.nodes;

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            backgroundColor: cs.surface,
            surfaceTintColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
            pinned: true,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                M3EHero(
                  tag: settingsHeroTag('network'),
                  child: Icon(Icons.hub_outlined, color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('网络与节点',
                    style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
            actions: <Widget>[
              IconButton(
                tooltip: '强制刷新清单',
                icon: status.catalogBusy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                onPressed: status.catalogBusy
                    ? null
                    : () =>
                        ref.read(mirrorStatusProvider.notifier).refreshCatalog(),
              ),
            ],
          ),
          SliverList.list(children: <Widget>[
            if (status.catalogRefreshedAt != null)
              _InfoBanner(
                icon: Icons.check_circle_outline,
                text: '清单已刷新 · ${_time(status.catalogRefreshedAt)}',
                color: cs.primary,
              ),
            if (status.catalogError != null)
              _InfoBanner(
                icon: Icons.error_outline,
                text: '清单刷新失败：${status.catalogError}',
                color: cs.error,
              ),

            // 节点策略：自动 / 固定
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('节点策略',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.md),
                  M3ESegmentedButton<String>(
                    segments: const <M3ESegment<String>>[
                      M3ESegment(value: 'auto', label: '自动选优'),
                      M3ESegment(value: 'fixed', label: '手动固定'),
                    ],
                    selected: <String>{
                      status.pinnedNodeId == null ? 'auto' : 'fixed',
                    },
                    onSelectionChanged: (Set<String> picked) {
                      if (picked.contains('auto')) {
                        _pin(null);
                      } else if (status.pinnedNodeId == null &&
                          nodes.isNotEmpty) {
                        // 从自动切到固定：默认固定当前最快/第一个节点。
                        _pin(status.bestNodeId ?? nodes.first.id);
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    status.pinnedNodeId == null
                        ? '自动：并发探测节点，选最快且可用的一个。'
                        : '固定：始终只走选中的节点，不做测速切换。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),

            // 自动策略开关
            _Card(
              child: Column(
                children: <Widget>[
                  ListTile(
                    leading: const Icon(Icons.speed_outlined),
                    title: const Text('自动测速选最快'),
                    subtitle: const Text('关闭后按内置顺序取第一个可用节点'),
                    trailing: M3ESwitch(
                      value: status.autoSelectFastest,
                      onChanged: status.pinnedNodeId != null
                          ? null
                          : (bool v) => ref
                              .read(mirrorStatusProvider.notifier)
                              .setAutoSelectFastest(v),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.cloud_download_outlined),
                    title: const Text('自动拉取节点池'),
                    subtitle: const Text('启动与进入设置时刷新 MirrorHub 节点'),
                    trailing: M3ESwitch(
                      value: status.autoRefreshNodes,
                      onChanged: (bool v) => ref
                          .read(mirrorStatusProvider.notifier)
                          .setAutoRefreshNodes(v),
                    ),
                  ),
                ],
              ),
            ),

            // 节点列表
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('可用节点（${nodes.length}）',
                      style: Theme.of(context).textTheme.titleMedium),
                  TextButton.icon(
                    onPressed: status.busy
                        ? null
                        : () => ref
                            .read(mirrorStatusProvider.notifier)
                            .refreshNodes(),
                    icon: status.busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh, size: 18),
                    label: const Text('刷新节点池'),
                  ),
                ],
              ),
            ),
            ...nodes.map((MirrorNode node) => _NodeTile(
                  node: node,
                  pinned: status.pinnedNodeId == node.id,
                  best: status.bestNodeId == node.id,
                  autoMode: status.pinnedNodeId == null,
                  onPin: () => _pin(node.id),
                )),

            const SizedBox(height: AppSpacing.sm),
            _Attribution(text: pool.attributionText, url: pool.attributionUrl),
            const SizedBox(height: AppSpacing.xl),
          ]),
        ],
      ),
    );
  }

  String _time(DateTime? t) {
    if (t == null) return '';
    final DateTime local = t.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')}';
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
      child: M3ECard(
        variant: M3ECardVariant.filled,
        expanded: true,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: child,
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _NodeTile extends StatelessWidget {
  const _NodeTile({
    required this.node,
    required this.pinned,
    required this.best,
    required this.autoMode,
    required this.onPin,
  });

  final MirrorNode node;
  final bool pinned;
  final bool best;
  final bool autoMode;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String latency = node.latencyMs != null ? '${node.latencyMs} ms' : '延迟未知';
    final List<String> tags = <String>[
      if (node.source == 'mirrorhub') 'MirrorHub',
      if (best) '最快',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
      child: M3ECard(
        variant: pinned ? M3ECardVariant.filled : M3ECardVariant.outlined,
        expanded: true,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        onPressed: onPin,
        child: Row(
          children: <Widget>[
            Icon(
              pinned
                  ? Icons.push_pin
                  : (autoMode && best ? Icons.bolt : Icons.dns_outlined),
              color: pinned ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(node.name,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge),
                      ),
                      if (tags.isNotEmpty) ...<Widget>[
                        const SizedBox(width: AppSpacing.sm),
                        ...tags.map((String t) => Padding(
                              padding: const EdgeInsets.only(left: AppSpacing.xs),
                              child: Chip(
                                label: Text(t),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ),
                            )),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${node.url} · $latency',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            Icon(
              pinned ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: pinned ? cs.primary : cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution({required this.text, required this.url});

  final String text;
  final String url;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant)),
          ),
          TextButton(
            onPressed: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            child: const Text('查看'),
          ),
        ],
      ),
    );
  }
}
