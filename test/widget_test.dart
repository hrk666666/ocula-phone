import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/app.dart';

void main() {
  testWidgets('应用启动后显示四个导航目的地', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: VnPhoneApp()));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('游戏库'), findsWidgets);
    expect(find.text('浏览'), findsOneWidget);
    expect(find.text('传输'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('点击「设置」切换到设置页', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: VnPhoneApp()));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('设置'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('网络与节点'), findsOneWidget);
  });
}
