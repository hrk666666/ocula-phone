import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../core/band/game_transfer.dart';
import '../../core/widgets/empty_state.dart';
import 'transfer_controller.dart';
import '../../core/theme/app_theme.dart';

/// 传输管理：连接状态、传输队列、实时进度/速度、续传状态。
///
/// 链路：`PlatformBandLink`（MethodChannel `hrk/vn-band`）→ `GameTransfer`
/// 状态机（`__hs__` 握手 + `file_chunk` 8KB 分片 + 断线重连续传）→ 本页。
class TransferPage extends ConsumerWidget {
  const TransferPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GameTransferState state = ref.watch(transferControllerProvider);
    final TransferController controller = ref.read(transferControllerProvider.notifier);

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.sm),
            child: _ConnectionCard(state: state, controller: controller),
          ),
        ),
        if (state.error != null && !state.busy)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
              child: _ErrorCard(message: state.error!),
            ),
          ),
        if (state.busy || state.phase == GameTransferPhase.finished)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
              child: _TaskCard(state: state, controller: controller),
            ),
          )
        else
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.swap_vert_outlined,
              title: '暂无传输任务',
              message: '在游戏库选择「传输到手环」后，会在这里显示分片进度与断点续传状态。',
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
      ],
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.state, required this.controller});

  final GameTransferState state;
  final TransferController controller;

  String get _title {
    switch (state.phase) {
      case GameTransferPhase.idle:
        return '手环未连接';
      case GameTransferPhase.connecting:
        return '正在查找手环…';
      case GameTransferPhase.handshaking:
        return '正在握手…';
      case GameTransferPhase.ready:
        return state.device?.name ?? '手环已连接';
      case GameTransferPhase.sending:
        return state.device?.name ?? '手环已连接';
      case GameTransferPhase.finished:
        return state.device?.name ?? '手环已连接';
      case GameTransferPhase.failed:
        return state.device?.name ?? '连接失败';
    }
  }

  String get _subtitle {
    switch (state.phase) {
      case GameTransferPhase.idle:
        return '通过小米运动健康与手环建立连接';
      case GameTransferPhase.connecting:
      case GameTransferPhase.handshaking:
        return state.label;
      case GameTransferPhase.ready:
        return state.bandVersion == null
            ? '已连接，可开始传输'
            : '已连接 · 手环协议版本 ${state.bandVersion}';
      case GameTransferPhase.sending:
        return '传输中：${state.gameTitle}';
      case GameTransferPhase.finished:
        return '上次传输完成：${state.gameTitle}';
      case GameTransferPhase.failed:
        return state.error ?? '连接失败';
    }
  }

  IconData get _icon {
    switch (state.phase) {
      case GameTransferPhase.idle:
        return Icons.link_off;
      case GameTransferPhase.connecting:
      case GameTransferPhase.handshaking:
        return Icons.sync;
      case GameTransferPhase.ready:
      case GameTransferPhase.sending:
      case GameTransferPhase.finished:
        return Icons.watch_outlined;
      case GameTransferPhase.failed:
        return Icons.error_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool connected = state.connected;
    return Card(
      elevation: 0,
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.md, AppSpacing.md),
        child: Row(
          children: <Widget>[
            Icon(_icon, color: cs.onSurfaceVariant),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(_title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _subtitle,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (connected)
              M3EButton(
                onPressed: state.busy ? null : controller.disconnect,
                icon: const Icon(Icons.link_off),
                label: const Text('断开'),
              )
            else
              M3EButton(
                onPressed: state.busy ? null : controller.connect,
                icon: const Icon(Icons.link),
                label: const Text('连接'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.state, required this.controller});

  final GameTransferState state;
  final TransferController controller;

  String _bytes(int value) {
    if (value < 1024) return '$value B';
    if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KB';
    return '${(value / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool sending = state.phase == GameTransferPhase.sending ||
        state.phase == GameTransferPhase.connecting ||
        state.phase == GameTransferPhase.handshaking;
    final double fraction = state.fraction.clamp(0.0, 1.0);

    return Card(
      elevation: 0,
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    state.gameTitle.isEmpty ? '传输任务' : state.gameTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (sending)
                  TextButton(
                    onPressed: controller.cancel,
                    child: const Text('取消'),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              state.label.isEmpty ? '准备中…' : state.label,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: AppSpacing.md),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                Text(
                  '${(fraction * 100).toStringAsFixed(0)}%',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(width: AppSpacing.md),
                Text(
                  '${state.sentFiles}/${state.totalFiles} 个文件',
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                const Spacer(),
                if (state.speed.isNotEmpty)
                  Text(
                    state.speed,
                    style: Theme.of(context)
                        .textTheme
                        .labelMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
            if (state.totalBytes > 0) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${_bytes(state.sentBytes)} / ${_bytes(state.totalBytes)}',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
            if (state.retries > 0) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                '已自动重连续传 ${state.retries} 次',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: cs.tertiary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: cs.errorContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: Icon(Icons.error_outline, color: cs.onErrorContainer),
        title: Text(
          '传输失败',
          style: TextStyle(color: cs.onErrorContainer),
        ),
        subtitle: Text(
          message,
          style: TextStyle(color: cs.onErrorContainer),
        ),
      ),
    );
  }
}
