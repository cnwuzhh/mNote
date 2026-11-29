import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/mnote/ai/ai_config.dart';
import 'package:saber/mnote/ai/ai_settings_page.dart';
import 'package:saber/mnote/ai/nc_files.dart';

AiProvider _p(
  String id,
  String name, {
  String url = 'https://tokenhub.tencentmaas.com/v1',
  String model = 'deepseek/deepseek-flash',
  String key = 'sk-aaaa1111',
}) => AiProvider(id: id, name: name, baseUrl: url, apiKey: key, model: model);

AiConfig _two() => AiConfig(
  providers: [
    _p('tencent', '腾讯 TokenHub · DeepSeek Flash', key: 'sk-tencent-7Q2c'),
    _p(
      'ark',
      '火山方舟 · ark-code-latest',
      url: 'https://ark.cn-beijing.volces.com/api/coding/v3',
      model: 'ark-code-latest',
      key: 'ark-m81F',
    ),
  ],
  defaultId: 'tencent',
  fallbackId: 'ark',
);

String _file(List<Map<String, Object>> ps, {String? def, String? fb}) =>
    jsonEncode({'default': ?def, 'fallback': ?fb, 'providers': ps});

class _FakeNc implements NcFileSource {
  new({this.loggedIn = true});
  @override
  bool loggedIn;
  final reads = <String>[];
  @override
  Future<List<NcEntry>> list(String folder) async => switch (folder) {
    '/' => const [
      NcEntry(path: '/Documents', name: 'Documents', isFolder: true),
      NcEntry(path: '/mNote配置', name: 'mNote配置', isFolder: true),
    ],
    '/mNote配置' => const [
      NcEntry(
        path: '/mNote配置/ai_providers.json',
        name: 'ai_providers.json',
        isFolder: false,
        size: 1024,
      ),
      NcEntry(
        path: '/mNote配置/说明.txt',
        name: '说明.txt',
        isFolder: false,
        size: 20,
      ),
    ],
    _ => const [],
  };
  @override
  Future<String> read(String path) async {
    reads.add(path);
    return _file([
      {
        'id': 'pro',
        'name': '腾讯 TokenHub · DeepSeek Pro',
        'baseUrl': 'https://tokenhub.tencentmaas.com/v1',
        'apiKey': 'sk-new-Xk9d',
        'model': 'deepseek/deepseek-pro',
      },
    ]);
  }
}

