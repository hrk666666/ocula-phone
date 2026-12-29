import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vn_phone/core/app/app_info.dart';
import 'package:vn_phone/core/app/app_state_providers.dart';
import 'package:vn_phone/core/app/app_state_store.dart';
import 'package:vn_phone/core/app/update_check.dart';
import 'package:vn_phone/core/markdown/markdown_view.dart';
import 'package:vn_phone/core/net/catalog.dart';
import 'package:vn_phone/core/net/mirror_pool.dart';
import 'package:vn_phone/core/net/network_providers.dart';
import 'package:vn_phone/core/net/notice.dart';
import 'package:vn_phone/features/about/about_page.dart';
import 'package:vn_phone/features/notice/notice_actions.dart';
import 'package:vn_phone/features/notice/notice_center_page.dart';
import 'package:vn_phone/features/notice/notice_detail_page.dart';
import 'package:vn_phone/features/notice/notice_dialog.dart';
import 'package:vn_phone/features/settings/settings_page.dart';
import 'package:vn_phone/features/shell/startup_gate.dart';

const AppRelease _newRelease = AppRelease(
  package: 'com.hrk.vn.band',
  versionName: '26.12.31',
  versionCode: 261231,
  url: 'https://pan.quark.cn/s/new-version',
  minSupportedVersionCode: 261222,
  notes: '## 新功能\n\n- 公告中心\n- **自动检查更新**',
  publishedAt: '2026-12-20',
);

const CatalogNotice _notice = CatalogNotice(
  id: 'launch',
  title: '发布公告',
  body: '## 欢迎\n\n正文里有 **粗体**、`代码` 与 [链接](https://example.com)。\n\n- 条目一\n- 条目二\n\n> 提示引用',
  publishedAt: '2026-12-20',
  level: NoticeLevel.important,
  pinned: true,
  buttons: <NoticeButton>[
    NoticeButton(
      label: '复制链接',
      action: NoticeAction.copy,
      url: 'https://pan.quark.cn/s/demo',
      style: 'tonal',
    ),
    NoticeButton(label: '我知道了', action: NoticeAction.dismiss, style: 'primary'),
  ],
);

CatalogSnapshot _snapshot({AppRelease? app, List<CatalogNotice> notices = const <CatalogNotice>[]}) {
  return CatalogSnapshot(
    catalog: Catalog(
      schema: 2,
      updated: '2026-12-20',
      games: const <CatalogGame>[],
      app: app,
      notices: notices,
    ),
    version: const CatalogVersion(v: 6, sha: 'abcdef1234567890'),
    fetchedAt: DateTime(2026, 12, 20),
  );
}

class _FakeCatalogNotifier extends CatalogNotifier {
  _FakeCatalogNotifier(this.snapshot);

  final CatalogSnapshot snapshot;

  @override
  Future<CatalogSnapshot> build() async => snapshot;

  @override
  Future<void> refresh() async {
    state = AsyncData<CatalogSnapshot>(snapshot);
  }
}

List<Override> _overrides({
  required CatalogSnapshot snapshot,
  required String rootDir,
}) {
  return <Override>[
    catalogProvider.overrideWith(() => _FakeCatalogNotifier(snapshot)),
    appStateStoreProvider
        .overrideWith((Ref ref) async => AppStateStore(rootDir: rootDir)),
  ];
}

