import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vn_phone/core/band/band_link.dart';
import 'package:vn_phone/core/band/game_transfer.dart';

/// 手环端模拟器：行为对齐 `vn-engine/src/utils/gamefile.js` 的协议语义，
/// 用于在不连真机的情况下验证手机端状态机（握手 / 分片 / 增量 / 续传）。
class FakeBandLink implements BandLink {
  final StreamController<Map<String, dynamic>> _incoming =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<BandLinkEvent> _linkEvents =
      StreamController<BandLinkEvent>.broadcast();

  // ---- 手环状态 ----
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final Map<String, Map<String, dynamic>> index =
      <String, Map<String, dynamic>>{};
  final Map<String, BytesBuilder> _buffers = <String, BytesBuilder>{};
  final Map<String, int> _lastChunk = <String, int>{};

  /// 收到的手环侧消息日志（不含握手）。
  final List<Map<String, dynamic>> received = <Map<String, dynamic>>[];
  int handshakeCount = 0;
  int chunkMessages = 0;
  int connectCalls = 0;
  int probeCalls = 0;

  int bandVersion = 261222;
  String bandProduct = 'Xiaomi Smart Band 8 Pro';
  int storageAvailable = 16 * 1024 * 1024;

  /// 模拟断线：收到第 N 个 file_chunk 后抛异常并断开（-1 关闭）。
  int failAfterChunks = -1;

  /// 回执延迟（模拟蓝牙往返耗时；默认 0 让测试尽快跑完）。
  Duration replyDelay = Duration.zero;

  bool _connected = false;

  String _gameId = '';
  Map<String, Map<String, dynamic>> _manifest =
      <String, Map<String, dynamic>>{};

  @override
  Stream<Map<String, dynamic>> get incoming => _incoming.stream;

  @override
  Stream<BandLinkEvent> get linkEvents => _linkEvents.stream;

  @override
  void start() {}

  @override
  Future<BandDevice> connect() async {
    connectCalls += 1;
    _connected = true;
    return const BandDevice(id: 'fake-band', name: '模拟手环');
  }

