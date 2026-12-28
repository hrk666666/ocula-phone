import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';
import 'package:vn_phone/core/motion/m3e_predictive_back.dart';
import 'package:vn_phone/core/motion/m3e_spring.dart';
import 'package:vn_phone/core/motion/m3e_transitions.dart';

/// 「从哪来回哪去」对称性自检：
/// 对每条可反向路径走「正向 → 中途反向 → 取消 → 再正向」，
/// 断言路径对称、速度继承、无跳变。
void main() {
  test('条1 Hero 对称曲线：flipped 与曲线自身逐点相等（严格逆路径）', () {
    final Curve curve = M3ESpringMotion.heroSymmetricCurve;
    final Curve flipped = curve.flipped;
    for (int i = 0; i <= 20; i++) {
      final double t = i / 20;
      expect(flipped.transform(t), closeTo(curve.transform(t), 1e-6));
    }
    // 对称曲线满足 f(1-t) = 1 - f(t)。
    for (int i = 0; i <= 10; i++) {
      final double t = i / 10;
      expect(curve.transform(1 - t), closeTo(1 - curve.transform(t), 1e-6));
    }
  });

  test('条4 预测式返回取消回弹与 M3E spatial 弹簧同参数', () {
    expect(
      M3EPredictiveBackPageTransitionsBuilder.cancelSpring,
      M3ESpringMotion.spatialDefault,
    );
    expect(
      M3EPredictiveBackPageTransitionsBuilder.cancelSpring.damping,
      lessThan(1.0), // 允许过冲，不用 damping=1.0 压平
    );
    expect(
      kM3ePageTransitionsTheme.builders[TargetPlatform.android],
      isA<M3EPredictiveBackPageTransitionsBuilder>(),
    );
  });

  testWidgets('条3 spring retarget：中途反向继承当前值与当前速度，无归零跳变',
      (tester) async {
    final GlobalKey<_ControllerProbeState> key = GlobalKey<_ControllerProbeState>();
    await tester.pumpWidget(MaterialApp(home: _ControllerProbe(key: key)));
    await tester.pump();
    final MotionController<double> controller = key.currentState!.controller;

    // 正向：1.0 → 0.96（按压挤压）
    controller.animateTo(0.96);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final double midValue = controller.value;
    final double midVelocity = controller.velocity;
    expect(midValue, lessThan(1.0));
    expect(midValue, greaterThan(0.96));

    // 中途反向：以当前值 + 当前速度重新瞄准 1.0，不 reverse() 倒放。
    controller.animateTo(1.0);
    expect(controller.value, closeTo(midValue, 1e-6)); // 值连续
    expect(controller.velocity, closeTo(midVelocity, 1e-6)); // 速度继承
    // 速度继承意味着反向初期仍带原惯性，不保证单调回升；
    // 值连续 + 最终收敛到新目标 1.0 即为 retarget。
    await tester.pump(const Duration(milliseconds: 30));
    expect(controller.value, lessThan(1.0));
    await tester.pumpAndSettle();
    expect(controller.value, closeTo(1.0, 1e-3));

    // 取消后再正向：同样从当前值 + 当前速度 retarget。
    controller.animateTo(0.96);
    expect(controller.value, closeTo(1.0, 1e-6));
    await tester.pumpAndSettle();
    expect(controller.value, closeTo(0.96, 1e-3));
  });

  testWidgets('条3 组件级按压：正向→中途取消弹簧回弹→再正向，缩放连续无跳变',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: M3ESpringPress(
            onTap: () {},
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );

    double scale() => tester.widget<Transform>(
          find.descendant(
            of: find.byType(M3ESpringPress),
            matching: find.byType(Transform),
          ).first,
        ).transform.entry(0, 0);
    expect(scale(), closeTo(1.0, 1e-6));

    final TestGesture gesture =
        await tester.startGesture(tester.getCenter(find.byType(M3ESpringPress)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final double pressedScale = scale();
    expect(pressedScale, lessThan(1.0));

    // 中途取消：当前缩放不被瞬间重置，随后由 spatial 弹簧回弹到 1.0。
    await gesture.cancel();
    await tester.pump();
    expect(scale(), closeTo(pressedScale, 0.02));
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1.0, 1e-3));

    // 再正向：仍能正常按压。
    final TestGesture again =
        await tester.startGesture(tester.getCenter(find.byType(M3ESpringPress)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(scale(), lessThan(1.0));
    await again.up();
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1.0, 1e-3));
  });

  testWidgets('条2 Container Transform 往返：打开详情→逆 morph 收回→可再次正向打开',
      (tester) async {
    bool closedCalled = false;
    void Function()? closeDetail;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OpenContainer<void>(
            tappable: false,
            transitionDuration: const Duration(milliseconds: 400),
            onClosed: (_) => closedCalled = true,
            closedBuilder: (BuildContext context, void Function() open) => SizedBox(
              width: 200,
              height: 80,
              child: TextButton(onPressed: open, child: const Text('卡片')),
            ),
            openBuilder: (BuildContext context, void Function() close) {
              closeDetail = close;
              return const Scaffold(body: Center(child: Text('详情')));
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('卡片'));
    await tester.pumpAndSettle();
    expect(find.text('详情'), findsOneWidget);

    closeDetail!();
    await tester.pumpAndSettle();
    expect(closedCalled, isTrue); // 逆 morph 完成并收回 source

    // 返回后 source 仍可再次正向打开（往返对称、无状态残留）。
    await tester.tap(find.text('卡片'));
    await tester.pumpAndSettle();
    expect(find.text('详情'), findsOneWidget);
  });

  testWidgets('条4 预测式返回：手势→取消弹簧回弹→再正向→提交无缝衔接',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(pageTransitionsTheme: kM3ePageTransitionsTheme),
      home: const _BackHome(),
    ));
    await tester.tap(find.text('进入'));
    await tester.pumpAndSettle();
    expect(find.text('二级页'), findsOneWidget);

    Future<void> send(String method, [Map<String, Object?>? args]) async {
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
      await tester.pump();
    }

    Map<String, Object?> evt(double progress) => <String, Object?>{
          'progress': progress,
          'touchOffset': <Object?>[20.0, 300.0],
          'swipeEdge': 0,
        };

    // 正向跟手：progress 0.1 → 0.6，页面跟手缩放 (<1)。
    await send('startBackGesture', evt(0.1));
    await send('updateBackGestureProgress', evt(0.6));
    final double? gestureScale = _gestureScale(tester);
    expect(gestureScale, isNotNull);
    expect(gestureScale, lessThan(1.0));

    // 取消：spring 回弹，不 pop，最终恢复原尺寸。
    await send('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('二级页'), findsOneWidget);
    expect(_gestureScale(tester), isNull);

    // 再正向并提交：从手指当前进度无缝衔接，pop 回首页。
    await send('startBackGesture', evt(0.1));
    await send('updateBackGestureProgress', evt(0.85));
    await send('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('进入'), findsOneWidget);
    expect(find.text('二级页'), findsNothing);
  });
}

