import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/mnote/ai/ai_client.dart';
import 'package:saber/mnote/ai/ai_config.dart';
import 'package:saber/mnote/ai/ai_settings_page.dart';
import 'package:saber/mnote/dict/dict_file.dart';
import 'package:saber/mnote/dict/dictionary.dart';
import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/reader/workspace_page.dart';
import 'package:saber/mnote/store/study_store.dart';
import 'package:saber/mnote/theme/mnote_theme.dart';

/// 「翻译」 on a single word: the offline dictionary answers at once, without
/// AI; sentences still go to AI.
void main() {
  late HttpServer server;
  late List<String> requests;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests.add(await utf8.decodeStream(req));
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      req.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': '这里指模型做出的选择。'},
            },
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await req.response.close();
    });
  });
  tearDownAll(() => server.close(force: true));

  testWidgets(
    'single words from the dictionary; context and AI on request; sentences via AI',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      requests = [];
      final files = <String, Future<DictFile>>{};
      Dictionary.instance = Dictionary(
        open: (n) => files[n] ??= DictFile.fromFiles(
          'assets/dict/$n.idx',
          'assets/dict/$n.dat',
        ),
      );
      addTearDown(() => Dictionary.instance = Dictionary());
      aiHttpClientFactory = () =>
          HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp());
      addTearDown(() => aiHttpClientFactory = HttpClient.new);
      aiConfigStore = MemoryAiConfigStore(
        AiConfig(
          providers: [
            AiProvider(
              id: 'a',
              name: 'Fake',
              baseUrl: 'http://127.0.0.1:${server.port}/v1',
              apiKey: 'k',
              model: 'm',
            ),
          ],
          defaultId: 'a',
        ),
      );
      addTearDown(() => aiConfigStore = AiConfigStore());

      late Directory dir;
      late StudyStore store;
      late StudySet set;
      late StudyDoc doc;
      await tester.runAsync(() async {
        await pdfrxInitialize();
        dir = Directory.systemTemp.createTempSync('mnote_dict_ws');
        store = await StudyStore.open(dir);
        set = await store.createSet('S');
        doc = await store.importPdf(
          set,
          'test/samples/usecases/arxiv-2610.18579v1.pdf',
          pageCount: 33,
        );
      });
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MnoteThemed(
            child: WorkspacePage(store: store, set: set, doc: doc),
          ),
        ),
      );
      Future<void> frames([int n = 6]) async {
        for (var i = 0; i < n; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      final controller = tester
          .widget<PdfViewer>(find.byType(PdfViewer))
          .controller!;
      for (var i = 0; i < 40 && !controller.isReady; i++) {
        await frames(1);
      }
      await frames(4);
      final dynamic ws = tester.state(find.byType(WorkspacePage));

      // 1) One English word, AI switched off for this set: the dictionary answers.
      set.aiDisabled = true;
      final AiNote word = await tester.runAsync(
        () async => await ws.translateOrLookUp(
          const [PageRect(1, 380, 560, 440, 548)],
          'decisions',
          pageText: 'many wrong decisions',
          context: 'Most wrong decisions follow correct reading.',
        ) as AiNote,
      ) as AiNote;
      await frames(4);
      expect(word.dict, isNotNull);
      expect(find.byKey(const ValueKey('dict-headword')), findsOneWidget);
      expect(find.text('decision'), findsOneWidget);
      expect(find.text('decisions 是 decision 的复数'), findsOneWidget);
      expect(find.text('离线词典 · ECDICT'), findsOneWidget);
      expect(find.textContaining('AI 生成'), findsNothing);
      expect(requests, isEmpty, reason: 'no AI for a dictionary word');
      set.aiDisabled = false;

      // 2) 结合上下文解释: an explain note asking for the meaning in this sentence.
      await tester.tap(find.byKey(const ValueKey('dict-context')));
      for (var i = 0; i < 30 && requests.isEmpty; i++) {
        await frames(1);
      }
      await frames(6);
      final explain = set.aiNotes.where((n) => n.kind == AiNote.explain).single;
      expect(explain.source, 'decisions');
      expect(requests.single, contains('词：decisions'));
      expect(
        requests.single,
        contains('Most wrong decisions follow correct reading.'),
      );
      expect(explain.result, '这里指模型做出的选择。');

      // 3) A Japanese word with only English meanings: 用 AI 译成中文.
      final AiNote ja = await tester.runAsync(
        () async => await ws.translateOrLookUp(
          const [PageRect(1, 380, 520, 440, 508)],
          '実験',
          pageText: 'この実験では',
        ) as AiNote,
      ) as AiNote;
      await frames(4);
      expect(ja.dict, isNotNull);
      expect(find.textContaining('JMdict'), findsOneWidget);
      if (DictResult.fromJson(ja.dict!).chinese) {
        expect(find.byKey(const ValueKey('dict-ai-translate')), findsNothing);
      } else {
        expect(find.textContaining('experiment'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('dict-ai-translate')));
        for (var i = 0; i < 30 && requests.length < 2; i++) {
          await frames(1);
        }
        await frames(6);
        expect(ja.dict, isNull, reason: 'now an AI translation');
        expect(ja.result, '这里指模型做出的选择。');
      }

      // 4) A sentence still goes to AI.
      final before = requests.length;
      await tester.runAsync(
        () async => await ws.translateOrLookUp(
          const [PageRect(1, 72, 560, 290, 548)],
          'Most wrong actions follow correct reading.',
          pageText: '',
        ) as AiNote?,
      );
      for (var i = 0; i < 30 && requests.length == before; i++) {
        await frames(1);
      }
      expect(requests.length, before + 1);

      // 5) The dictionary answer is saved with the set.
      final f = File('${dir.path}/sets/${set.id}/set.json');
      Map<dynamic, dynamic>? savedWord;
      for (var i = 0; i < 60 && savedWord == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        final saved = jsonDecode(f.readAsStringSync()) as Map;
        savedWord = ((saved['aiNotes'] as List?) ?? const [])
            .cast<Map<dynamic, dynamic>>()
            .where((n) => n['id'] == word.id && n['dict'] != null)
            .firstOrNull;
      }
      expect(savedWord!['dict']['w'], 'decision');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    },
  );
}

class _RealHttp extends HttpOverrides;
