import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:vn_phone/core/net/cover_cache.dart';

void main() {
  late Directory dir;
  late CoverCache cache;
  late List<String> attempted;

  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cover_cache_test_');
    attempted = <String>[];
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  CoverCache buildCache({required Map<String, Uint8List> responses}) {
    return CoverCache(
      rootDir: dir,
      fetcher: (Uri uri) async {
        attempted.add(uri.toString());
        final Uint8List? body = responses[uri.toString()];
        if (body == null) throw const HttpException('404');
        return body;
      },
    );
  }

  test('keyFor 稳定且与字符串 hashCode 无关', () {
    final String a = CoverCache.keyFor('games/wuxian/cover.f2ff8505.webp');
    final String b = CoverCache.keyFor('games/wuxian/cover.f2ff8505.webp');
    final String c = CoverCache.keyFor('games/other/cover.f2ff8505.webp');
    expect(a, b);
    expect(a.length, 16);
    expect(a, isNot(c));
  });

  test('未命中时下载并落盘，随后命中缓存', () async {
    cache = buildCache(responses: <String, Uint8List>{
      'https://a/cover.webp': bytes('image-v1'),
    });
    final File? first = await cache.refresh(
      sourcePath: 'games/wuxian/cover.webp',
      label: '雾线',
      uris: <Uri>[Uri.parse('https://a/cover.webp')],
    );
    expect(first, isNotNull);
    expect(await first!.readAsString(), 'image-v1');

    final String key = CoverCache.keyFor('games/wuxian/cover.webp');
    expect(cache.cached(key)?.path, first.path);

    final List<CoverCacheEntry> entries = await cache.entries();
    expect(entries, hasLength(1));
    expect(entries.first.label, '雾线');
    expect(entries.first.bytes, bytes('image-v1').length);
  });

  test('命中缓存时仍能后台静默替换为新图', () async {
    cache = buildCache(responses: <String, Uint8List>{
      'https://a/cover.webp': bytes('v1'),
    });
    await cache.refresh(
      sourcePath: 'games/x/cover.webp',
      label: 'X',
      uris: <Uri>[Uri.parse('https://a/cover.webp')],
    );

    // 更换下载结果，模拟清单更新后的新图。
    cache = buildCache(responses: <String, Uint8List>{
      'https://a/cover.webp': bytes('v2-new'),
    });
    final File? updated = await cache.refresh(
      sourcePath: 'games/x/cover.webp',
      label: 'X',
      uris: <Uri>[Uri.parse('https://a/cover.webp')],
    );
    expect(await updated!.readAsString(), 'v2-new');
  });

  test('首个镜像失败时自动回退到下一个', () async {
    cache = buildCache(responses: <String, Uint8List>{
      'https://bad/cover.webp': bytes(''),
      'https://good/cover.webp': bytes('ok'),
    });
    final File? f = await cache.refresh(
      sourcePath: 'games/y/cover.webp',
      label: 'Y',
      uris: <Uri>[
        Uri.parse('https://bad/cover.webp'),
        Uri.parse('https://good/cover.webp'),
      ],
    );
    expect(f, isNotNull);
    expect(attempted, <String>[
      'https://bad/cover.webp',
      'https://good/cover.webp',
    ]);
  });

  test('全部镜像失败时保留旧缓存不被破坏', () async {
    cache = buildCache(responses: <String, Uint8List>{
      'https://a/cover.webp': bytes('keep-me'),
    });
    await cache.refresh(
      sourcePath: 'games/z/cover.webp',
      label: 'Z',
      uris: <Uri>[Uri.parse('https://a/cover.webp')],
    );
    final String key = CoverCache.keyFor('games/z/cover.webp');

    cache = buildCache(responses: <String, Uint8List>{});
    final File? failed = await cache.refresh(
      sourcePath: 'games/z/cover.webp',
      label: 'Z',
      uris: <Uri>[Uri.parse('https://fail/cover.webp')],
    );
    expect(failed, isNull);
    expect(cache.cached(key), isNotNull);
    expect(await cache.cached(key)!.readAsString(), 'keep-me');
  });

  test('单项删除只移除目标，全部清空移除所有', () async {
    cache = buildCache(responses: <String, Uint8List>{
      'https://a/1.webp': bytes('one'),
      'https://a/2.webp': bytes('two'),
    });
    await cache.refresh(
        sourcePath: 'g/1.webp', label: '一', uris: <Uri>[Uri.parse('https://a/1.webp')]);
    await cache.refresh(
        sourcePath: 'g/2.webp', label: '二', uris: <Uri>[Uri.parse('https://a/2.webp')]);
    expect(await cache.entries(), hasLength(2));

    await cache.clearOne(CoverCache.keyFor('g/1.webp'));
    final List<CoverCacheEntry> afterOne = await cache.entries();
    expect(afterOne, hasLength(1));
    expect(afterOne.first.label, '二');

    await cache.clearAll();
    expect(await cache.entries(), isEmpty);
    expect(await cache.totalBytes(), 0);
  });

  test('并发刷新同一 key 合并为一次下载', () async {
    int calls = 0;
    cache = CoverCache(
      rootDir: dir,
      fetcher: (Uri uri) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return bytes('merged');
      },
    );
    final List<Future<File?>> futures = <Future<File?>>[
      for (int i = 0; i < 5; i++)
        cache.refresh(
          sourcePath: 'g/same.webp',
          label: '同',
          uris: <Uri>[Uri.parse('https://a/same.webp')],
        ),
    ];
    final List<File?> results = await Future.wait(futures);
    expect(calls, 1);
    expect(results.every((File? f) => f != null), isTrue);
  });

  test('meta 损坏时条目仍按裸文件计入', () async {
    cache = buildCache(responses: <String, Uint8List>{
      'https://a/x.webp': bytes('x'),
    });
    await cache.refresh(
        sourcePath: 'g/x.webp', label: 'X', uris: <Uri>[Uri.parse('https://a/x.webp')]);
    final String key = CoverCache.keyFor('g/x.webp');
    await cache.metaFor(key).writeAsString('not-json');
    final List<CoverCacheEntry> entries = await cache.entries();
    expect(entries, hasLength(1));
    expect(entries.first.key, key);
  });
}
