import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/app/app_info.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/quark_launcher.dart';

void main() {
  const String share = 'https://pan.quark.cn/s/41f3c5f37d35';

  test('夸克网盘 deep link：qkcloudlink scheme + 官方 appkey + open_url', () {
    final Uri uri = buildQuarkDeepLink(share, target: QuarkLaunchTarget.cloudDrive);
    expect(uri.scheme, 'qkcloudlink');
    expect(uri.host, 'www.uc.cn');
    expect(uri.path, '/d28241335bda4522a538cc12052f89dd');
    expect(uri.queryParameters['action'], 'open_url');
    expect(uri.queryParameters['url'], share);
  });

  test('夸克 App deep link：qklink scheme + 官方 appkey', () {
    final Uri uri = buildQuarkDeepLink(share, target: QuarkLaunchTarget.quarkBrowser);
    expect(uri.scheme, 'qklink');
    expect(uri.path, '/b20b84fd735a8dd3f7541129bacc4e9a');
    expect(uri.queryParameters['url'], share);
  });

  test('formatVersionCode：261228 → 26.12.28', () {
    expect(formatVersionCode(261228), '26.12.28');
    expect(formatVersionCode(261222), '26.12.22');
    expect(formatVersionCode(1), '1');
  });

  test('compatibilityNotice：写明后缀变化与旧版可用性', () {
    final String text = compatibilityNotice(261228);
    expect(text, contains('.zip'));
    expect(text, contains('26.12.28'));
    expect(text, contains('旧版'));
    expect(text, contains('正常继续使用'));
  });

  test('CatalogGame 解析 minClientVersionCode', () {
    final CatalogGame g = CatalogGame.fromJson(<String, dynamic>{
      'id': 'atsundere',
      'title': '傲娇圣诞颂',
      'minClientVersionCode': 261228,
    });
    expect(g.minClientVersionCode, 261228);
    final CatalogGame old = CatalogGame.fromJson(<String, dynamic>{
      'id': 'old',
    });
    expect(old.minClientVersionCode, 0);
    expect(old.minClientVersionCode <= AppInfo.versionCode, isTrue);
  });
}
