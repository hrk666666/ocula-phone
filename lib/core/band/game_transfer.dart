import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'band_link.dart';

/// 传输会话所处阶段。
enum GameTransferPhase { idle, connecting, handshaking, ready, sending, finished, failed }

/// 待传输的单个游戏文件（清单条目，来自解密导入结果）。
@immutable
class BandGameFile {
  const BandGameFile({
    required this.path,
    required this.size,
    required this.blake3,
  });

  /// 内容包内相对路径（如 `game.txt`、`bg/学院_教室a.jpg`）。
  final String path;
  final int size;

  /// 内容 BLAKE3（十六进制），手环索引按它判定文件是否过期。
  final String blake3;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'path': path,
        'size': size,
        'blake3': blake3,
      };

  factory BandGameFile.fromJson(Map<String, dynamic> json) => BandGameFile(
        path: json['path']?.toString() ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        blake3: json['blake3']?.toString() ?? '',
      );
}

/// 手环上某游戏已落地的文件清单（`get_game_files` 回执）。
@immutable
class GameFilesStatus {
  const GameFilesStatus({
    this.gameId = '',
    this.versionCode = 0,
    this.files = const <BandGameFile>[],
    this.totalSize = 0,
  });

  final String gameId;
  final int versionCode;
  final List<BandGameFile> files;
  final int totalSize;

  Set<String> get paths => files.map((BandGameFile f) => f.path).toSet();

  static const GameFilesStatus empty = GameFilesStatus();
}

/// 页面直接渲染的状态快照。
@immutable
class GameTransferState {
  const GameTransferState({
    this.phase = GameTransferPhase.idle,
    this.device,
    this.bandVersion,
    this.fraction = 0,
    this.label = '',
    this.speed = '',
    this.error,
    this.gameTitle = '',
    this.totalFiles = 0,
    this.sentFiles = 0,
    this.totalBytes = 0,
    this.sentBytes = 0,
    this.retries = 0,
  });

  final GameTransferPhase phase;
  final BandDevice? device;
  final int? bandVersion;

  /// 本次任务进度 0..1。
  final double fraction;

  /// 当前状态文案 / 正在传的文件路径。
  final String label;

  /// 形如 `128 KB/s`，未知时为空。
  final String speed;

  final String? error;
  final String gameTitle;
  final int totalFiles;
  final int sentFiles;
  final int totalBytes;
  final int sentBytes;

  /// 已自动重连续传次数。
  final int retries;

  bool get busy =>
      phase == GameTransferPhase.connecting ||
      phase == GameTransferPhase.handshaking ||
      phase == GameTransferPhase.sending;

  bool get connected =>
      phase == GameTransferPhase.ready ||
      phase == GameTransferPhase.sending ||
      phase == GameTransferPhase.finished;

  GameTransferState copyWith({
    GameTransferPhase? phase,
    BandDevice? device,
    int? bandVersion,
    double? fraction,
    String? label,
    String? speed,
    String? error,
    String? gameTitle,
    int? totalFiles,
    int? sentFiles,
    int? totalBytes,
    int? sentBytes,
    int? retries,
  }) {
    return GameTransferState(
      phase: phase ?? this.phase,
      device: device ?? this.device,
      bandVersion: bandVersion ?? this.bandVersion,
      fraction: fraction ?? this.fraction,
      label: label ?? this.label,
      speed: speed ?? this.speed,
      error: error ?? this.error,
      gameTitle: gameTitle ?? this.gameTitle,
      totalFiles: totalFiles ?? this.totalFiles,
      sentFiles: sentFiles ?? this.sentFiles,
      totalBytes: totalBytes ?? this.totalBytes,
      sentBytes: sentBytes ?? this.sentBytes,
      retries: retries ?? this.retries,
    );
  }
}

class _PendingCommand {
  _PendingCommand(this.accepts);

  final bool Function(Map<String, dynamic>) accepts;
  final Completer<Map<String, dynamic>> completer =
      Completer<Map<String, dynamic>>();
  Timer? timer;

  void finish({Map<String, dynamic>? result, Object? error}) {
    if (completer.isCompleted) return;
    if (error != null) {
      completer.completeError(error);
    } else {
      completer.complete(result ?? const <String, dynamic>{});
    }
  }
}

