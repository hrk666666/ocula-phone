import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';
import 'package:vn_phone/core/motion/m3e_spring.dart';

void main() {
  test('M3E 弹簧物理：spatial 带过冲，effects 临界阻尼无过冲', () {
    // spatial 用 expressive 弹簧（damping < 1），驱动位置/尺寸/圆角/缩放。
    expect(M3ESpringMotion.spatialDefault.stiffness, 380);
    expect(M3ESpringMotion.spatialDefault.damping, 0.8);
    expect(M3ESpringMotion.spatialPress.stiffness, 380);
    expect(M3ESpringMotion.spatialPress.damping, 0.55);
    expect(M3ESpringMotion.spatialDefault.damping, lessThan(1.0));

    // effects 用 standard effects 弹簧（damping = 1.0），驱动颜色/透明度。
    expect(M3ESpringMotion.effectsFast.stiffness, 3800);
    expect(M3ESpringMotion.effectsFast.damping, 1.0);
    expect(M3ESpringMotion.effectsDefault.damping, 1.0);

    // 两套弹簧不得混用：刚度与阻尼均不同。
    expect(M3ESpringMotion.spatialDefault, isNot(M3ESpringMotion.effectsFast));
    expect(
      M3ESpringMotion.motion(M3ESpringMotion.spatialDefault),
      isA<SpringMotion>(),
    );
    expect(
      M3ESpringMotion.motion(M3ESpringMotion.effectsFast),
      isA<SpringMotion>(),
    );
  });

  testWidgets('reduceMotion 开启时弹簧直接跳到目标值，不跑物理动画',
      (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: M3ESpringSpatial(
            value: 0.96,
            builder: (BuildContext context, double value, Widget? child) =>
                Text('scale=${value.toStringAsFixed(2)}'),
          ),
        ),
      ),
    );
    expect(find.text('scale=0.96'), findsOneWidget);
  });
}