  @override
  Future<bool> probe() async {
    probeCalls += 1;
    return _connected;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  @override
  Future<void> dispose() async {
    await _incoming.close();
    await _linkEvents.close();
  }

  void emit(Map<String, dynamic> message) {
    _incoming.add(message);
  }

  Future<void> _reply(Map<String, dynamic> message) async {
    // 回执异步到达，模拟蓝牙往返
    await Future<void>.delayed(replyDelay);
    emit(message);
  }

  @override
  Future<void> send(Map<String, dynamic> message) async {
    if (!_connected) {
      throw const BandLinkException('手环未连接');
    }
    final dynamic tag = message['tag'];
    if (tag == '__hs__') {
      handshakeCount += 1;
      final int count = (message['count'] as num?)?.toInt() ?? 0;
      final int version = (message['version'] as num?)?.toInt() ?? 0;
      if (version < 126430) return; // 手环拒绝过低版本
      final int next = count + 1;
      if (next < 3) {
        unawaited(_reply(<String, dynamic>{
          'tag': '__hs__',
          'count': next,
          'version': bandVersion,
        }));
      }
      return;
    }
    if (tag != 'file') return;

    received.add(message);
    final String stat = message['stat'] as String;

    switch (stat) {
      case 'startGameTransfer':
        _gameId = message['gameId'] as String;
        _manifest = <String, Map<String, dynamic>>{};
        final List<dynamic> raw = message['files'] as List<dynamic>? ?? <dynamic>[];
        for (final dynamic item in raw) {
          final Map<String, dynamic> f = Map<String, dynamic>.from(item as Map);
          _manifest[f['path'] as String] = f;
        }
        final List<Map<String, dynamic>> have = <Map<String, dynamic>>[];
        for (final String path in _manifest.keys) {
          final Map<String, dynamic>? existing = index[path];
          if (existing == null) continue;
          if (existing['blake3'] == _manifest[path]!['blake3'] &&
              existing['size'] == _manifest[path]!['size']) {
            have.add(<String, dynamic>{
              'path': path,
              'size': existing['size'],
              'blake3': existing['blake3'],
            });
          }
        }
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'ready',
          'gameId': _gameId,
          'count': _manifest.length,
          'have': have,
          'usage': storageAvailable,
          'product': bandProduct,
        });
        break;

      case 'file_chunk':
        chunkMessages += 1;
        if (failAfterChunks >= 0 && chunkMessages >= failAfterChunks) {
          failAfterChunks = -1;
          _connected = false;
          throw const BandLinkException('链路断开（模拟）');
        }
        final String path = message['path'] as String;
        final int chunk = message['chunk'] as int;
        final int total = message['totalChunks'] as int;
        final Uint8List bytes =
            base64Decode(message['data'] as String? ?? '');
        if (chunk == 0) {
          _buffers[path] = BytesBuilder();
          _lastChunk[path] = -1;
        }
        if (_lastChunk[path] == null || chunk != _lastChunk[path]! + 1) {
          await _reply(<String, dynamic>{
            'tag': 'file',
            'type': 'error',
            'message': '分片顺序异常',
            'count': 0,
          });
          return;
        }
        _buffers[path]!.add(bytes);
        _lastChunk[path] = chunk;
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'file_chunk_received',
          'path': path,
          'chunk': chunk,
          'total': total,
        });
        break;

      case 'file_complete':
        final String path = message['path'] as String;
        final int size = message['size'] as int;
        final int written = _buffers[path]?.length ?? -1;
        if (written != size) {
          await _reply(<String, dynamic>{
            'tag': 'file',
            'type': 'error',
            'message': '文件大小不一致: $path',
            'count': 0,
          });
          return;
        }
        files[path] = _buffers[path]!.toBytes();
        index[path] = <String, dynamic>{
          'size': size,
          'blake3': _manifest[path]?['blake3'] ?? '',
        };
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'file_saved',
          'path': path,
          'savedCount': index.length,
          'totalCount': _manifest.length,
          'progress': 100,
        });
        break;

      case 'transfer_complete':
        final List<String> incomplete = <String>[];
        for (final String path in _manifest.keys) {
          final Map<String, dynamic>? entry = index[path];
          if (entry == null ||
              entry['blake3'] != _manifest[path]!['blake3'] ||
              entry['size'] != _manifest[path]!['size']) {
            incomplete.add(path);
          }
        }
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'transfer_finished',
          'gameId': _gameId,
          'complete': incomplete.isEmpty,
          'incomplete': incomplete,
        });
        break;

      case 'get_storage_info':
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'storage_info',
          'product': bandProduct,
          'totalStorage': 128 * 1024 * 1024,
          'availableStorage': storageAvailable,
          'reservedStorage': 84 * 1024 * 1024,
          'usedStorage': 128 * 1024 * 1024 - storageAvailable,
          'actualAvailable': storageAvailable,
        });
        break;

      case 'get_game_files':
        final String gid = message['gameId'] as String;
        final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
        for (final MapEntry<String, Map<String, dynamic>> e in index.entries) {
          out.add(<String, dynamic>{
            'path': e.key,
            'size': e.value['size'],
            'blake3': e.value['blake3'],
          });
        }
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'game_files',
          'gameId': gid,
          'versionCode': 3,
          'files': out,
          'totalSize': out.fold<int>(
            0,
            (int s, Map<String, dynamic> f) => s + (f['size'] as int),
          ),
        });
        break;

      case 'delete_game':
        final String gid = message['gameId'] as String;
        files.clear();
        index.clear();
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'success',
          'message': '删除成功',
          'count': 0,
          'gameId': gid,
        });
        break;

      case 'get_game_progress':
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'game_progress',
          'gameId': message['gameId'],
          'progress': <String, dynamic>{
            'scnId': '001',
            'lineIndex': 42,
            'ts': 1760000000000,
            'bookmarks': <int>[],
          },
          'saves': <dynamic>[null, null, null, null, null, null, null, null],
        });
        break;

      case 'set_game_progress':
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'success',
          'message': '同步成功',
          'count': 0,
        });
        break;

      case 'cancel':
        await _reply(<String, dynamic>{'tag': 'file', 'type': 'cancel'});
        break;

      default:
        await _reply(<String, dynamic>{
          'tag': 'file',
          'type': 'error',
          'message': '未知命令: $stat',
          'count': 0,
        });
    }
  }
}

