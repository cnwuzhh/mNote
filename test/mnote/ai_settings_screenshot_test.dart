import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/mnote/ai/ai_config.dart';
import 'package:saber/mnote/ai/ai_settings_page.dart';
import 'package:saber/mnote/ai/nc_files.dart';

/// Renders the AI 服务 page to test/mnote/screenshots/ai_*.png for comparing
/// with design/ai-settings-v1. Run with:
///   MNOTE_SCREENSHOTS=1 flutter test --update-goldens test/mnote/ai_settings_screenshot_test.dart
Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    if (File(p).existsSync())
      loader.addFont(
        Future.value(ByteData.sublistView(File(p).readAsBytesSync())),
      );
  }
  await loader.load();
}

AiConfig _two() {
  final c = AiConfig(
    providers: [
      AiProvider(
        id: 'tencent',
        name: '腾讯 TokenHub · DeepSeek Flash',
        baseUrl: 'https://tokenhub.tencentmaas.com/v1',
        apiKey: 'sk-demo-7Q2c',
        model: 'deepseek/deepseek-flash',
        lastOk: true,
        lastMs: 3100,
      ),
      AiProvider(
        id: 'ark',
        name: '火山方舟 · ark-code-latest',
        baseUrl: 'https://ark.cn-beijing.volces.com/api/coding/v3',
        apiKey: 'ark-demo-m81F',
        model: 'ark-code-latest',
        lastOk: true,
        lastMs: 5400,
      ),
    ],
    defaultId: 'tencent',
    fallbackId: 'ark',
  );
  return c;
}

class _Nc implements NcFileSource {
  @override
  bool get loggedIn => true;
  @override
  Future<List<NcEntry>> list(String folder) async => folder == '/'
      ? const [
          NcEntry(path: '/Documents', name: 'Documents', isFolder: true),
          NcEntry(path: '/mNote配置', name: 'mNote配置', isFolder: true),
          NcEntry(path: '/Photos', name: 'Photos', isFolder: true),
        ]
      : [
          NcEntry(
            path: '/mNote配置/ai_providers.json',
            name: 'ai_providers.json',
            isFolder: false,
            size: 1024,
            modified: DateTime.now(),
          ),
          NcEntry(
            path: '/mNote配置/ai_providers_old.json',
            name: 'ai_providers_old.json',
            isFolder: false,
            size: 920,
            modified: DateTime(2026, 10, 3),
          ),
          const NcEntry(
            path: '/mNote配置/说明.txt',
            name: '说明.txt',
            isFolder: false,
            size: 20,
          ),
        ];
  @override
  Future<String> read(String path) async => '';
}

void main() {
  for (final v in [
    'list',
    'empty',
    'edit-fail',
    'delete-only',
    'ncbrowse',
    'preview-merge',
  ]) {
    testWidgets(
      'ai settings screenshot $v',
      skip: Platform.environment['MNOTE_SCREENSHOTS'] != '1',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.runAsync(() async {
          const noto = '/usr/share/fonts/opentype/noto';
          final mat =
              '${Platform.environment['FLUTTER_ROOT'] ?? 'submodules/flutter'}/bin/cache/artifacts/material_fonts';
          await _loadFont('Roboto', [
            '$noto/NotoSansCJK-Regular.ttc',
            '$noto/NotoSansCJK-Bold.ttc',
          ]);
          await _loadFont('Noto Serif CJK SC', [
            '$noto/NotoSerifCJK-Regular.ttc',
            '$noto/NotoSerifCJK-Bold.ttc',
          ]);
          await _loadFont('monospace', [
            '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
          ]);
          await _loadFont('MaterialIcons', ['$mat/MaterialIcons-Regular.otf']);
        });
        final cfg = v == 'empty' ? null : _two();
        if (v == 'delete-only') cfg!.remove('ark');
        aiConfigStore = MemoryAiConfigStore(cfg);
        ncFiles = _Nc();
        testAiProvider = (p) async =>
            (ok: false, ms: 800, error: '找不到模型「${p.model}」（404）');
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(fontFamily: 'Roboto'),
            home: const AiSettingsPage(),
          ),
        );
        await tester.pumpAndSettle();

        switch (v) {
          case 'edit-fail':
            await tester.tap(find.byKey(const ValueKey('ai-add')).first);
            await tester.pumpAndSettle();
            await tester.enterText(
              find.byKey(const ValueKey('ai-f-name')),
              '硅基流动 · Qwen2.5 72B',
            );
            await tester.enterText(
              find.byKey(const ValueKey('ai-f-url')),
              'https://api.siliconflow.cn/v1',
            );
            await tester.enterText(
              find.byKey(const ValueKey('ai-f-key')),
              'sk-sf-demo-8kq1',
            );
            await tester.enterText(
              find.byKey(const ValueKey('ai-f-model')),
              'Qwen/Qwen2.5-72B-Instruct',
            );
            await tester.tap(find.byKey(const ValueKey('ai-f-test-save')));
            await tester.pumpAndSettle();
          case 'delete-only':
            await tester.tap(find.byKey(const ValueKey('ai-more-tencent')));
            await tester.pumpAndSettle();
            await tester.tap(find.text('删除').last);
            await tester.pumpAndSettle();
          case 'ncbrowse':
            await tester.tap(find.byKey(const ValueKey('ai-import')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const ValueKey('ai-import-nc')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const ValueKey('nc-entry-mNote配置')));
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('nc-entry-ai_providers.json')),
            );
            await tester.pumpAndSettle();
          case 'preview-merge':
            final dynamic page = tester.state(find.byType(AiSettingsPage));
            page.importText(
              '{"default":"x1","fallback":"x2","providers":[{"id":"x1","name":"腾讯 TokenHub · DeepSeek Flash","baseUrl":"https://tokenhub.tencentmaas.com/v1","apiKey":"sk-demo-Xk9d","model":"deepseek/deepseek-flash"},{"id":"x2","name":"腾讯 TokenHub · DeepSeek Pro","baseUrl":"https://tokenhub.tencentmaas.com/v1","apiKey":"sk-demo2-Xk9d","model":"deepseek/deepseek-pro"}]}',
              'ai_providers.json',
            );
            await tester.pumpAndSettle();
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('screenshots/ai_$v.png'),
        );
        aiConfigStore = AiConfigStore();
      },
    );
  }
}