void main() {
  group('Markdown 解析', () {
    test('块解析：标题、列表、引用、代码块、分隔线、段落合并', () {
      const String md = '## 标题\n\n第一行\n第二行\n\n- 无序项\n1. 有序项\n\n> 引用行\n\n```dart\nfinal a = 1;\n```\n\n---';
      final List<MdBlock> blocks = parseMarkdown(md);
      expect(blocks.map((MdBlock b) => b.type).toList(), <MdBlockType>[
        MdBlockType.heading,
        MdBlockType.paragraph,
        MdBlockType.listItem,
        MdBlockType.listItem,
        MdBlockType.quote,
        MdBlockType.code,
        MdBlockType.divider,
      ]);
      expect(blocks[0].level, 2);
      expect(blocks[0].text, '标题');
      expect(blocks[1].text, '第一行 第二行');
      expect(blocks[2].ordered, isFalse);
      expect(blocks[3].ordered, isTrue);
      expect(blocks[3].index, 1);
      expect(blocks[4].text, '引用行');
      expect(blocks[5].text, 'final a = 1;');
    });

    test('行内解析：粗体、斜体、删除线、代码、链接', () {
      final List<MdSpan> spans =
          parseInline('**粗** *斜* ~~删~~ `码` [点我](https://a.example/x)');
      expect(spans.any((MdSpan s) => s.text == '粗' && s.bold), isTrue);
      expect(spans.any((MdSpan s) => s.text == '斜' && s.italic), isTrue);
      expect(spans.any((MdSpan s) => s.text == '删' && s.strike), isTrue);
      expect(spans.any((MdSpan s) => s.text == '码' && s.code), isTrue);
      final MdSpan link = spans.firstWhere((MdSpan s) => s.isLink);
      expect(link.text, '点我');
      expect(link.url, 'https://a.example/x');
    });

    test('纯文本摘要去掉标记', () {
      final String plain = markdownToPlainText('## 标题\n\n**粗体**与[链接](https://a.example)');
      expect(plain.contains('#'), isFalse);
      expect(plain.contains('**'), isFalse);
      expect(plain.contains('https://'), isFalse);
      expect(plain, contains('标题'));
      expect(plain, contains('粗体与链接'));
    });

    testWidgets('MarkdownView 渲染块并回调链接点击', (WidgetTester tester) async {
      String? tapped;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MarkdownView(
            markdown: '## 小标题\n\n正文 **加粗** [去官网](https://example.com/a)',
            onLinkTap: (String url) => tapped = url,
          ),
        ),
      ));
      expect(find.textContaining('小标题', findRichText: true), findsOneWidget);
      expect(find.textContaining('加粗', findRichText: true), findsOneWidget);
      final RichText linkText = tester.widget<RichText>(
        find.byWidgetPredicate((Widget w) =>
            w is RichText && w.text.toPlainText().contains('去官网')),
      );
      // 点击链接片段（TapGestureRecognizer 挂在对应 TextSpan 上）
      TextSpan? target;
      linkText.text.visitChildren((InlineSpan span) {
        if (span is TextSpan && span.text == '去官网') target = span;
        return true;
      });
      expect(target?.recognizer, isNotNull);
      (target!.recognizer! as dynamic).onTap();
      expect(tapped, 'https://example.com/a');
    });
  });

  group('清单模型与更新决策', () {
    test('Catalog.parse 解析 app 与 notices', () {
      final Catalog catalog = Catalog.parse(jsonEncode(<String, dynamic>{
        'schema': 2,
        'updated': '2026-12-20',
        'games': <dynamic>[],
        'app': <String, dynamic>{
          'package': 'com.hrk.vn.band',
          'versionName': '26.12.23',
          'versionCode': 261223,
          'minSupportedVersionCode': 261222,
          'url': 'https://pan.quark.cn/s/x',
          'notes': '## 更新',
        },
        'notices': <dynamic>[
          <String, dynamic>{
            'id': 'n1',
            'title': '标题',
            'body': '正文',
            'publishedAt': '2026-12-20',
            'level': 'critical',
            'pinned': true,
            'minVersionCode': 261222,
            'maxVersionCode': 261224,
            'buttons': <dynamic>[
              <String, dynamic>{
                'label': '打开',
                'action': 'link',
                'url': 'https://pan.quark.cn/s/y',
                'style': 'primary',
              },
            ],
          },
        ],
      }));
      expect(catalog.app?.versionCode, 261223);
      expect(catalog.app?.versionName, '26.12.23');
      expect(catalog.app?.minSupportedVersionCode, 261222);
      expect(catalog.notices.single.id, 'n1');
      expect(catalog.notices.single.level, NoticeLevel.critical);
      expect(catalog.notices.single.pinned, isTrue);
      expect(catalog.notices.single.visibleFor(261222), isTrue);
      expect(catalog.notices.single.visibleFor(261225), isFalse);
      expect(catalog.notices.single.buttons.single.action, NoticeAction.link);
      expect(catalog.notices.single.buttons.single.url, 'https://pan.quark.cn/s/y');
    });

    test('老清单没有 app/notices 时保持兼容', () {
      final Catalog catalog = Catalog.parse(jsonEncode(<String, dynamic>{
        'schema': 2,
        'updated': '2026-12-19',
        'games': <dynamic>[],
      }));
      expect(catalog.app, isNull);
      expect(catalog.notices, isEmpty);
    });

    test('decideUpdate：无更新 / 有更新 / 忽略版本 / 强制更新', () {
      expect(decideUpdate(null, currentVersionCode: 261222).hasUpdate, isFalse);
      // 同版本无更新
      const AppRelease same = AppRelease(
        package: 'com.hrk.vn.band',
        versionName: '1.0.0',
        versionCode: 261222,
        url: 'https://pan.quark.cn/s/x',
      );
      expect(decideUpdate(same, currentVersionCode: 261222).hasUpdate, isFalse);
      // 新版本
      final UpdateDecision d1 =
          decideUpdate(_newRelease, currentVersionCode: 261222, skippedVersionCode: 0);
      expect(d1.hasUpdate, isTrue);
      expect(d1.mandatory, isFalse);
      // 已忽略同版本 → 不再提示
      expect(
        decideUpdate(_newRelease, currentVersionCode: 261222, skippedVersionCode: 261231)
            .hasUpdate,
        isFalse,
      );
      // 忽略的是更旧版本 → 仍提示
      expect(
        decideUpdate(_newRelease, currentVersionCode: 261222, skippedVersionCode: 261222)
            .hasUpdate,
        isTrue,
      );
      // 低于最低支持版本 → 强制更新，忽略无效
      const AppRelease minRequired = AppRelease(
        package: 'com.hrk.vn.band',
        versionName: '26.12.24',
        versionCode: 261224,
        url: 'https://pan.quark.cn/s/x',
        minSupportedVersionCode: 261223,
      );
      final UpdateDecision d2 = decideUpdate(minRequired,
          currentVersionCode: 261222, skippedVersionCode: 261224);
      expect(d2.hasUpdate, isTrue);
      expect(d2.mandatory, isTrue);
      // force 标记
      const AppRelease forced = AppRelease(
        package: 'com.hrk.vn.band',
        versionName: '26.12.23',
        versionCode: 261223,
        url: 'https://pan.quark.cn/s/x',
        force: true,
      );
      expect(
        decideUpdate(forced, currentVersionCode: 261222, skippedVersionCode: 261223)
            .mandatory,
        isTrue,
      );
    });

    test('AppInfo 版本与 pubspec.yaml 一致', () {
      final String pubspec = File('pubspec.yaml').readAsStringSync();
      final RegExpMatch? m =
          RegExp(r'^version:\s*(\S+)\+(\d+)\s*$', multiLine: true)
              .firstMatch(pubspec);
      expect(m, isNotNull, reason: 'pubspec.yaml 应有 version: x.y.z+N');
      expect(AppInfo.versionName, m!.group(1));
      expect(AppInfo.versionCode, int.parse(m.group(2)!));
    });
  });

  group('本地状态存储', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('vn_notice_state_');
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('默认值、写入与重读', () async {
      final AppStateStore store = AppStateStore(rootDir: temp.path);
      final AppState initial = await store.load();
      expect(initial.autoCheckUpdate, isTrue);
      expect(initial.noticeEnabled, isTrue);
      expect(initial.readNotices, isEmpty);
      expect(initial.skippedVersionCode, 0);

      await store.markRead('n1');
      await store.skipVersion(2);
      await store.setAutoCheck(false);
      await store.setNoticeEnabled(false);
      await store.snooze('n2', duration: const Duration(hours: 1));
      final DateTime at = DateTime(2026, 12, 20, 12);
      await store.touchLastCheck(at);

      final AppState reloaded = await AppStateStore(rootDir: temp.path).load();
      expect(reloaded.isRead('n1'), isTrue);
      expect(reloaded.skippedVersionCode, 2);
      expect(reloaded.autoCheckUpdate, isFalse);
      expect(reloaded.noticeEnabled, isFalse);
      expect(reloaded.isSnoozed('n2', DateTime.now()), isTrue);
      expect(reloaded.lastCheckAt, at.toUtc());
    });

    test('损坏的状态文件回退默认值', () async {
      final File file = File('${temp.path}/state/app_state.json');
      await file.create(recursive: true);
      await file.writeAsString('{oops');
      final AppState state = await AppStateStore(rootDir: temp.path).load();
      expect(state.autoCheckUpdate, isTrue);
      expect(state.readNotices, isEmpty);
    });

    test('pendingNotices：过滤已读/稍后提醒，置顶优先、日期倒序', () {
      const List<CatalogNotice> notices = <CatalogNotice>[
        CatalogNotice(id: 'old', title: '旧公告', body: 'b', publishedAt: '2026-12-01'),
        CatalogNotice(
            id: 'pinned',
            title: '置顶',
            body: 'b',
            publishedAt: '2026-11-01',
            pinned: true),
        CatalogNotice(id: 'new', title: '新公告', body: 'b', publishedAt: '2026-12-18'),
      ];
      final List<CatalogNotice> sorted = sortedNotices(notices, 1);
      expect(sorted.map((CatalogNotice n) => n.id).toList(),
          <String>['pinned', 'new', 'old']);

      final AppState state = AppState(
        readNotices: const <String>{'pinned'},
        snoozedUntil: <String, String>{
          'new': DateTime.now().toUtc().add(const Duration(hours: 2)).toIso8601String(),
        },
      );
      final List<CatalogNotice> pending =
          pendingNotices(notices, state, versionCode: 261222);
      expect(pending.map((CatalogNotice n) => n.id).toList(), <String>['old']);
      expect(unreadNoticeCount(notices, state, 1), 2);
      // 稍后提醒过期后重新进入待弹列表
      final List<CatalogNotice> later = pendingNotices(
        notices,
        state,
        versionCode: 261222,
        now: DateTime.now().add(const Duration(hours: 3)),
      );
      expect(later.map((CatalogNotice n) => n.id).toList(),
          <String>['new', 'old']);
    });
  });

  group('页面与弹窗', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('vn_notice_ui_');
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    String statePath() => '${temp.path}/state/app_state.json';

    bool stateContains(String fragment) {
      final File f = File(statePath());
      return f.existsSync() && f.readAsStringSync().contains(fragment);
    }

    Future<void> waitFor(WidgetTester tester, bool Function() done,
        {int maxRounds = 120}) async {
      for (int i = 0; i < maxRounds; i++) {
        if (done()) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump();
    }

    testWidgets('公告详情页：Markdown 正文、自定义按钮、进入即已读', (WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
            snapshot: _snapshot(notices: const <CatalogNotice>[_notice]),
            rootDir: temp.path),
        child: const MaterialApp(home: NoticeDetailPage(notice: _notice)),
      ));
      await waitFor(tester, () => find.text('发布公告').evaluate().isNotEmpty);

      expect(find.text('发布公告'), findsOneWidget);
      expect(find.text('置顶 · 2026-12-20'), findsOneWidget);
      expect(find.textContaining('欢迎', findRichText: true), findsOneWidget);
      expect(find.textContaining('条目一', findRichText: true), findsOneWidget);
      expect(find.byType(MarkdownView), findsOneWidget);
      expect(find.text('复制链接'), findsOneWidget);
      expect(find.text('我知道了'), findsOneWidget);

      // 进入详情页自动标记已读（postFrame → 写状态文件）
      await waitFor(tester, () => stateContains('"launch"'));
      final AppState state = await tester.runAsync(
        () => AppStateStore(rootDir: temp.path).load(),
      ) as AppState;
      expect(state.isRead('launch'), isTrue, reason: '进入详情页应自动标记已读');
    });

    testWidgets('关于页：展示版本与更新日志，可忽略/恢复版本', (WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
          snapshot: _snapshot(app: _newRelease),
          rootDir: temp.path,
        ),
        child: const MaterialApp(home: AboutPage(autoCheck: false)),
      ));
      await waitFor(
          tester, () => find.text('发现新版本 26.12.31').evaluate().isNotEmpty);

      expect(find.text('版本 26.12.30 (261230)'), findsOneWidget);
      expect(find.text('发现新版本 26.12.31'), findsOneWidget);
      expect(find.text('前往网盘下载'), findsOneWidget);
      expect(find.textContaining('新功能', findRichText: true), findsOneWidget);

      await tester.tap(find.text('忽略此版本'));
      await waitFor(tester, () => find.text('已忽略 26.12.31').evaluate().isNotEmpty);
      expect(find.text('前往网盘下载'), findsNothing);
      await waitFor(tester, () => stateContains('"skippedVersionCode":2'));

      await tester.tap(find.text('恢复更新提示'));
      await waitFor(
          tester, () => find.text('发现新版本 26.12.31').evaluate().isNotEmpty);
      await waitFor(tester, () => stateContains('"skippedVersionCode":0'));
    });

    testWidgets('关于页：自动检查开关写回本地状态', (WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
          snapshot: _snapshot(app: _newRelease),
          rootDir: temp.path,
        ),
        child: const MaterialApp(home: AboutPage(autoCheck: false)),
      ));
      await waitFor(tester, () => find.byType(Switch).evaluate().isNotEmpty);
      expect(find.text('自动检查更新'), findsWidgets);

      await tester.tap(find.byType(Switch).first);
      await waitFor(
        tester,
        () => tester.widget<Switch>(find.byType(Switch).first).value == false,
      );
      await waitFor(tester, () => stateContains('"autoCheckUpdate":false'));
    });

    testWidgets('关于页：手动检查更新成功并显示已是最新', (WidgetTester tester) async {
      const AppRelease same = AppRelease(
        package: 'com.hrk.vn.band',
        versionName: '1.0.0',
        versionCode: 261222,
        url: 'https://pan.quark.cn/s/current',
      );
      await tester.pumpWidget(ProviderScope(
        overrides:
            _overrides(snapshot: _snapshot(app: same), rootDir: temp.path),
        child: const MaterialApp(home: AboutPage(autoCheck: false)),
      ));
      await waitFor(
          tester, () => find.text('已是最新版本').evaluate().isNotEmpty);

      await tester.tap(find.text('检查更新'));
      await waitFor(
          tester, () => find.textContaining('上次检查：').evaluate().isNotEmpty);
      expect(find.text('已是最新版本'), findsOneWidget);
    });

    testWidgets('公告中心：更新横幅、公告列表与未读圆点', (WidgetTester tester) async {
      const CatalogNotice second = CatalogNotice(
        id: 'guide',
        title: '导入指南',
        body: '正文',
        publishedAt: '2026-12-18',
      );
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
          snapshot: _snapshot(
            app: _newRelease,
            notices: const <CatalogNotice>[_notice, second],
          ),
          rootDir: temp.path,
        ),
        child: const MaterialApp(home: NoticeCenterPage()),
      ));
      await waitFor(
          tester, () => find.text('发现新版本 26.12.31').evaluate().isNotEmpty);

      expect(find.text('公告与消息'), findsOneWidget);
      expect(find.text('发现新版本 26.12.31'), findsOneWidget);
      expect(find.text('前往网盘下载'), findsOneWidget);
      expect(find.text('发布公告'), findsOneWidget);
      expect(find.text('导入指南'), findsOneWidget);

      await tester.tap(find.text('导入指南'));
      await waitFor(
          tester, () => find.byType(NoticeDetailPage).evaluate().isNotEmpty);
    });

    testWidgets('公告弹窗：Markdown 正文与清单自定义按钮', (WidgetTester tester) async {
      NoticeActionResult? captured;
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(snapshot: _snapshot(), rootDir: temp.path),
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? child) {
                return Center(
                  child: FilledButton(
                    onPressed: () async {
                      captured = await showNoticeDialog(context, ref, _notice);
                    },
                    child: const Text('弹公告'),
                  ),
                );
              },
            ),
          ),
        ),
      ));
      await waitFor(tester, () => find.text('弹公告').evaluate().isNotEmpty);

      await tester.tap(find.text('弹公告'));
      await waitFor(tester, () => find.text('发布公告').evaluate().isNotEmpty);

      expect(find.text('发布公告'), findsOneWidget);
      expect(find.textContaining('欢迎', findRichText: true), findsOneWidget);
      expect(find.text('复制链接'), findsOneWidget);
      expect(find.text('我知道了'), findsOneWidget);

      // 自定义按钮样式：tonal → FilledButton.tonal，primary → FilledButton
      final Finder inDialog = find.byType(Dialog);
      expect(
        find.descendant(of: inDialog, matching: find.byType(FilledButton)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: inDialog, matching: find.byType(TextButton)),
        findsNothing,
      );

      await tester.tap(find.text('复制链接'));
      await waitFor(
          tester, () => find.text('链接已复制').evaluate().isNotEmpty);
      // copy 只提示不关闭弹窗，同时把公告标为已读
      expect(find.text('发布公告'), findsOneWidget);
      await waitFor(tester, () => stateContains('"launch"'));

      await tester.tap(find.text('我知道了'));
      await waitFor(tester, () => captured != null);
      expect(captured?.kind, NoticeActionKind.dismiss);
      await waitFor(
          tester, () => find.text('发布公告').evaluate().isEmpty);
    });

    testWidgets('公告弹窗：稍后提醒写入 snooze 且不算已读', (WidgetTester tester) async {
      const CatalogNotice snoozeNotice = CatalogNotice(
        id: 'snz',
        title: '稍后看',
        body: '正文',
        publishedAt: '2026-12-20',
        buttons: <NoticeButton>[
          NoticeButton(label: '稍后提醒', action: NoticeAction.snooze, style: 'tonal'),
          NoticeButton(
              label: '查看',
              action: NoticeAction.link,
              url: 'https://example.com',
              style: 'primary'),
        ],
      );
      NoticeActionResult? captured;
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(snapshot: _snapshot(), rootDir: temp.path),
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? child) {
                return Center(
                  child: FilledButton(
                    onPressed: () async {
                      captured = await showNoticeDialog(context, ref, snoozeNotice);
                    },
                    child: const Text('弹公告'),
                  ),
                );
              },
            ),
          ),
        ),
      ));
      await waitFor(tester, () => find.text('弹公告').evaluate().isNotEmpty);
      await tester.tap(find.text('弹公告'));
      await waitFor(tester, () => find.text('稍后看').evaluate().isNotEmpty);

      await tester.tap(find.text('稍后提醒'));
      await waitFor(tester, () => captured != null);
      expect(captured?.kind, NoticeActionKind.snooze);
      await waitFor(tester, () => stateContains('"snz"'));
      final AppState state = await tester.runAsync(
        () => AppStateStore(rootDir: temp.path).load(),
      ) as AppState;
      expect(state.isRead('snz'), isFalse);
      expect(state.isSnoozed('snz'), isTrue);
    });

    testWidgets('设置页：公告与更新入口显示未读与新版本角标', (WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
          snapshot: _snapshot(
              app: _newRelease, notices: const <CatalogNotice>[_notice]),
          rootDir: temp.path,
        ),
        child: const MaterialApp(home: Scaffold(body: SettingsPage())),
      ));
      await waitFor(tester,
          () => find.text('有 1 条未读公告').evaluate().isNotEmpty);

      expect(find.text('公告与消息'), findsOneWidget);
      expect(find.text('有 1 条未读公告'), findsOneWidget);
      expect(find.text('更新与关于'), findsOneWidget);
      expect(find.text('发现新版本 26.12.31'), findsOneWidget);
    });

    testWidgets('启动闸门：先弹未读公告，关闭后再弹非强制更新', (WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
          snapshot: _snapshot(
              app: _newRelease, notices: const <CatalogNotice>[_notice]),
          rootDir: temp.path,
        ),
        child: const MaterialApp(
          home: StartupGate(child: Scaffold(body: Center(child: Text('主页')))),
        ),
      ));
      // 700ms 定时器 + 状态加载：waitFor 每轮推进 60ms 假时钟
      await waitFor(
          tester, () => find.text('发布公告').evaluate().isNotEmpty);
      expect(find.text('发现新版本'), findsNothing);

      await tester.tap(find.text('我知道了'));
      await waitFor(
          tester, () => find.text('发现新版本').evaluate().isNotEmpty);
      await waitFor(
          tester, () => find.text('发布公告').evaluate().isEmpty);
      expect(find.text('v26.12.31'), findsOneWidget);
      expect(find.text('稍后'), findsOneWidget);
    });

    testWidgets('启动闸门：强制更新优先于公告且不可关闭', (WidgetTester tester) async {
      const AppRelease forced = AppRelease(
        package: 'com.hrk.vn.band',
        versionName: '26.12.31',
        versionCode: 261231,
        url: 'https://pan.quark.cn/s/forced',
        minSupportedVersionCode: 261231,
        notes: '## 必须升级',
      );
      await tester.pumpWidget(ProviderScope(
        overrides: _overrides(
          snapshot: _snapshot(
              app: forced, notices: const <CatalogNotice>[_notice]),
          rootDir: temp.path,
        ),
        child: const MaterialApp(
          home: StartupGate(child: Scaffold(body: Center(child: Text('主页')))),
        ),
      ));
      await waitFor(tester, () => find.text('必须更新').evaluate().isNotEmpty);

      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.text('必须更新'), findsOneWidget);
      expect(find.text('稍后'), findsNothing);
      expect(find.text('忽略此版本'), findsNothing);
      expect(find.text('发布公告'), findsNothing, reason: '强制更新时不应先弹公告');
      expect(find.text('前往网盘下载'), findsOneWidget);
    });
  });
}