/// 取手势表面 Transform.scale 的 x 轴缩放（合法范围 0.85~1.05）；
/// 非手势阶段返回 null，排除树中其它用途的 Transform。
double? _gestureScale(WidgetTester tester) {
  final List<Element> hits = find.byWidgetPredicate((Widget w) {
    if (w is! Transform) return false;
    final double s = w.transform.entry(0, 0);
    return s > 0.85 && s < 1.05 && s != 1.0;
  }).evaluate().toList();
  if (hits.isEmpty) return null;
  return (hits.first.widget as Transform).transform.entry(0, 0);
}

class _BackHome extends StatelessWidget {
  const _BackHome();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(builder: (_) => const _BackDetail()),
            ),
            child: const Text('进入'),
          ),
        ),
      );
}

class _BackDetail extends StatelessWidget {
  const _BackDetail();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('二级页')));
}

class _ControllerProbe extends StatefulWidget {
  const _ControllerProbe({super.key});

  @override
  State<_ControllerProbe> createState() => _ControllerProbeState();
}

class _ControllerProbeState extends State<_ControllerProbe>
    with SingleTickerProviderStateMixin {
  late final MotionController<double> controller = MotionController<double>(
    motion: SpringMotion(M3ESpringMotion.spatialPress.toDescription()),
    vsync: this,
    initialValue: 1.0,
    converter: const SingleMotionConverter(),
    velocityTracking: const VelocityTracking.on(),
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) => const SizedBox.shrink(),
      );
}