/// 手机 ↔ 手环游戏文件传输会话。
///
/// 协议对齐 `vn-engine/src/utils/gamefile.js`（手环侧）与弦电子书手机端
/// `InterHandshake.kt`（原版）：
///
/// **握手** tag `__hs__`，只带 `{ count, version }`（无 versionName）：
/// 连接后每 5s 发一包 `{ count: 0, version: phoneVersion }` 心跳；收到 `count > 0`
/// 即视为已连接并回 `count + 1`（`count < 3` 时才回，防止互刷）；版本只按数值
/// 判定，手环 `version < 260418`（V26.4.0）判为版本过低。
///
/// **空闲看门狗** 收到任意一包重置 10s 定时器，超时判定失联并停止心跳。
///
/// **传文件** `startGameTransfer`（带清单与可选 `fileIndices`）→ 手环回
/// `ready{have, usage}` → 按 `have` 跳过已一致的文件 → 逐文件 `file_chunk`
/// （8KB 分片，每片等 `file_chunk_received`）→ `file_complete` → 等
/// `file_saved` → 下一文件 → `transfer_complete` → 等 `transfer_finished`。
///
/// **断点续传** 任一步失败/掉线时，等待 `retryDelay` 后重连并重新
/// `startGameTransfer`，手环按 `index.json` 的 blake3 给出 `have`，从游标续传。
///
/// **保活** 传输期间若 3 个 3s tick 无出站消息，补一包 `get_storage_info`。
class GameTransfer extends ChangeNotifier {
  GameTransfer({
    BandLink? link,
    this.retryDelay = const Duration(seconds: 5),
    this.chunkSize = 8 * 1024,
    this.maxRetries = 3,
  }) : _link = link ?? PlatformBandLink() {
    _link.start();
    _subscription = _link.incoming.listen(_onMessage);
    _linkSubscription = _link.linkEvents.listen(_onLinkEvent);
  }

  /// 手机端握手版本：与手环端 rpk 同号（按日期发版：YY.M.D）。
  static const int phoneVersion = 261229;
  static const String phoneVersionName = '26.12.29';

  /// 手环端最低可协商版本（对齐弦电子书 MIN_BAND_VERSION_CODE = 260418）。
  static const int minBandVersion = 260418;

  static const String _handshakeTag = '__hs__';
  static const String _fileTag = 'file';

  static const Duration _handshakeTimeout = Duration(seconds: 10);
  static const Duration _idleTimeout = Duration(seconds: 10);
  static const Duration _pingInterval = Duration(seconds: 5);
  static const Duration _readyTimeout = Duration(seconds: 30);
  static const Duration _chunkTimeout = Duration(seconds: 25);
  static const Duration _finishTimeout = Duration(seconds: 30);
  static const Duration _statusTimeout = Duration(seconds: 8);
  static const Duration _keepAliveTick = Duration(seconds: 3);
  static const int _keepAliveTicks = 3;

  final BandLink _link;

  /// 断线到重连之间的等待（测试可注入为 0）。
  final Duration retryDelay;

  /// 每片字节数。比电子书的 10KB 更保守（降低部分机型传输中重启风险）。
  final int chunkSize;

  /// 自动重连最大次数。
  final int maxRetries;

  late final StreamSubscription<Map<String, dynamic>> _subscription;
  late final StreamSubscription<BandLinkEvent> _linkSubscription;

  GameTransferState _state = const GameTransferState();
  GameTransferState get state => _state;

  bool _connected = false;
  bool _sending = false;
  bool _cancelled = false;
  int _bandVersion = 0;

  Completer<void>? _handshake;
  Timer? _handshakeTimer;
  Timer? _idleTimer;

  Completer<Map<String, dynamic>>? _readyWait;
  Completer<void>? _chunkWait;
  Completer<void>? _fileWait;
  Completer<Map<String, dynamic>>? _finishWait;
  Completer<Map<String, dynamic>>? _filesWait;

  final List<_PendingCommand> _pending = <_PendingCommand>[];
  Future<void> _cmdChain = Future<void>.value();

  // 本次任务统计
  int _totalBytes = 0;
  int _bytesDone = 0;
  int _bytesSent = 0;
  DateTime? _sentSince;

  int _idleTicks = 0;
  Timer? _keepAlive;
  Timer? _pingTimer;

  // ---------------------------------------------------------------- 状态

  void _set(GameTransferState next) {
    _state = next;
    notifyListeners();
  }

  void _fail(String message) {
    _stopKeepAlive();
    _completeAll(error: message);
    _set(_state.copyWith(phase: GameTransferPhase.failed, error: message));
  }

