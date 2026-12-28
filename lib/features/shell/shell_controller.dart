import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 底部导航当前选中项。用 Riverpod 3 的 `Notifier`（非 legacy 的 StateProvider）。
class ShellTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) {
    if (index == state) return;
    state = index;
  }
}

final shellTabProvider = NotifierProvider<ShellTabNotifier, int>(
  ShellTabNotifier.new,
);
