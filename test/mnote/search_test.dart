import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/bookshelf/bookshelf_page.dart';
import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/reader/workspace_page.dart';
import 'package:saber/mnote/search/search_panel.dart';
import 'package:saber/mnote/search/search_session.dart';
import 'package:saber/mnote/search/text_search.dart';
import 'package:saber/mnote/stats/floating_clock.dart';
import 'package:saber/mnote/store/study_store.dart';
import 'package:saber/mnote/theme/mnote_theme.dart';

const _paper = 'test/samples/usecases/arxiv-2610.18579v1.pdf';

/// Page texts given directly.
class _Texts extends DocTextSource {
  new(this.byDoc);

  final Map<String, List<String>> byDoc;

  @override
  Stream<(int, int, String)> pages(StudyDoc doc) async* {
    final t = byDoc[doc.id] ?? const [];
    for (var i = 0; i < t.length; i++) {
      await Future<void>.delayed(Duration.zero);
      yield (i + 1, t.length, t[i]);
    }
  }
}

StudyDoc _doc(String id, String title) =>
    StudyDoc(id: id, title: title, fileName: '$id.pdf');

MCard _card(
  String id,
  String doc,
  String title,
  String text, {
  String note = '',
  int page = 1,
  ExcerptColor color = ExcerptColor.definition,
}) => MCard(
  id: id,
  docId: doc,
  title: title,
  text: text,
  color: color,
  rects: [PageRect(page, 10, 20, 30, 10)],
  note: note,
);

