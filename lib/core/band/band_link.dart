import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// 一只已连接的手环。
class BandDevice {
  const BandDevice({required this.id, required this.name});

  final String id;
  final String name;
}

/// 穿戴链路的可读异常，说明文字直接呈现在页面上。
class BandLinkException implements Exception {
  const BandLinkException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 平台侧上报的链路事件（不属于手环端业务消息）。
enum BandLinkEvent {
  /// 发送失败 / 节点掉线，SDK 已解绑，需要重新 connect + 握手。
  broken,
}

/// 穿戴通道抽象：传输状态机只依赖它，测试用 FakeBandLink 注入。
///
/// 平台侧（Android）只做 Binder 转发：建连、拉起手环接收页 `/pages/push`、
/// 发消息与回传消息。握手与文件协议都在 [GameTransfer]。
abstract class BandLink {
  Stream<Map<String, dynamic>> get incoming;
  Stream<BandLinkEvent> get linkEvents;

  /// 先订阅再连接：手环端接收页一打开就会发握手包，晚订阅会丢首包。
  void start();

  Future<BandDevice> connect();
  Future<bool> probe();
  Future<void> send(Map<String, dynamic> message);
  Future<void> disconnect();
  Future<void> dispose();
}

/// 小米穿戴 SDK（xms-wearable）的 Dart 薄封装。
///
/// 通道：`hrk/vn-band`（方法，connect/probe/send/disconnect）、
/// `hrk/vn-band/events`（手环消息）。EventChannel 上 `tag == "__link__"` 的帧
/// 被抽到 [linkEvents]，业务侧看不到。
class PlatformBandLink implements BandLink {
  PlatformBandLink({MethodChannel? methodChannel, EventChannel? eventChannel})
      : _methods = methodChannel ?? const MethodChannel('hrk/vn-band'),
        _events = eventChannel ?? const EventChannel('hrk/vn-band/events');

  /// 平台侧控制帧的保留 tag，与手环端 `__hs__` / `file` 不冲突。
  static const String linkTag = '__link__';

  final MethodChannel _methods;
  final EventChannel _events;
  StreamSubscription<dynamic>? _subscription;
  final StreamController<Map<String, dynamic>> _incoming =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<BandLinkEvent> _linkEvents =
      StreamController<BandLinkEvent>.broadcast();

  @override
  Stream<Map<String, dynamic>> get incoming => _incoming.stream;

  @override
  Stream<BandLinkEvent> get linkEvents => _linkEvents.stream;

  @override
  void start() {
    _subscription ??= _events.receiveBroadcastStream().listen(
      (dynamic raw) {
        final String text = raw?.toString() ?? '';
        if (text.isEmpty) return;
        try {
          final dynamic decoded = jsonDecode(text);
          if (decoded is! Map) return;
          final Map<String, dynamic> message = Map<String, dynamic>.from(decoded);
          if (message['tag'] == linkTag) {
            if (message['event'] == 'broken') {
              _linkEvents.add(BandLinkEvent.broken);
            }
            return;
          }
          _incoming.add(message);
        } on FormatException {
          // 一条坏包不该打断整场传输：丢掉继续等下一包。
        }
      },
      onError: (Object _) {},
    );
  }

  /// 取已连接设备 + 申请 DEVICE_MANAGER + 拉起手环接收页 `/pages/push`。
  ///
  /// 幂等：已绑定且设备仍在连接列表时直接复用，不会把用户手环上的页面
  /// 反复顶到前台。
  @override
  Future<BandDevice> connect() async {
    try {
      final Map<String, dynamic>? result =
          await _methods.invokeMapMethod<String, dynamic>('connect');
      final String id = result?['id'] as String? ?? '';
      final String name = result?['name'] as String? ?? '手环';
      if (id.isEmpty) {
        throw const BandLinkException('未能读取手环信息，请重试');
      }
      return BandDevice(id: id, name: name);
    } on PlatformException catch (error) {
      throw BandLinkException(error.message ?? '连接手环失败');
    } on MissingPluginException {
      throw const BandLinkException('当前平台不支持手环传输（仅 Android，且需集成穿戴 SDK）');
    }
  }

  @override
  Future<bool> probe() async {
    try {
      return await _methods.invokeMethod<bool>('probe') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> send(Map<String, dynamic> message) async {
    try {
      await _methods.invokeMethod<void>('send', <String, dynamic>{
        'message': jsonEncode(message),
      });
    } on PlatformException catch (error) {
      throw BandLinkException(error.message ?? '消息发送失败');
    } on MissingPluginException {
      throw const BandLinkException('当前平台不支持手环传输（仅 Android，且需集成穿戴 SDK）');
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _methods.invokeMethod<void>('disconnect');
    } on PlatformException {
      // 断开失败不阻塞：下一次 connect 会重建监听。
    } on MissingPluginException {
      // 同上。
    }
  }

  @override
  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _incoming.close();
    await _linkEvents.close();
  }
}