  void _finishFailed(String message) {
    _completeAll(error: message);
    _set(_state.copyWith(phase: GameTransferPhase.failed, error: message));
  }

  void _completeAll({String? error}) {
    final BandLinkException exception =
        BandLinkException(error ?? '会话已中断');
    void done(Completer<dynamic>? completer) {
      if (completer != null && !completer.isCompleted) {
        completer.future.ignore();
        completer.completeError(exception);
      }
    }

    done(_readyWait);
    done(_chunkWait);
    done(_fileWait);
    done(_finishWait);
    done(_filesWait);
    for (final _PendingCommand pending in List<_PendingCommand>.from(_pending)) {
      pending.timer?.cancel();
      pending.finish(error: exception);
    }
    _pending.clear();
    _readyWait = null;
    _chunkWait = null;
    _fileWait = null;
    _finishWait = null;
    _filesWait = null;
  }

  void _resetHandshake() {
    _connected = false;
    _stopPing();
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _handshake = null;
  }

  // ---------------------------------------------------------------- 链路状态

  void _touch() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTimeout, _onIdle);
  }

  void _onIdle() {
    if (!_connected && _handshake == null) return;
    _connected = false;
    _stopPing();
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    final Completer<void>? pending = _handshake;
    _handshake = null;
    if (pending != null && !pending.isCompleted) {
      pending.future.ignore();
      pending.completeError(const BandLinkException('握手超时，可尝试重启手机端'));
    }
    if (_sending) {
      _completeAll(error: '手环失联，正在重连');
    } else if (_state.phase != GameTransferPhase.idle) {
      _set(_state.copyWith(phase: GameTransferPhase.idle, label: '连接已断开'));
    }
  }

  void _onLinkEvent(BandLinkEvent event) {
    if (event != BandLinkEvent.broken) return;
    _connected = false;
    _stopPing();
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    final Completer<void>? pending = _handshake;
    _handshake = null;
    if (pending != null && !pending.isCompleted) {
      pending.future.ignore();
      pending.completeError(const BandLinkException('手环连接已断开'));
    }
    _completeAll(error: '手环连接已断开');
    if (!_sending) {
      _set(_state.copyWith(phase: GameTransferPhase.idle, label: '连接已断开'));
    }
  }

  /// 确保已完成握手（单飞：并发发送共用同一次握手）。
  Future<void> _ensureConnected() {
    if (_connected) return Future<void>.value();
    final Completer<void>? existing = _handshake;
    if (existing != null) return existing.future;

    final Completer<void> completer = Completer<void>();
    _handshake = completer;
    _handshakeTimer?.cancel();
    _handshakeTimer = Timer(_handshakeTimeout, () {
      if (identical(_handshake, completer)) {
        _handshake = null;
        _connected = false;
      }
      if (!completer.isCompleted) {
        completer.future.ignore();
        completer.completeError(
          const BandLinkException(
            '握手超时：请确认手环上已打开配套手环端、小米运动健康保持后台运行'
            '（若手环提示「版本不兼容」，请安装与手机 $phoneVersionName 一致的配套版本）',
          ),
        );
      }
    });

    unawaited(
      _transmit(<String, dynamic>{
        'tag': _handshakeTag,
        'count': 0,
        'version': phoneVersion,
      }).catchError((Object error) {
        if (identical(_handshake, completer)) _handshake = null;
        if (!completer.isCompleted) {
          completer.completeError(
            error is BandLinkException ? error : BandLinkException('$error'),
          );
        }
      }),
    );
    return completer.future;
  }

  void _markConnected() {
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _connected = true;
    _startPing();
    final Completer<void>? pending = _handshake;
    _handshake = null;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  /// 对齐弦电子书 InterHandshake.startPing：连接建立后每 5s 一包
  /// `{ tag: '__hs__', count: 0, version }`，手环回 `count: 1` 续命两端看门狗。
  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(_pingInterval, (_) {
      if (!_connected) {
        _stopPing();
        return;
      }
      unawaited(
        _transmit(<String, dynamic>{
          'tag': _handshakeTag,
          'count': 0,
          'version': phoneVersion,
        }).catchError((Object _) {}),
      );
    });
  }

  void _stopPing() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  Future<void> _transmit(Map<String, dynamic> message) {
    _idleTicks = 0;
    return _link.send(message).timeout(
      const Duration(seconds: 10),
      onTimeout: () =>
          throw const BandLinkException('消息发送超时：手环可能已失联'),
    );
  }

  Future<void> _send(Map<String, dynamic> message) async {
    await _ensureConnected();
    try {
      await _transmit(message);
    } catch (error) {
      _connected = false;
      rethrow;
    }
  }

  void _startKeepAlive() {
    _keepAlive?.cancel();
    _idleTicks = 0;
    _keepAlive = Timer.periodic(_keepAliveTick, (_) {
      if (!_sending) {
        _stopKeepAlive();
        return;
      }
      _idleTicks += 1;
      if (_idleTicks < _keepAliveTicks) return;
      if (_pending.isNotEmpty) return;
      unawaited(
        _transmit(<String, dynamic>{
          'tag': _fileTag,
          'stat': 'get_storage_info',
        }).catchError((Object _) {}),
      );
    });
  }

  void _stopKeepAlive() {
    _keepAlive?.cancel();
    _keepAlive = null;
  }

  // ---------------------------------------------------------------- 消息分发

  void _onMessage(Map<String, dynamic> message) {
    _touch();
    final dynamic tag = message['tag'];
    if (tag == _handshakeTag) {
      _onHandshake(message);
      return;
    }
    if (tag != _fileTag) return;

    final dynamic type = message['type'];

    if (_pending.isNotEmpty) {
      for (int i = 0; i < _pending.length; i++) {
        if (_pending[i].accepts(message)) {
          final _PendingCommand hit = _pending.removeAt(i);
          hit.timer?.cancel();
          if (type == 'error') {
            hit.finish(
              error: BandLinkException(
                message['message']?.toString() ?? '手环端执行失败',
              ),
            );
          } else {
            hit.finish(result: message);
          }
          return;
        }
      }
      if (type == 'error') {
        final _PendingCommand failed = _pending.removeAt(0);
        failed.timer?.cancel();
        failed.finish(
          error: BandLinkException(
            message['message']?.toString() ?? '手环端执行失败',
          ),
        );
        return;
      }
    }

    switch (type) {
      case 'ready':
        final dynamic usage = message['usage'];
        if (usage is num &&
            usage > 0 &&
            _totalBytes - _bytesDone > 0 &&
            usage < _totalBytes - _bytesDone) {
          _readyWait?.completeError(
            const BandLinkException('手环存储空间不足'),
          );
        } else {
          _readyWait?.complete(message);
        }
        _readyWait = null;
        break;
      case 'error':
        _fail(message['message']?.toString() ?? '手环端报错');
        break;
      case 'file_chunk_received':
        _chunkWait?.complete();
        _chunkWait = null;
        break;
      case 'file_saved':
        _fileWait?.complete();
        _fileWait = null;
        break;
      case 'transfer_finished':
        _finishWait?.complete(message);
        _finishWait = null;
        break;
      case 'game_files':
        _filesWait?.complete(message);
        _filesWait = null;
        break;
      case 'cancel':
        if (_sending) _completeAll(error: '手环端已取消');
        break;
      case 'storage_info':
        // 保活回包：走到这里已刷新看门狗。
        break;
      case 'success':
      case 'game_progress':
      case 'game_library':
      case 'progress':
      case 'save_index':
      case 'save_slot':
        // 通用命令回执，由 _pending 队列认领；无认领时忽略。
        break;
      default:
        break;
    }
  }

  void _onHandshake(Map<String, dynamic> message) {
    final int count = (message['count'] as num?)?.toInt() ?? 0;
    final int version = (message['version'] as num?)?.toInt() ?? 0;
    if (version > 0) _bandVersion = version;

    // 原版只按数值判定：手环端 version < 260418（V26.4.0）判为版本过低。
    if (version > 0 && version < minBandVersion) {
      final Completer<void>? pending = _handshake;
      _handshake = null;
      _connected = false;
      _stopPing();
      if (pending != null && !pending.isCompleted) {
        pending.future.ignore();
        pending.completeError(
          BandLinkException('手环端版本过低（$version < $minBandVersion），请更新手环端'),
        );
      }
      return;
    }

    if (count > 0) {
      _markConnected();
      if (!_sending &&
          (_state.phase == GameTransferPhase.handshaking ||
              _state.phase == GameTransferPhase.connecting ||
              _state.phase == GameTransferPhase.idle)) {
        _set(
          _state.copyWith(
            phase: GameTransferPhase.ready,
            bandVersion: _bandVersion,
            label: '已连接',
          ),
        );
      }
    }
    final int next = count + 1;
    if (next < 3) {
      unawaited(
        _transmit(<String, dynamic>{
          'tag': _handshakeTag,
          'count': next,
          'version': phoneVersion,
        }).catchError((Object _) {}),
      );
    }
  }

  bool get bandVersionCompatible =>
      _bandVersion == 0 || _bandVersion >= minBandVersion;

  // ---------------------------------------------------------------- 对外动作

  /// 建立链路并完成握手。
  Future<void> connect({bool reuse = false}) async {
    if (_sending) return;
    _resetHandshake();
    if (!reuse) {
      _set(
        const GameTransferState(
          phase: GameTransferPhase.connecting,
          label: '正在查找手环（请确保小米运动健康后台运行）…',
        ),
      );
    }
    try {
      // 每次都全量重连（对齐电子书 ConnectionHandler.reconnect：destroy →
      // connect → auth → openApp → registerListener），不再用 probe 跳过：
      // 节点仍在列表不代表手环端接收页在前台、监听仍有效。
      final BandDevice device = await _link.connect();
      if (!reuse) {
        _set(
          _state.copyWith(
            phase: GameTransferPhase.handshaking,
            device: device,
            label: '${device.name}：等待手环握手…',
          ),
        );
      }
      await _ensureConnected();
      _set(
        _state.copyWith(
          phase: GameTransferPhase.ready,
          device: device,
          bandVersion: _bandVersion,
          label: '已连接',
          error: null,
        ),
      );
    } catch (error) {
      _fail(_describe(error));
    }
  }

  /// 断开链路，UI 回到未连接。
  Future<void> disconnect() async {
    _idleTimer?.cancel();
    _idleTimer = null;
    _stopKeepAlive();
    _resetHandshake();
    await _link.disconnect();
    _set(const GameTransferState());
  }

  /// 取消正在进行的传输。
  Future<void> cancel() async {
    if (!_sending) return;
    _cancelled = true;
    try {
      await _transmit(<String, dynamic>{'tag': _fileTag, 'stat': 'cancel'});
    } catch (_) {
      // 手环可能已掉线：本地状态照样收尾。
    }
    _completeAll(error: '已取消传输');
    _set(_state.copyWith(phase: GameTransferPhase.ready, label: '已取消'));
  }

  /// 传输一个已解密的游戏目录到手机环。
  ///
  /// [rootDir] 为游戏文件根目录（解压产物），[files] 为清单（path 相对
  /// rootDir，含 size 与 blake3）；[onlyPaths] 可限定本次只传子集。
  Future<bool> sendGame({
    required String gameId,
    required String title,
    required int versionCode,
    required String rootDir,
    required List<BandGameFile> files,
    Set<String>? onlyPaths,
  }) async {
    if (_sending) throw const BandLinkException('已有传输任务在进行');
    if (files.isEmpty) throw const BandLinkException('游戏文件清单为空');
    final List<BandGameFile> queue = onlyPaths == null
        ? List<BandGameFile>.of(files)
        : files
            .where((BandGameFile f) => onlyPaths.contains(f.path))
            .toList(growable: false);
    if (queue.isEmpty) throw const BandLinkException('没有需要传输的文件');

    _sending = true;
    _cancelled = false;
    _totalBytes = queue.fold<int>(0, (int sum, BandGameFile f) => sum + f.size);
    _bytesDone = 0;
    _bytesSent = 0;
    _sentSince = DateTime.now();
    _set(
      GameTransferState(
        phase: GameTransferPhase.connecting,
        device: _state.device,
        label: '正在查找手环（请确保小米运动健康后台运行）…',
        gameTitle: title,
        totalFiles: queue.length,
        totalBytes: _totalBytes,
      ),
    );

    int attempt = 0;
    try {
      while (true) {
        try {
          await _openLink(reuse: attempt > 0);
          await _runSession(
            gameId: gameId,
            title: title,
            versionCode: versionCode,
            rootDir: rootDir,
            queue: queue,
          );
          return true;
        } catch (error) {
          if (_cancelled) {
            _set(_state.copyWith(
              phase: GameTransferPhase.ready,
              label: '已取消传输',
            ));
            return false;
          }
          attempt += 1;
          _resetHandshake();
          if (attempt > maxRetries) {
            _finishFailed(_describe(error));
            return false;
          }
          _completeAll(error: _describe(error));
          _set(_state.copyWith(
            phase: GameTransferPhase.connecting,
            retries: attempt,
            error: null,
            label: '连接中断，${retryDelay.inSeconds}s 后重连（第 $attempt 次）…',
          ));
          await Future<void>.delayed(retryDelay);
        }
      }
    } finally {
      _sending = false;
      _stopKeepAlive();
    }
  }

  Future<void> _openLink({required bool reuse}) async {
    // 重连同样全量重建链路，不依赖 probe() 判断是否复用旧绑定。
    final BandDevice device = await _link.connect();
    if (!reuse) {
      _set(_state.copyWith(
        phase: GameTransferPhase.handshaking,
        device: device,
        label: '${device.name}：等待手环握手…',
      ));
    } else {
      _set(_state.copyWith(
        device: device,
        phase: GameTransferPhase.handshaking,
        label: '正在重新握手…',
      ));
    }
    _resetHandshake();
    await _ensureConnected();
    _set(_state.copyWith(
      phase: GameTransferPhase.sending,
      bandVersion: _bandVersion,
      label: '已连接',
    ));
  }

  Future<void> _runSession({
    required String gameId,
    required String title,
    required int versionCode,
    required String rootDir,
    required List<BandGameFile> queue,
  }) async {
    _startKeepAlive();
    final Completer<Map<String, dynamic>> ready =
        _readyWait = Completer<Map<String, dynamic>>();
    await _send(<String, dynamic>{
      'tag': _fileTag,
      'stat': 'startGameTransfer',
      'gameId': gameId,
      'title': title,
      'versionCode': versionCode,
      'totalFiles': queue.length,
      'files': queue.map((BandGameFile f) => f.toJson()).toList(growable: false),
    });
    final Map<String, dynamic> readyMsg =
        await ready.future.timeout(_readyTimeout);

    final Set<String> have = <String>{};
    final dynamic haveRaw = readyMsg['have'];
    if (haveRaw is List) {
      for (final dynamic item in haveRaw) {
        if (item is Map && item['path'] is String) {
          have.add(item['path'] as String);
        }
      }
    }

    int saved = 0;
    for (final BandGameFile file in queue) {
      if (_cancelled) throw const BandLinkException('已取消传输');
      if (have.contains(file.path)) {
        saved += 1;
        _bytesDone += file.size;
        _emitProgress(saved, queue.length, file.path);
        continue;
      }
      await _sendFile(rootDir: rootDir, file: file);
      saved += 1;
      _bytesDone += file.size;
      _emitProgress(saved, queue.length, file.path);
    }

    final Completer<Map<String, dynamic>> finish =
        _finishWait = Completer<Map<String, dynamic>>();
    await _send(<String, dynamic>{'tag': _fileTag, 'stat': 'transfer_complete'});
    final Map<String, dynamic> fin = await finish.future.timeout(_finishTimeout);
    if (fin['complete'] != true) {
      final dynamic incomplete = fin['incomplete'];
      final int missing = incomplete is List ? incomplete.length : -1;
      throw BandLinkException(
        missing >= 0 ? '手环未收全（还缺 $missing 个文件）' : '手环未确认传输完成',
      );
    }

    _stopKeepAlive();
    _set(_state.copyWith(
      phase: GameTransferPhase.finished,
      fraction: 1,
      label: '传输完成',
      sentFiles: saved,
      totalFiles: queue.length,
      sentBytes: _bytesDone,
      error: null,
      speed: _speedLabel(),
    ));
  }

  Future<void> _sendFile({
    required String rootDir,
    required BandGameFile file,
  }) async {
    final String fullPath = rootDir.endsWith('/')
        ? '$rootDir${file.path}'
        : '$rootDir/${file.path}';
    final File handle = File(fullPath);
    if (!await handle.exists()) {
      throw BandLinkException('本地文件缺失: ${file.path}');
    }
    final int totalChunks =
        file.size <= 0 ? 1 : math.max(1, (file.size / chunkSize).ceil());
    final RandomAccessFile raf = await handle.open();
    int sentInFile = 0;
    try {
      for (int chunk = 0; chunk < totalChunks; chunk++) {
        if (_cancelled) throw const BandLinkException('已取消传输');
        final List<int> bytes = await raf.read(chunkSize);
        final Completer<void> wait = _chunkWait = Completer<void>();
        await _send(<String, dynamic>{
          'tag': _fileTag,
          'stat': 'file_chunk',
          'path': file.path,
          'chunk': chunk,
          'totalChunks': totalChunks,
          'data': base64Encode(bytes),
        });
        await wait.future.timeout(_chunkTimeout);
        _bytesSent += bytes.length;
        sentInFile += bytes.length;
        _set(_state.copyWith(
          phase: GameTransferPhase.sending,
          fraction: _fractionOf(sentInFile),
          label: file.path,
          sentBytes: _bytesDone + sentInFile,
          speed: _speedLabel(),
        ));
        if (bytes.isEmpty && chunk < totalChunks - 1) {
          // 文件实际长度小于清单声明：提前结束（手环 file_complete 会按 size 校验）
          break;
        }
      }
    } finally {
      await raf.close();
    }

    final Completer<void> saved = _fileWait = Completer<void>();
    await _send(<String, dynamic>{
      'tag': _fileTag,
      'stat': 'file_complete',
      'path': file.path,
      'size': file.size,
    });
    await saved.future.timeout(_chunkTimeout);
  }

  double _fractionOf(int sentInFile) {
    if (_totalBytes <= 0) return 0;
    return ((_bytesDone + sentInFile) / _totalBytes).clamp(0.0, 1.0);
  }

  void _emitProgress(int saved, int total, String label) {
    _set(_state.copyWith(
      phase: GameTransferPhase.sending,
      fraction: _totalBytes > 0
          ? (_bytesDone / _totalBytes).clamp(0.0, 1.0)
          : (saved / total),
      label: label,
      sentFiles: saved,
      totalFiles: total,
      sentBytes: _bytesDone,
      speed: _speedLabel(),
    ));
  }

  String _speedLabel() {
    final DateTime? since = _sentSince;
    if (since == null || _bytesSent <= 0) return '';
    final double seconds =
        DateTime.now().difference(since).inMilliseconds / 1000.0;
    if (seconds < 0.5) return '';
    final double bps = _bytesSent / seconds;
    if (bps >= 1024 * 1024) {
      return '${(bps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(bps / 1024).toStringAsFixed(0)} KB/s';
  }

  // ---------------------------------------------------------------- 通用命令

  Future<T> _serialize<T>(Future<T> Function() action) {
    final Future<T> result = _cmdChain.then((_) => action());
    _cmdChain = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// 发一条通用命令并等待对应回执（手环回包无请求 id，故串行）。
  Future<Map<String, dynamic>> command(
    Map<String, dynamic> payload, {
    required bool Function(Map<String, dynamic>) accepts,
    Duration timeout = const Duration(seconds: 10),
    bool tolerateTimeout = false,
  }) {
    return _serialize(() async {
      if (_sending) {
        throw const BandLinkException('传输进行中，请稍后再试');
      }
      await _ensureConnected();
      final _PendingCommand pending = _PendingCommand(accepts);
      _pending.add(pending);
      pending.timer = Timer(timeout, () {
        if (pending.completer.isCompleted) return;
        _pending.remove(pending);
        pending.completer.completeError(
          BandLinkException('手环未响应：${payload['stat']}'),
        );
      });
      try {
        await _transmit(<String, dynamic>{'tag': _fileTag, ...payload});
        return await pending.completer.future;
      } on BandLinkException {
        if (tolerateTimeout) return const <String, dynamic>{};
        rethrow;
      } finally {
        pending.timer?.cancel();
        _pending.remove(pending);
      }
    });
  }

  /// 查询手环上某游戏已落地的文件清单（断点续传 / 增量更新依据）。
  Future<GameFilesStatus> fetchGameFiles(String gameId) async {
    try {
      final Map<String, dynamic> res = await command(
        <String, dynamic>{'stat': 'get_game_files', 'gameId': gameId},
        accepts: (Map<String, dynamic> m) => m['type'] == 'game_files',
        timeout: _statusTimeout,
      );
      final List<BandGameFile> files = <BandGameFile>[];
      final dynamic raw = res['files'];
      if (raw is List) {
        for (final dynamic item in raw) {
          if (item is Map) {
            files.add(BandGameFile.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }
      return GameFilesStatus(
        gameId: res['gameId']?.toString() ?? gameId,
        versionCode: (res['versionCode'] as num?)?.toInt() ?? 0,
        files: files,
        totalSize: (res['totalSize'] as num?)?.toInt() ?? 0,
      );
    } on BandLinkException {
      return GameFilesStatus.empty;
    }
  }

  /// 读取手环存储信息（`storage_info`）。
  Future<Map<String, dynamic>> fetchStorageInfo() async {
    try {
      return await command(
        <String, dynamic>{'stat': 'get_storage_info'},
        accepts: (Map<String, dynamic> m) => m['type'] == 'storage_info',
        timeout: _statusTimeout,
        tolerateTimeout: true,
      );
    } on BandLinkException {
      return const <String, dynamic>{};
    }
  }

  /// 删除手环上的某游戏（内容 + 索引 + 库条目 + 存档）。
  Future<bool> deleteGame(String gameId) async {
    try {
      await command(
        <String, dynamic>{'stat': 'delete_game', 'gameId': gameId},
        accepts: (Map<String, dynamic> m) => m['type'] == 'success',
      );
      return true;
    } on BandLinkException {
      return false;
    }
  }

  /// 读取手环上的进度与存档（双端同步）。
  Future<Map<String, dynamic>> fetchProgress(String gameId) async {
    try {
      return await command(
        <String, dynamic>{'stat': 'get_game_progress', 'gameId': gameId},
        accepts: (Map<String, dynamic> m) => m['type'] == 'game_progress',
      );
    } on BandLinkException {
      return const <String, dynamic>{};
    }
  }

  /// 写入手环上的进度与存档。
  Future<bool> pushProgress({
    required String gameId,
    Map<String, dynamic>? progress,
    List<dynamic>? saves,
  }) async {
    try {
      await command(
        <String, dynamic>{
          'stat': 'set_game_progress',
          'gameId': gameId,
          'progress': progress,
          'saves': saves,
        },
        accepts: (Map<String, dynamic> m) => m['type'] == 'success',
      );
      return true;
    } on BandLinkException {
      return false;
    }
  }

  /// 读取手环 8 槽存档元信息（只读 index.json，<1KB；不含 gameState）。
  /// 链路不可用/手环返回错误时抛 [BandLinkException]。
  Future<List<dynamic>> fetchSaveIndex(String gameId) async {
    final Map<String, dynamic> reply = await command(
      <String, dynamic>{'stat': 'get_save_index', 'gameId': gameId},
      accepts: (Map<String, dynamic> m) => m['type'] == 'save_index',
    );
    final dynamic slots = reply['slots'];
    final List<dynamic> out = List<dynamic>.filled(8, null, growable: true);
    if (slots is List) {
      for (int i = 0; i < 8 && i < slots.length; i++) {
        out[i] = slots[i];
      }
    }
    return out;
  }

  /// 读取手环单槽完整存档（含 gameState）；空槽返回 null，链路错误抛异常。
  Future<Map<String, dynamic>?> fetchSaveSlot(String gameId, int index) async {
    final Map<String, dynamic> reply = await command(
      <String, dynamic>{'stat': 'get_save_slot', 'gameId': gameId, 'index': index},
      accepts: (Map<String, dynamic> m) => m['type'] == 'save_slot',
    );
    final dynamic entry = reply['entry'];
    return entry is Map ? Map<String, dynamic>.from(entry) : null;
  }

  /// 写手环单槽（[entry] 为 null 即清除该槽）。
  Future<bool> pushSaveSlot({
    required String gameId,
    required int index,
    Map<String, dynamic>? entry,
  }) async {
    try {
      await command(
        <String, dynamic>{
          'stat': 'set_save_slot',
          'gameId': gameId,
          'index': index,
          'entry': entry,
        },
        accepts: (Map<String, dynamic> m) => m['type'] == 'success',
      );
      return true;
    } on BandLinkException {
      return false;
    }
  }

  /// 删除手环单槽。
  Future<bool> deleteSaveSlot(String gameId, int index) async {
    try {
      await command(
        <String, dynamic>{'stat': 'delete_save_slot', 'gameId': gameId, 'index': index},
        accepts: (Map<String, dynamic> m) => m['type'] == 'success',
      );
      return true;
    } on BandLinkException {
      return false;
    }
  }

  String _describe(Object error) {
    if (error is BandLinkException) return error.message;
    if (error is TimeoutException) return '操作超时，请检查手环连接状态';
    return '$error';
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _handshakeTimer?.cancel();
    _stopPing();
    _stopKeepAlive();
    unawaited(_subscription.cancel());
    unawaited(_linkSubscription.cancel());
    unawaited(_link.dispose());
    super.dispose();
  }
}