void main() {
  group('text matching', () {
    test('line breaks, line-end hyphens, case and hyphens', () {
      final shown = ShownText.of(
        'we evaluate System\nOne models; com-\nplete state',
      );
      expect(shown.text, 'we evaluate System One models; complete state');
      expect(findIn(shown, queryKey('system one')).length, 1);
      expect(findIn(shown, queryKey('complete')).length, 1);
      // 「sub-goal」 also finds 「subgoal」 and 「sub-\ngoal」.
      final s2 = ShownText.of('the next sub-goal; a subgoal; a sub-\ngoal.');
      expect(findIn(s2, queryKey('sub-goal')).length, 3);
      expect(findIn(s2, queryKey('Subgoal')).length, 3);
      // PDFium's hyphen marker is not shown.
      expect(ShownText.of('deci\u0002\r\nsion').text, 'decision');
      expect(findIn(ShownText.of('x'), queryKey('  ')), isEmpty);
    });

    test('original ranges point into the page text', () {
      const page = 'Abstract\nSystem\nOne models choose';
      final hits = searchPage('d', 1, page, queryKey('System One'));
      expect(hits, hasLength(1));
      expect(page.substring(hits.single.start, hits.single.end), 'System\nOne');
    });

    test('a whole sentence around the hit, all hits marked', () {
      const t =
          'Intro text here. The System One models we evaluate answer a '
          'complete state, e.g. System One work in 27 ms. Next sentence.';
      final shown = ShownText.of(t);
      final key = queryKey('system one');
      final sn = sentenceAround(shown, findIn(shown, key).first, key);
      expect(
        sn.text,
        'The System One models we evaluate answer a complete state, '
        'e.g. System One work in 27 ms.',
      );
      expect(sn.marks, hasLength(2));
      for (final (a, b) in sn.marks) {
        expect(sn.text.substring(a, b), 'System One');
      }
    });

    test('a snippet does not run over a title or a heading', () {
      const page =
          'Reading Right, Acting Wrong:\n'
          'Yubo Li Ramayya Krishnan\n'
          'Abstract\n'
          'System One models choose an agent’s next ac-\n'
          'tion by scoring a supplied set of options in a\n'
          'single pass. This makes them fast and cheap,\n'
          'and they are used widely across many systems\n'
          '1 Introduction\n'
          'An agent acting in an environment reads the\n'
          'feedback of its previous actions and chooses';
      final key = queryKey('System One');
      final hit = searchPage('d', 1, page, key).single;
      expect(
        hit.snippet.text,
        'System One models choose an agent’s next action by scoring a '
        'supplied set of options in a single pass.',
      );
      final k2 = queryKey('agent acting');
      expect(
        searchPage('d', 1, page, k2).single.snippet.text,
        startsWith('An agent acting'),
      );
    });

    test('a long sentence is cut at words with …', () {
      final t = '${'word ' * 80}System One ${'more ' * 80}end.';
      final shown = ShownText.of(t);
      final key = queryKey('System One');
      final sn = sentenceAround(shown, findIn(shown, key).first, key);
      expect(sn.text, startsWith('…word'));
      expect(sn.text, endsWith('more…'));
      final (a, b) = sn.marks.single;
      expect(sn.text.substring(a, b), 'System One');
    });

    test('cards: title, excerpt and note; AI notes; highlights skipped', () {
      final cards = [
        _card('c1', 'd', 'System One 模型', 'System One models choose …'),
        _card(
          'c2',
          'd',
          '多数错误发生在读对之后',
          'most wrong actions follow correct reading',
          note: '和 ReAct 的结论对比',
          page: 3,
        ),
        _card('c3', 'd', '缺的是下一个子目标', 'the next sub-goal', page: 2),
        _card('h', 'd', 'x', 'ReAct', page: 1)..highlightOnly = true,
      ];
      final notes = [
        AiNote(
          id: 'n1',
          docId: 'd',
          kind: AiNote.translate,
          rects: [const PageRect(5, 1, 2, 3, 1)],
          source: 'a reasoning model',
          result: '一个推理模型，与 ReAct 不同',
        ),
      ];
      final react = searchNotes(cards, notes, queryKey('react'));
      expect(react.map((h) => h.card?.id ?? h.note!.id), ['c2', 'n1']);
      expect(react.first.field, '批注');
      expect(react.last.kind, '翻译');
      expect(react.last.field, '译文');
      final sub = searchNotes(cards, notes, queryKey('子目标'));
      expect(sub.single.card!.id, 'c3');
      final (a, b) = sub.single.title.marks.single;
      expect(sub.single.title.text.substring(a, b), '子目标');
      expect(
        searchNotes(cards, notes, queryKey('System One')).single.field,
        '原文',
      );
    });

    test('recent searches: newest first, no duplicates, at most 8', () {
      var r = <String>[];
      for (final q in ['a', 'b', ' a ', '', 'c']) {
        r = rememberSearch(r, q);
      }
      expect(r, ['c', 'a', 'b']);
      for (var i = 0; i < 20; i++) {
        r = rememberSearch(r, 'q$i');
      }
      expect(r, hasLength(8));
      expect(r.first, 'q19');
    });
  });

  group('search session', () {
    final set = StudySet(
      id: 's',
      name: 'Agent 决策失败',
      docs: [_doc('d1', 'Reading Right'), _doc('d2', 'ReAct'), _doc('d3', 'X')],
      cards: [_card('c1', 'd2', '子目标', 'track the sub-goal')],
    );
    final source = _Texts({
      'd1': ['page one sub-goal', 'nothing', 'a subgoal and a sub-\ngoal'],
      'd2': ['ReAct sub-goal'],
      'd3': ['none'],
    });

    test('本文 then 本学习集: counts, order, current hit, steps', () async {
      final s = SearchSession(set: set, source: source, docId: 'd1');
      final shown = <TextHit>[];
      s.onCurrent = shown.add;
      await s.search('sub-goal');
      expect(s.results.map((r) => r.doc.id), ['d1']);
      expect(s.hereText.map((h) => h.page), [1, 3, 3]);
      expect(s.current, 0);
      expect(shown, hasLength(1));
      s.next();
      s.next();
      expect(s.currentHit!.page, 3);
      expect(s.currentHit!.indexInPage, 1);
      s.next();
      expect(s.current, 0, reason: 'wraps around');
      s.previous();
      expect(s.current, 2);

      // Scope: the whole set; the open document first; same current hit.
      s.setScope(SearchScope.set);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(s.results.map((r) => r.doc.id), ['d1', 'd2', 'd3']);
      expect(s.countFor('d1'), 3);
      expect(s.countFor('d2'), 2, reason: 'text + card');
      expect(s.countFor('d3'), 0);
      expect(s.total, 5);
      expect(s.noteTotal, 1);
      expect(s.current, 2);
      expect(s.searching, isFalse);
      s.dispose();
    });

    test('a target hit (opened from another document)', () async {
      final s = SearchSession(set: set, source: source, docId: 'd1')
        ..want = (3, 'a subgoal and a sub-\ngoal'.indexOf('sub-'));
      await s.search('sub-goal');
      expect(s.currentHit!.indexInPage, 1);
      expect(s.want, isNull);
    });

    test('a new query stops the old one; empty query clears', () async {
      final s = SearchSession(set: set, source: source);
      expect(s.scope, SearchScope.set, reason: 'no open document');
      final first = s.search('sub-goal');
      await s.search('ReAct');
      await first;
      expect(s.query, 'ReAct');
      expect(s.total, 1);
      await s.search('  ');
      expect(s.hasQuery, isFalse);
      expect(s.total, 0);
    });
  });

  test('the real paper: 「System One」 also over line breaks', () async {
    await pdfrxInitialize();
    final dir = Directory.systemTemp.createTempSync('mnote_search');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = await StudyStore.open(dir);
    final set = await store.createSet('Agent 决策失败');
    await store.importPdf(set, _paper, pageCount: 33);
    PdfTextSource.clearCache();
    final s = SearchSession(set: set, source: PdfTextSource(store, set));
    await s.search('System One');
    // The old search (one text line at a time) found 72.
    expect(s.textTotal, 77);
    expect(s.results.single.pageCount, 33);
    expect(s.hereText, isEmpty, reason: 'no open document');
    final first = s.results.single.text.first;
    expect(first.page, 1);
    final (a, b) = first.snippet.marks.first;
    expect(first.snippet.text.substring(a, b), 'System One');
    await store.flush();
  });

  group('screens', () {
    late Directory dir;
    late StudyStore store;
    late StudySet set;
    late StudyDoc doc, other;

    Future<void> setUpStore(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SearchPanel.debounce = Duration.zero;
      stows.mnoteRecentSearches.value = ['System One', 'sub-goal', 'ReAct'];
      stows.mnoteClockVisible.value = true;
      await tester.runAsync(() async {
        await pdfrxInitialize();
        PdfTextSource.clearCache();
        dir = Directory.systemTemp.createTempSync('mnote_search_ui');
        store = await StudyStore.open(dir);
        set = await store.createSet('Agent 决策失败');
        doc = await store.importPdf(set, _paper, pageCount: 33);
        other = await store.importPdf(set, _paper, pageCount: 33);
        other.title = 'Second copy';
        set.cards.add(
          MCard(
            id: 'c1',
            docId: doc.id,
            title: 'System One 模型',
            text:
                'System One models choose an agent’s next action by scoring a '
                'supplied set of options in a single pass.',
            color: ExcerptColor.definition,
            rects: [const PageRect(1, 108, 438, 300, 428)],
          ),
        );
      });
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
    }

    Future<void> frames(WidgetTester tester, [int n = 6]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> until(WidgetTester tester, bool Function() ok) async {
      for (var i = 0; i < 300 && !ok(); i++) {
        await frames(tester, 1);
      }
      expect(ok(), isTrue);
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await frames(tester, 10);
      await tester.runAsync(() => store.flush());
    }

    String count(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('search-count')))
        .textSpan!
        .toPlainText();

    testWidgets('reader: panel, recent, scope, steps, jump and 返回', (
      tester,
    ) async {
      await setUpStore(tester);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ThemeData.light(),
          home: MnoteThemed(
            child: WorkspacePage(store: store, set: set, doc: doc),
          ),
        ),
      );
      await frames(tester, 10);

      await tester.tap(find.byKey(const ValueKey('btn-search')));
      await frames(tester);
      expect(find.byKey(const ValueKey('search-panel')), findsOneWidget);
      // Recent searches: delete one, then pick one.
      expect(find.byKey(const ValueKey('search-recent')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('search-recent-del-2')));
      await frames(tester, 2);
      expect(stows.mnoteRecentSearches.value, ['System One', 'sub-goal']);
      await tester.tap(find.byKey(const ValueKey('search-recent-0')));
      await until(tester, () {
        final s =
            (tester.state(find.byType(WorkspacePage)) as dynamic).search
                as SearchSession?;
        return s != null && !s.searching && s.hasQuery;
      });
      await frames(tester, 4);
      expect(count(tester), startsWith('第 1 / 77 处'));
      expect(count(tester), contains('第 1 页'));
      // The card comes first.
      expect(find.byKey(const ValueKey('search-note-c1')), findsOneWidget);
      expect(find.textContaining('卡片与批注', findRichText: true), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('search-next')));
      await frames(tester, 4);
      expect(count(tester), startsWith('第 2 / 77 处'));
      await tester.tap(find.byKey(const ValueKey('search-prev')));
      await tester.tap(find.byKey(const ValueKey('search-prev')));
      await frames(tester, 4);
      expect(count(tester), startsWith('第 77 / 77 处'));

      // The cards panel takes the search panel's place.
      await tester.tap(find.byKey(const ValueKey('rail-cards')));
      await frames(tester, 4);
      expect(find.byKey(const ValueKey('search-panel')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('btn-search')));
      await frames(tester, 4);
      expect(find.byKey(const ValueKey('search-panel')), findsOneWidget);

      // The whole set; a result in the other document opens it.
      await tester.enterText(
        find.byKey(const ValueKey('search-field')),
        'single pass',
      );
      await tester.tap(find.byKey(const ValueKey('search-scope-set')));
      final dynamic ws2 = tester.state(find.byType(WorkspacePage));
      await until(tester, () {
        final s = ws2.search as SearchSession?;
        return s != null &&
            s.scope == SearchScope.set &&
            s.query == 'single pass' &&
            !s.searching;
      });
      await frames(tester, 4);
      final s = ws2.search as SearchSession;
      expect(s.countFor(doc.id), greaterThan(0));
      expect(s.countFor(other.id), s.results.last.text.length);
      expect(find.byKey(ValueKey('search-doc-${other.id}')), findsOneWidget);
      final target = s.results.last.text.first;
      final hitKey = find.byKey(
        ValueKey('search-hit-${other.id}-${target.page}-${target.start}'),
      );
      await tester.ensureVisible(hitKey);
      await frames(tester, 4);
      await tester.tap(
        find.byKey(
          ValueKey('search-hit-${other.id}-${target.page}-${target.start}'),
        ),
      );
      await frames(tester, 30);
      final dynamic opened = tester.state(
        find.byWidgetPredicate((w) => w is WorkspacePage && w.doc == other),
      );
      await until(tester, () {
        final o = opened.search as SearchSession?;
        return o != null && !o.searching && o.currentHit != null;
      });
      final o = opened.search as SearchSession;
      expect(o.scope, SearchScope.set);
      expect(o.query, 'single pass');
      expect(o.currentHit!.page, target.page);
      expect(o.currentHit!.start, target.start);
      expect(find.byKey(const ValueKey('btn-search-return')), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^返回 arxiv-2610.18579v1 第 \d+ 页$')),
        findsOneWidget,
      );
      expect(stows.mnoteRecentSearches.value.first, 'single pass');

      // 返回: back to the first document, its search still open.
      await tester.tap(find.byKey(const ValueKey('btn-search-return')));
      await frames(tester, 30);
      expect(
        find.byWidgetPredicate((w) => w is WorkspacePage && w.doc == other),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('search-panel')), findsOneWidget);

      // Close.
      await tester.tap(find.byKey(const ValueKey('search-close')));
      await frames(tester, 4);
      expect(find.byKey(const ValueKey('search-panel')), findsNothing);
      await finish(tester);
    });

    testWidgets('reader: no results offers the whole set', (tester) async {
      await setUpStore(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MnoteThemed(
            child: WorkspacePage(store: store, set: set, doc: doc),
          ),
        ),
      );
      await frames(tester, 10);
      await tester.tap(find.byKey(const ValueKey('btn-search')));
      await frames(tester, 2);
      await tester.enterText(
        find.byKey(const ValueKey('search-field')),
        'zebrafish',
      );
      await until(
        tester,
        () => find.byKey(const ValueKey('search-empty')).evaluate().isNotEmpty,
      );
      expect(find.text('没有找到「zebrafish」'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-try-set')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('search-clear')));
      await frames(tester, 2);
      expect(find.byKey(const ValueKey('search-recent')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('search-recent-clear')));
      await frames(tester, 2);
      expect(stows.mnoteRecentSearches.value, isEmpty);
      await finish(tester);
    });

    testWidgets('set page: search, counts per document, open at a hit', (
      tester,
    ) async {
      await setUpStore(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: StudySetPage(store: store, set: set),
        ),
      );
      await frames(tester, 4);
      expect(find.byKey(const ValueKey('btn-import-pdf')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('btn-set-search')));
      await frames(tester, 10);
      expect(find.byKey(const ValueKey('search-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('search-scope-set')), findsNothing);
      expect(find.byKey(const ValueKey('btn-import-pdf')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('search-field')),
        'System One',
      );
      await until(
        tester,
        () =>
            find
                .byKey(ValueKey('doc-hits-${other.id}'))
                .evaluate()
                .isNotEmpty &&
            tester
                    .widget<Text>(find.byKey(ValueKey('doc-hits-${other.id}')))
                    .data ==
                '77 处',
      );
      expect(
        tester.widget<Text>(find.byKey(ValueKey('doc-hits-${doc.id}'))).data,
        '77 处 · 卡片 1',
        reason: '77 in the text + 1 card',
      );
      expect(count(tester), startsWith('共 154 处'));
      await tester.tap(find.byKey(const ValueKey('search-note-c1')));
      await frames(tester, 30);
      final dynamic ws = tester.state(find.byType(WorkspacePage));
      await until(tester, () {
        final s = ws.search as SearchSession?;
        return s != null && !s.searching && s.hasQuery;
      });
      expect((ws.search as SearchSession).scope, SearchScope.set);
      expect(find.byKey(const ValueKey('btn-search-return')), findsNothing);
      await finish(tester);
    });

    testWidgets('clock: hide from its menu, show again in settings', (
      tester,
    ) async {
      await setUpStore(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MnoteThemed(
            child: WorkspacePage(store: store, set: set, doc: doc),
          ),
        ),
      );
      await frames(tester, 10);
      expect(find.byKey(const ValueKey('reading-clock')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-doc-stats')), findsNothing);
      await tester.longPress(find.byKey(const ValueKey('reading-clock')));
      await frames(tester, 6);
      await tester.tap(find.byKey(const ValueKey('clock-hide')));
      await frames(tester, 6);
      expect(stows.mnoteClockVisible.value, isFalse);
      expect(find.byType(FloatingReadingClock), findsNothing);
      expect(find.byKey(const ValueKey('clock-hidden-hint')), findsOneWidget);
      // Still counting; statistics from the top bar.
      final dynamic ws = tester.state(find.byType(WorkspacePage));
      expect(ws.readingSession.running, isTrue);
      await tester.tap(find.byKey(const ValueKey('btn-doc-stats')));
      await frames(tester, 10);
      expect(find.byKey(const ValueKey('doc-stats')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const ValueKey('doc-stats'))))
          .pop();
      await frames(tester, 10);
      // The setting brings it back.
      stows.mnoteClockVisible.value = true;
      await frames(tester, 2);
      expect(find.byKey(const ValueKey('reading-clock')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-doc-stats')), findsNothing);
      await finish(tester);
    });
  });
}
