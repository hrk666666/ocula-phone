import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/app/app_state_store.dart';

void main() {
  test('节点偏好默认值：自动选优、自动拉池、无固定节点', () {
    const AppState s = AppState();
    expect(s.pinnedNodeId, isNull);
    expect(s.autoRefreshNodes, isTrue);
    expect(s.autoSelectFastest, isTrue);
  });

  test('节点偏好 JSON 往返', () {
    const AppState s = AppState(
      pinnedNodeId: 'jsdelivr-cdn',
      autoRefreshNodes: false,
      autoSelectFastest: false,
    );
    final Map<String, dynamic> json = s.toJson();
    final AppState back = AppState.fromJson(json);
    expect(back.pinnedNodeId, 'jsdelivr-cdn');
    expect(back.autoRefreshNodes, isFalse);
    expect(back.autoSelectFastest, isFalse);
  });

  test('copyWith 能把固定节点显式设回 null（取消固定）', () {
    const AppState pinned = AppState(pinnedNodeId: 'node-x');
    final AppState cleared = pinned.copyWith(pinnedNodeId: null);
    expect(cleared.pinnedNodeId, isNull);
    // 未提供参数时保持原值
    expect(pinned.copyWith().pinnedNodeId, 'node-x');
  });

  test('老版本状态文件缺字段时按默认值兼容', () {
    final AppState s = AppState.fromJson(<String, dynamic>{
      'version': 1,
      'readNotices': <String>[],
    });
    expect(s.pinnedNodeId, isNull);
    expect(s.autoRefreshNodes, isTrue);
    expect(s.autoSelectFastest, isTrue);
  });
}
