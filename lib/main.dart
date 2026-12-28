import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 初始化 Flutter <-> Rust 桥（加载 libvn_core）。
  await RustLib.init();
  // ProviderScope 是 Riverpod 根容器，必须包住整个应用。
  runApp(const ProviderScope(child: VnPhoneApp()));
}
