import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/mnote/bookshelf/bookshelf_page.dart';
import 'package:saber/mnote/import/arxiv.dart';
import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/store/study_store.dart';

const _atom = '''
<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title type="html">ArXiv Query: search_query=&amp;id_list=2610.18579</title>
  <entry>
    <id>http://arxiv.org/abs/2610.18579v1</id>
    <title>Reading Right, Acting Wrong: Diagnosing Decision Failures of System
  One Models in Agent Loops</title>
  </entry>
</feed>''';

void main() {
  group('is it an arXiv paper?', () {
    test('from the link, the file name or the stamp on page 1', () {
      expect(
        arxivIdFrom(sourceUrl: 'https://arxiv.org/pdf/2610.18579v1'),
        '2610.18579',
      );
      expect(
        arxivIdFrom(sourceUrl: 'https://arxiv.org/abs/2503.15937'),
        '2503.15937',
      );
      expect(
        arxivIdFrom(sourceUrl: 'https://export.arxiv.org/pdf/2503.15937v5.pdf'),
        '2503.15937',
      );
      expect(arxivIdFrom(fileName: '2503.15937v5.pdf'), '2503.15937');
      expect(arxivIdFrom(fileName: '2503.15937v5'), '2503.15937');
      expect(
        arxivIdFrom(
          firstPageText:
              'Reading Right…\narXiv:2610.18579v1 [cs.AI] 13 Oct 2026',
        ),
        '2610.18579',
      );
      expect(
        arxivIdFrom(firstPageText: 'arXiv:hep-th/9901001v2 1 Jan 1999'),
        'hep-th/9901001',
      );
    });

    test('other documents are not', () {
      expect(
        arxivIdFrom(
          sourceUrl: 'https://example.com/paper.pdf',
          fileName: 'Thesis 2024',
          firstPageText: 'A study of …',
        ),
        isNull,
      );
      expect(arxivIdFrom(fileName: 'report-2503.15937-notes'), isNull);
    });
  });

  test('title from the arXiv API answer', () {
    expect(
      arxivTitleFromAtom(_atom),
      'Reading Right, Acting Wrong: Diagnosing Decision Failures of System One Models in Agent Loops',
    );
    expect(
      arxivTitleFromAtom(
        '<feed><title>q</title><entry><title>Error</title></entry></feed>',
      ),
      isNull,
    );
    expect(arxivTitleFromAtom('<feed><title>q</title></feed>'), isNull);
    expect(
      arxivTitleFromAtom(
        '<feed><entry><title>Q &amp; A &lt;3</title></entry></feed>',
      ),
      'Q & A <3',
    );
  });

  group('study set page', () {
    late Directory dir;
    late StudyStore store;
    setUp(() => dir = Directory.systemTemp.createTempSync('mnote_title'));
    tearDown(() {
      arxivGet = (u) async => throw UnimplementedError();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('pencil renames; arXiv documents can take the paper title', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requested = <Uri>[];
      arxivGet = (u) async {
        requested.add(u);
        return _atom;
      };
      late StudySet set;
      late StudyDoc arx, other;
      await tester.runAsync(() async {
        store = await StudyStore.open(dir);
        set = await store.createSet('S');
        final pdf = File('${dir.path}/x.pdf')..writeAsBytesSync([1, 2, 3]);
        arx = await store.importPdf(set, pdf.path, title: '2610.18579v1');
        other = await store.importPdf(set, pdf.path, title: 'My notes');
      });
      await tester.pumpWidget(
        MaterialApp(
          home: StudySetPage(store: store, set: set),
        ),
      );
      await tester.pump();

      // Pencil → rename dialog.
      await tester.tap(find.byKey(ValueKey('doc-edit-${other.id}')));
      await tester.pumpAndSettle();
      expect(find.text('重命名文档'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('prompt-field')),
        '读书笔记',
      );
      await tester.tap(find.byKey(const ValueKey('prompt-ok')));
      await tester.pumpAndSettle();
      expect(find.text('读书笔记'), findsOneWidget);

      // Not an arXiv document: no arXiv option.
      await tester.longPress(find.byKey(ValueKey('doc-${other.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('doc-arxiv-title')), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // arXiv document: take the title.
      await tester.longPress(find.byKey(ValueKey('doc-${arx.id}')));
      await tester.pumpAndSettle();
      expect(find.text('arXiv:2610.18579'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('doc-arxiv-title')));
      for (var i = 0; i < 10 && arx.title == '2610.18579v1'; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pump();
      expect(requested.single.toString(), contains('id_list=2610.18579'));
      expect(arx.title, startsWith('Reading Right, Acting Wrong'));
      expect(find.textContaining('Reading Right, Acting Wrong'), findsWidgets);
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
