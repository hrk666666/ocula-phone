import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// release 包能不能联网，只看 main 清单有没有权限声明——Flutter 模板只在
/// debug/profile 清单里写 INTERNET，这条断言防止再漏。
void main() {
  test('Android 主清单：声明 INTERNET 权限与 url_launcher 的 VIEW 查询', () {
    final File manifest = File('android/app/src/main/AndroidManifest.xml');
    expect(manifest.existsSync(), isTrue, reason: '找不到 $manifest');
    final String xml = manifest.readAsStringSync();

    expect(
      xml,
      contains('<uses-permission android:name="android.permission.INTERNET"/>'),
      reason: 'release 包缺 INTERNET 权限会导致所有网络请求被系统拒绝',
    );
    expect(
      xml,
      contains('android.intent.action.VIEW'),
      reason: 'Android 11+ 打开网盘外链需要为 VIEW 声明 <queries>',
    );
    expect(xml, contains('android:enableOnBackInvokedCallback="true"'));
  });
}