/// 伪 BLAKE3：测试只要求确定性一致，不校验真实摘要。
String fakeBlake3(Uint8List bytes, String path) =>
    '${bytes.length}-${path.hashCode.toRadixString(16)}';

List<BandGameFile> manifestOf(Directory root) {
  final List<BandGameFile> out = <BandGameFile>[];
  final List<FileSystemEntity> entities = root.listSync(recursive: true);
  for (final FileSystemEntity e in entities) {
    if (e is! File) continue;
    final String rel = e.path.substring(root.path.length + 1);
    final Uint8List bytes = e.readAsBytesSync();
    out.add(BandGameFile(
      path: rel,
      size: bytes.length,
      blake3: fakeBlake3(bytes, rel),
    ));
  }
  out.sort((BandGameFile a, BandGameFile b) => a.path.compareTo(b.path));
  return out;
}

void main() {
  late Directory tempDir;
  late FakeBandLink link;
  late GameTransfer transfer;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('vn_transfer_test');
    // 三个文件：小文本 / 跨 3 个 8KB 分片的大文件 / 子目录资源
    File('${tempDir.path}/game.txt')
        .writeAsStringSync('game config\n' * 20);
    final Uint8List big = Uint8List(20000);
    for (int i = 0; i < big.length; i++) {
      big[i] = i % 251;
    }
    Directory('${tempDir.path}/bg').createSync(recursive: true);
    File('${tempDir.path}/scn/chunk001.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('chapter 1\n' * 100);
    File('${tempDir.path}/bg/school.img').writeAsBytesSync(big);

    link = FakeBandLink();
    transfer = GameTransfer(
      link: link,
      retryDelay: Duration.zero,
      maxRetries: 2,
    );
  });

  tearDown(() async {
    transfer.dispose();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('握手：connect 后完成 __hs__ 三步并进入 ready', () async {
    await transfer.connect();
    expect(transfer.state.phase, GameTransferPhase.ready);
    expect(transfer.state.bandVersion, 261222);
    expect(transfer.bandVersionCompatible, isTrue);
    expect(link.handshakeCount, greaterThanOrEqualTo(2));
  });

  test('版本过低：手环 version 低于 260418 时失败并提示', () async {
    link.bandVersion = 251231;
    await transfer.connect();
    expect(transfer.state.phase, GameTransferPhase.failed);
    expect(transfer.state.error, contains('版本过低'));
  });

  test('传输整个目录：分片顺序、字节一致、状态收尾 finished', () async {
    final List<BandGameFile> files = manifestOf(tempDir);
    expect(files.length, 3);

    final bool ok = await transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
    );
    expect(ok, isTrue);
    expect(transfer.state.phase, GameTransferPhase.finished);
    expect(transfer.state.fraction, 1.0);
    expect(transfer.state.sentFiles, 3);

    // 手环侧收到的字节与源文件一致
    for (final BandGameFile f in files) {
      final Uint8List expected = File('${tempDir.path}/${f.path}').readAsBytesSync();
      expect(link.files[f.path], isNotNull, reason: '手环应收到 ${f.path}');
      expect(link.files[f.path]!.length, expected.length, reason: f.path);
      expect(link.files[f.path], expected, reason: f.path);
    }

    // 消息序列：startGameTransfer → 分片/完成 → transfer_complete
    final List<String> stats =
        link.received.map((Map<String, dynamic> m) => m['stat'] as String).toList();
    expect(stats.first, 'startGameTransfer');
    expect(stats.last, 'transfer_complete');
    expect(stats.where((String s) => s == 'file_complete').length, 3);
    // 20000 字节 / 8KB = 3 片；另外两个小文件各 1 片
    final int chunkCount = stats.where((String s) => s == 'file_chunk').length;
    expect(chunkCount, greaterThanOrEqualTo(5));
  });

  test('增量：手环已有全部文件时只发 startGameTransfer + transfer_complete', () async {
    final List<BandGameFile> files = manifestOf(tempDir);
    await transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
    );
    expect(transfer.state.phase, GameTransferPhase.finished);

    link.received.clear();
    link.chunkMessages = 0;
    await transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
    );
    final List<String> stats =
        link.received.map((Map<String, dynamic> m) => m['stat'] as String).toList();
    expect(stats.contains('file_chunk'), isFalse, reason: '已有文件不应重传');
    expect(stats.contains('file_complete'), isFalse);
    expect(stats, <String>['startGameTransfer', 'transfer_complete']);
  });

  test('断线重连：第 2 个分片时掉线，重连后按 have 续传完成', () async {
    final List<BandGameFile> files = manifestOf(tempDir);
    link.failAfterChunks = 2;

    final bool ok = await transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
    );
    expect(ok, isTrue);
    expect(transfer.state.phase, GameTransferPhase.finished);
    expect(transfer.state.retries, greaterThanOrEqualTo(1));
    // 重连必须全量重建链路（对齐电子书 reconnect），不靠 probe 跳过
    expect(link.connectCalls, greaterThanOrEqualTo(2));
    expect(link.probeCalls, 0);
    // 所有文件最终完整
    for (final BandGameFile f in files) {
      final Uint8List expected = File('${tempDir.path}/${f.path}').readAsBytesSync();
      expect(link.files[f.path], expected, reason: f.path);
    }
    // 至少发了两次 startGameTransfer（重连续传会重发会话起始）
    final int starts = link.received
        .where((Map<String, dynamic> m) => m['stat'] == 'startGameTransfer')
        .length;
    expect(starts, greaterThanOrEqualTo(2));
  });

  test('存储不足：ready.usage 小于待传字节数时拒绝并报错', () async {
    final List<BandGameFile> files = manifestOf(tempDir);
    link.storageAvailable = 1024; // 1KB，远小于待传总量
    final bool ok = await transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
      onlyPaths: <String>{'bg/school.img'},
    );
    expect(ok, isFalse);
    expect(transfer.state.phase, GameTransferPhase.failed);
    expect(transfer.state.error, contains('存储空间不足'));
  });

  test('通用命令：get_game_files / get_storage_info / delete_game', () async {
    final List<BandGameFile> files = manifestOf(tempDir);
    await transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
    );

    final GameFilesStatus status = await transfer.fetchGameFiles('sample-game');
    expect(status.gameId, 'sample-game');
    expect(status.files.length, 3);
    expect(status.paths, containsAll(<String>['game.txt', 'scn/chunk001.txt', 'bg/school.img']));

    final Map<String, dynamic> storage = await transfer.fetchStorageInfo();
    expect(storage['product'], 'Xiaomi Smart Band 8 Pro');
    expect(storage['actualAvailable'], link.storageAvailable);

    final bool deleted = await transfer.deleteGame('sample-game');
    expect(deleted, isTrue);
    expect(link.files, isEmpty);
    expect(link.index, isEmpty);
  });

  test('进度同步：fetchProgress / pushProgress 往返', () async {
    await transfer.connect();
    final Map<String, dynamic> progress = await transfer.fetchProgress('sample-game');
    expect(progress['type'], 'game_progress');
    expect((progress['progress'] as Map<String, dynamic>)['scnId'], '001');

    final bool ok = await transfer.pushProgress(
      gameId: 'sample-game',
      progress: <String, dynamic>{'scnId': '002', 'lineIndex': 10, 'ts': 1, 'bookmarks': <int>[]},
      saves: <dynamic>[null, null],
    );
    expect(ok, isTrue);
  });

  test('取消传输：手环收到 cancel 后回到 ready 且不再发送分片', () async {
    link.replyDelay = const Duration(milliseconds: 5);
    final List<BandGameFile> files = manifestOf(tempDir);
    final Future<bool> running = transfer.sendGame(
      gameId: 'sample-game',
      title: '样例游戏',
      versionCode: 3,
      rootDir: tempDir.path,
      files: files,
    );
    // 等到进入分片阶段（startGameTransfer 的 ready 已回来）再取消
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await transfer.cancel();
    final bool ok = await running;
    expect(ok, isFalse);
    expect(
      transfer.state.phase,
      anyOf(GameTransferPhase.ready, GameTransferPhase.idle),
    );
  });
}