void main() {
  group('config editing rules', () {
    test(
      'addresses: trailing /chat/completions and slashes go; only http(s)',
      () {
        expect(
          AiProvider.normalizeBaseUrl(
            ' https://api.x.cn/v1/chat/completions/ ',
          ),
          'https://api.x.cn/v1',
        );
        expect(
          AiProvider.normalizeBaseUrl('https://api.x.cn/v1///'),
          'https://api.x.cn/v1',
        );
        expect(AiProvider.checkBaseUrl('ftp://x.cn/v1'), '只支持 http / https');
        expect(AiProvider.checkBaseUrl('not a url'), isNotNull);
        expect(AiProvider.checkBaseUrl(''), '请填写地址');
        expect(AiProvider.checkBaseUrl('http://localhost:8080/v1'), isNull);
      },
    );

    test('the first service becomes default; ids stay unique', () {
      final c = AiConfig.empty();
      final a = c.add(_p('', 'My Service'));
      final b = c.add(_p('', 'My Service'));
      expect(c.defaultId, a.id);
      expect(a.id, isNot(b.id));
    });

    test(
      'deleting the default promotes the backup; deleting the last leaves none',
      () {
        final c = _two();
        expect(c.successorOf('tencent')?.id, 'ark');
        c.remove('tencent');
        expect(c.defaultId, 'ark');
        expect(c.fallbackId, isNull);
        c.remove('ark');
        expect(c.providers, isEmpty);
        expect(c.defaultId, '');
      },
    );

    test('making the backup the default swaps them', () {
      final c = _two()..setDefault('ark');
      expect((c.defaultId, c.fallbackId), ('ark', 'tencent'));
      c.setFallback('ark'); // the default cannot be its own backup
      expect(c.fallbackId, 'tencent');
    });

    test('merge: same address+model overwrites name and Key; same name only is added renamed; defaults kept', () {
      final c = _two();
      final file = AiConfig.parse(
        _file(
          [
            {
              'id': 'x1',
              'name': '腾讯（新 Key）',
              'baseUrl': 'https://tokenhub.tencentmaas.com/v1/',
              'apiKey': 'sk-rotated-9999',
              'model': 'deepseek/deepseek-flash',
            },
            {
              'id': 'x2',
              'name': '火山方舟 · ark-code-latest',
              'baseUrl': 'https://ark.cn-beijing.volces.com/api/v3',
              'apiKey': 'k2',
              'model': 'doubao',
            },
            {
              'id': 'x3',
              'name': '新服务',
              'baseUrl': 'https://api.siliconflow.cn/v1',
              'apiKey': 'k3',
              'model': 'Qwen/Qwen2.5-72B-Instruct',
            },
          ],
          def: 'x3',
          fb: 'x2',
        ),
      );
      final plan = c.planImport(file, replace: false);
      expect(plan.rows.map((r) => r.action), [
        ImportAction.overwrite,
        ImportAction.addRenamed,
        ImportAction.add,
      ]);
      expect(plan.rows[0].target!.id, 'tencent');
      final touched = c.applyImport(plan);
      expect(c.providers, hasLength(4));
      expect(c.provider('tencent')!.apiKey, 'sk-rotated-9999');
      expect(c.provider('tencent')!.name, '腾讯（新 Key）');
      expect(
        c.providers.map((p) => p.name),
        contains('火山方舟 · ark-code-latest（导入）'),
      );
      expect(
        (c.defaultId, c.fallbackId),
        ('tencent', 'ark'),
        reason: 'merge keeps current default / backup',
      );
      expect(touched, hasLength(3));
    });

    test(
      'replace: only the file’s services, with the file’s default / backup',
      () {
        final c = _two();
        final file = AiConfig.parse(
          _file(
            [
              {
                'id': 'a',
                'name': 'A',
                'baseUrl': 'https://a.cn/v1',
                'apiKey': 'ka',
                'model': 'm',
              },
              {
                'id': 'b',
                'name': 'B',
                'baseUrl': 'https://b.cn/v1',
                'apiKey': 'kb',
                'model': 'm',
              },
            ],
            def: 'b',
            fb: 'a',
          ),
        );
        final plan = c.planImport(file, replace: true);
        expect(
          plan.rows.where((r) => r.action == ImportAction.remove),
          hasLength(2),
        );
        c.applyImport(plan);
        expect(c.providers.map((p) => p.id), ['a', 'b']);
        expect((c.defaultId, c.fallbackId), ('b', 'a'));
      },
    );

    test('the last test result is kept with the config', () {
      final c = _two();
      c.provider('ark')!
        ..lastOk = false
        ..lastMs = 900
        ..lastError = 'API Key 无效或没有权限（401）';
      final back = AiConfig.parse(c.encode());
      expect(back.provider('ark')!.lastError, 'API Key 无效或没有权限（401）');
      expect(back.provider('ark')!.lastOk, isFalse);
    });
  });

  group('AI 服务 page', () {
    late MemoryAiConfigStore store;
    late List<String> tested;
    var nextResult = (ok: true, ms: 3100, error: null as String?);

    setUp(() {
      store = MemoryAiConfigStore();
      aiConfigStore = store;
      tested = [];
      nextResult = (ok: true, ms: 3100, error: null);
      testAiProvider = (p) async {
        tested.add(p.name);
        return nextResult;
      };
      ncFiles = _FakeNc();
    });
    tearDown(() => aiConfigStore = AiConfigStore());

    Future<void> open(WidgetTester tester, [AiConfig? c]) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      store.config = c;
      await tester.pumpWidget(const MaterialApp(home: AiSettingsPage()));
      await tester.pumpAndSettle();
    }

    Future<void> fill(
      WidgetTester tester, {
      String name = '硅基流动 · Qwen2.5 72B',
      String url = 'https://api.siliconflow.cn/v1',
      String key = 'sk-sf-8kq1',
      String model = 'Qwen/Qwen2.5-72B-Instruct',
    }) async {
      await tester.enterText(find.byKey(const ValueKey('ai-f-name')), name);
      await tester.enterText(find.byKey(const ValueKey('ai-f-url')), url);
      await tester.enterText(find.byKey(const ValueKey('ai-f-key')), key);
      await tester.enterText(find.byKey(const ValueKey('ai-f-model')), model);
      await tester.pump();
    }

    testWidgets('empty → 添加服务 → 测试并保存 → card with 默认 and the test result', (
      tester,
    ) async {
      await open(tester);
      expect(find.byKey(const ValueKey('ai-empty')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-add')));
      await tester.pumpAndSettle();
      await fill(tester, url: 'https://api.siliconflow.cn/v1/chat/completions');
      expect(find.textContaining('已去掉末尾的 /chat/completions'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-f-test-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-edit-panel')), findsNothing);
      final saved = store.config!.providers.single;
      expect(saved.baseUrl, 'https://api.siliconflow.cn/v1');
      expect(saved.apiKey, 'sk-sf-8kq1');
      expect(find.text('硅基流动 · Qwen2.5 72B'), findsOneWidget);
      expect(
        find.byKey(ValueKey('ai-badge-default-${saved.id}')),
        findsOneWidget,
      );
      expect(find.text('Key ••••8kq1', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('上次测试响应 3.1 秒', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('sk-sf-8kq1'),
        findsNothing,
        reason: 'never the whole key',
      );
    });

    testWidgets('a failing test shows the reason; 仍然保存 keeps it as 不可用', (
      tester,
    ) async {
      await open(tester);
      nextResult = (
        ok: false,
        ms: 800,
        error: '找不到模型「Qwen/Qwen2.5-72B-Instruct」（404）',
      );
      await tester.tap(find.byKey(const ValueKey('ai-add')));
      await tester.pumpAndSettle();
      await fill(tester);
      await tester.tap(find.byKey(const ValueKey('ai-f-test-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-edit-failure')), findsOneWidget);
      expect(find.textContaining('（404）'), findsOneWidget);
      expect(find.text('重新测试'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-f-save-anyway')));
      await tester.pumpAndSettle();
      final id = store.config!.providers.single.id;
      expect(find.text('● 不可用'), findsOneWidget);
      expect(find.byKey(ValueKey('ai-error-$id')), findsOneWidget);
    });

    testWidgets(
      'missing fields and bad addresses are marked; nothing is saved',
      (tester) async {
        await open(tester);
        await tester.tap(find.byKey(const ValueKey('ai-add')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('ai-f-url')),
          'ftp://x.cn',
        );
        await tester.tap(find.byKey(const ValueKey('ai-f-test-save')));
        await tester.pumpAndSettle();
        expect(find.text('有 4 项需要修改'), findsOneWidget);
        expect(find.text('只支持 http / https'), findsOneWidget);
        expect(tested, isEmpty);
        expect(store.config, isNull);
      },
    );

    testWidgets('editing keeps the saved Key unless 更换 Key', (tester) async {
      await open(tester, _two());
      await tester.tap(find.byKey(const ValueKey('ai-edit-tencent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-f-key-masked')), findsOneWidget);
      expect(find.text('••••7Q2c'), findsWidgets);
      await tester.enterText(find.byKey(const ValueKey('ai-f-name')), '腾讯（改名）');
      await tester.tap(find.byKey(const ValueKey('ai-f-test-save')));
      await tester.pumpAndSettle();
      expect(store.config!.provider('tencent')!.name, '腾讯（改名）');
      expect(store.config!.provider('tencent')!.apiKey, 'sk-tencent-7Q2c');
    });

    testWidgets(
      'deleting the default says who takes over; deleting the only one warns',
      (tester) async {
        await open(tester, _two());
        await tester.tap(find.byKey(const ValueKey('ai-more-tencent')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除').last);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('默认服务将改为「火山方舟 · ark-code-latest」'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('ai-delete-ok')));
        await tester.pumpAndSettle();
        expect(store.config!.defaultId, 'ark');
        expect(
          find.byKey(const ValueKey('ai-badge-default-ark')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('ai-more-ark')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('这是唯一的 AI 服务'), findsOneWidget);
        expect(find.text('仍然删除'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('ai-delete-ok')));
        await tester.pumpAndSettle();
        expect(store.config, isNull, reason: 'nothing left: config cleared');
        expect(find.byKey(const ValueKey('ai-empty')), findsOneWidget);
      },
    );

    testWidgets('import preview: merge rows, then replace, then a bad file', (
      tester,
    ) async {
      await open(tester, _two());
      final dynamic page = tester.state(find.byType(AiSettingsPage));
      final text = _file(
        [
          {
            'id': 'x1',
            'name': '腾讯 TokenHub · DeepSeek Flash',
            'baseUrl': 'https://tokenhub.tencentmaas.com/v1',
            'apiKey': 'sk-rot-Xk9d',
            'model': 'deepseek/deepseek-flash',
          },
          {
            'id': 'x2',
            'name': '腾讯 TokenHub · DeepSeek Pro',
            'baseUrl': 'https://tokenhub.tencentmaas.com/v1',
            'apiKey': 'sk-pro-Xk9d',
            'model': 'deepseek/deepseek-pro',
          },
        ],
        def: 'x1',
        fb: 'x2',
      );
      page.importText(text, 'ai_providers.json');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-import-preview')), findsOneWidget);
      expect(find.text('将覆盖'), findsOneWidget);
      expect(find.text('新增'), findsOneWidget);
      expect(find.textContaining('保持你现在的设置不变'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-import-ok')));
      await tester.pumpAndSettle();
      expect(store.config!.providers, hasLength(3));
      expect(store.config!.provider('tencent')!.apiKey, 'sk-rot-Xk9d');
      expect(
        (store.config!.defaultId, store.config!.fallbackId),
        ('tencent', 'ark'),
      );
      expect(tested, hasLength(2), reason: 'imported services are tested once');

      page.importText(text, 'ai_providers.json');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-replace')));
      await tester.pumpAndSettle();
      expect(find.text('将删除'), findsNWidgets(3));
      expect(find.text('替换并导入'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-import-ok')));
      await tester.pumpAndSettle();
      expect(store.config!.providers.map((p) => p.id), ['x1', 'x2']);
      expect((store.config!.defaultId, store.config!.fallbackId), ('x1', 'x2'));

      page.importText(
        '{"providers": [{"id": "x", "baseUrl": "https://a.cn/v1", "model": "m"}]}',
        'bad.json',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-badfile')), findsOneWidget);
      expect(find.textContaining('缺少 apiKey'), findsOneWidget);
    });

    testWidgets('Nextcloud: not logged in asks to log in', (tester) async {
      ncFiles = _FakeNc(loggedIn: false);
      await open(tester, _two());
      await tester.tap(find.byKey(const ValueKey('ai-import')));
      await tester.pumpAndSettle();
      expect(find.text('需要先登录 Nextcloud'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-import-nc')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-nc-login')), findsOneWidget);
    });

    testWidgets(
      'Nextcloud: browse into a folder, only .json can be picked, preview',
      (tester) async {
        final nc = _FakeNc();
        ncFiles = nc;
        await open(tester, _two());
        await tester.tap(find.byKey(const ValueKey('ai-import')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('ai-import-nc')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('nc-browse')), findsOneWidget);
        expect(find.textContaining('明文存放'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('nc-entry-mNote配置')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ListTile>(find.byKey(const ValueKey('nc-entry-说明.txt')))
              .enabled,
          isFalse,
        );
        expect(find.text('不是 .json，不能导入'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('nc-import')))
              .onPressed,
          isNull,
        );
        await tester.tap(
          find.byKey(const ValueKey('nc-entry-ai_providers.json')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('nc-import')));
        await tester.pumpAndSettle();
        expect(nc.reads, ['/mNote配置/ai_providers.json']);
        expect(find.byKey(const ValueKey('ai-import-preview')), findsOneWidget);
        expect(find.text('新增'), findsOneWidget);
      },
    );
  });
}
