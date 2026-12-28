import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app/app_info.dart';
import '../../core/app/app_state_providers.dart';
import '../../core/app/app_state_store.dart';
import '../../core/app/update_check.dart';
import '../../core/net/catalog.dart';
import '../../core/net/network_providers.dart';
import '../../core/net/notice.dart';
import '../about/update_dialog.dart';
import '../notice/notice_actions.dart';
import '../notice/notice_dialog.dart';

/// 启动闸门：等清单到达后静默检查公告与更新，按需弹窗。
///
/// 优先级：强制更新 > 未读公告（每次启动最多弹一条）> 非强制更新。
/// 清单里没有 `notices`/`app` 时（老清单或测试数据）什么都不做。
class StartupGate extends ConsumerStatefulWidget {
  const StartupGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends ConsumerState<StartupGate> {
  Timer? _timer;
  bool _scheduled = false;
  bool _handled = false;
  bool _bootstrapped = false;

  @override
  void initState() {
    super.initState();
    // 首帧后恢复节点偏好（固定节点 / 自动选优 / 自动拉节点池），不阻塞 UI。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bootstrapped) return;
      _bootstrapped = true;
      unawaited(ref.read(mirrorStatusProvider.notifier).bootstrap());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule(CatalogSnapshot snapshot) {
    if (_scheduled || _handled) return;
    final Catalog catalog = snapshot.catalog;
    if (catalog.notices.isEmpty && catalog.app == null) return;
    _scheduled = true;
    // 延后到首页首帧稳定再弹，避免和首屏动画抢注意力
    _timer = Timer(const Duration(milliseconds: 700), () {
      _scheduled = false;
      _run(snapshot);
    });
  }

  Future<void> _run(CatalogSnapshot snapshot) async {
    if (_handled || !mounted) return;
    _handled = true;
    final AppState appState;
    try {
      appState = await ref.read(appStateProvider.future);
    } catch (_) {
      // 本地状态不可读（首次运行前异常/测试环境）：静默跳过，不影响使用
      return;
    }
    if (!mounted) return;

    final Catalog catalog = snapshot.catalog;
    final UpdateDecision decision = decideUpdate(
      catalog.app,
      currentVersionCode: AppInfo.versionCode,
      skippedVersionCode: appState.skippedVersionCode,
    );

    // 1) 强制更新：拦在门口，公告都不弹
    if (decision.hasUpdate && decision.mandatory && appState.autoCheckUpdate) {
      await showUpdateDialog(
        context,
        ref,
        release: decision.release!,
        mandatory: true,
      );
      return;
    }

    // 2) 未读公告：每次启动最多弹一条
    if (appState.noticeEnabled) {
      final List<CatalogNotice> pending = pendingNotices(
        catalog.notices,
        appState,
        versionCode: AppInfo.versionCode,
      );
      if (pending.isNotEmpty && mounted) {
        final CatalogNotice notice = pending.first;
        final NoticeActionResult? result =
            await showNoticeDialog(context, ref, notice);
        if (result == null) {
          // 返回键/点遮罩关闭：按已读处理，避免下次启动反复弹同一条
          await ref.read(appStateProvider.notifier).markRead(notice.id);
        } else if (mounted) {
          applyNoticeResult(context, ref, result, popCurrent: false);
        }
        if (!mounted) return;
      }
    }

    // 3) 非强制更新
    if (decision.hasUpdate && appState.autoCheckUpdate && mounted) {
      await showUpdateDialog(
        context,
        ref,
        release: decision.release!,
        mandatory: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<CatalogSnapshot> snapshot = ref.watch(catalogProvider);
    if (snapshot is AsyncData<CatalogSnapshot>) {
      // build 里不能弹窗：交给 postFrame + Timer 延后
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _schedule(snapshot.value);
      });
    }
    return widget.child;
  }
}
