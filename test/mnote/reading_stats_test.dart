import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/bookshelf/bookshelf_page.dart';
import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/reader/workspace_page.dart';
import 'package:saber/mnote/stats/floating_clock.dart';
import 'package:saber/mnote/stats/reading_log.dart';
import 'package:saber/mnote/stats/reading_session.dart';
import 'package:saber/mnote/store/study_store.dart';
import 'package:saber/mnote/theme/mnote_theme.dart';

ReadingSegment _seg(String doc, DateTime start, int seconds) => ReadingSegment(
  id: '${doc}_${start.millisecondsSinceEpoch}',
  docId: doc,
  start: start,
  seconds: seconds,
);

void main() {
  group('summaries', () {
    final now = DateTime(2026, 12, 14, 11, 0);

    test('a stretch over midnight counts on both days', () {
      final d = secondsByDay([
        _seg('a', DateTime(2026, 12, 13, 23, 50), 20 * 60),
      ]);
      expect(d[DateTime(2026, 12, 13)], 600);
      expect(d[DateTime(2026, 12, 14)], 600);
    });

    test('today / last 7 days / total, per document and per set', () {
      final log = ReadingLog(File('/nonexistent'), [
        _seg('a', DateTime(2026, 12, 14, 9, 0), 1500), // today
        _seg('a', DateTime(2026, 12, 10, 20, 0), 3600), // 4 days ago
        _seg(
          'b',
          DateTime(2026, 12, 8, 8, 0),
          600,
        ), // 6 days ago: still in the week
        _seg(
          'b',
          DateTime(2026, 12, 6, 8, 0),
          900,
        ), // 8 days ago: only in the total
      ]);
      final a = log.summary(docId: 'a', now: now);
      expect((a.today, a.week, a.total, a.sessions), (1500, 5100, 5100, 2));
      final set = log.summary(now: now);
      expect(
        (set.today, set.week, set.total, set.sessions),
        (1500, 5700, 6600, 4),
      );
      expect(
        set.days,
        [600, 0, 3600, 0, 0, 0, 1500].reversed.toList().reversed.toList(),
      );
      expect(set.days.first, 600, reason: 'oldest day first (6 days ago)');
      expect(set.days.last, 1500, reason: 'today last');
    });

    test('formats', () {
      expect(formatDuration(40), '40 秒');
      expect(formatDuration(12 * 60 + 5), '12 分');
      expect(formatDuration(3600 + 5 * 60), '1 小时 05 分');
      expect(formatClock(const Duration(minutes: 5, seconds: 7)), '05:07');
      expect(
        formatClock(const Duration(hours: 1, minutes: 5, seconds: 7)),
        '1:05:07',
      );
    });

    test('saved and read back; a damaged file is set aside', () async {
      final dir = Directory.systemTemp.createTempSync('mnote_reading');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/reading.json');
      final log = ReadingLog(f, [_seg('a', DateTime(2026, 12, 14, 9), 90)]);
      await log.save();
      final back = await ReadingLog.load(f);
      expect(back.segments.single.seconds, 90);
      expect(back.segments.single.start, DateTime(2026, 12, 14, 9));
      f.writeAsStringSync('{"segments": [ {"id": "x", "doc"');
      final fresh = await ReadingLog.load(f);
      expect(fresh.segments, isEmpty);
      expect(
        dir.listSync().any((e) => e.path.contains('reading.json.corrupt-')),
        isTrue,
      );
    });
  });

  group('session', () {
    test('counts while in front, pauses, saves stretches', () async {
      final dir = Directory.systemTemp.createTempSync('mnote_session');
      addTearDown(() => dir.deleteSync(recursive: true));
      final log = ReadingLog(File('${dir.path}/reading.json'));
      var t = DateTime(2026, 12, 14, 10, 0, 0);
      final s = ReadingSession(
        docId: 'd',
        loadLog: () async => log,
        now: () => t,
        checkpointEvery: const Duration(milliseconds: 30),
      );
      expect(s.running, isTrue);
      t = t.add(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await s.saved;
      expect(
        log.segments.single.seconds,
        10,
        reason: 'checkpoint while reading',
      );
      expect(
        json.decode(log.file.readAsStringSync())['segments'],
        hasLength(1),
        reason: 'on disk',
      );

      t = t.add(const Duration(seconds: 10));
      s.setPaused(
        PauseReason.background,
        true,
      ); // app in the background / locked
      expect(s.running, isFalse);
      t = t.add(const Duration(minutes: 5)); // not counted
      expect(s.elapsed, const Duration(seconds: 20));
      s.setPaused(PauseReason.covered, true);
      s.setPaused(PauseReason.background, false);
      expect(s.running, isFalse, reason: 'still covered by another page');
      s.setPaused(PauseReason.covered, false);
      expect(s.running, isTrue);
      t = t.add(const Duration(seconds: 7));
      await s.close();
      expect(s.elapsed, const Duration(seconds: 27));
      expect(log.segments.map((x) => x.seconds), [20, 7]);
      expect(
        (await ReadingLog.load(log.file)).segments
            .fold(0, (a, x) => a + x.seconds),
        27,
      );
      s.dispose();
    });
  });

  testWidgets('floating clock: time, 本次 / 已暂停, styles, docking, opacity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      stows.mnoteClockStyle.value = 0;
      stows.mnoteClockSlot.value = 0;
    });
    var t = DateTime(2026, 12, 14, 9, 5, 0);
    final dir = Directory.systemTemp.createTempSync('mnote_clock');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = ReadingSession(
      docId: 'd',
      loadLog: () async => ReadingLog(File('${dir.path}/r.json')),
      now: () => t,
    );
    addTearDown(s.dispose);
    var taps = 0;
    var immersive = false;
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: MnoteThemed(
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                setOuter = set;
                return SizedBox(
                  width: 1200,
                  height: 740,
                  child: FloatingReadingClock(
                    session: s,
                    onTap: () => taps++,
                    immersive: immersive,
                    night: false,
                    now: () => t,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    const area = Size(1200, 740);

    // Time, session, paused.
    t = t.add(const Duration(minutes: 3, seconds: 4));
    s.setPaused(PauseReason.covered, true);
    await tester.pump();
    expect(find.text('09:08'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('clock-label'))).data,
      '已暂停',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('clock-session'))).data,
      '03:04',
    );
    s.setPaused(PauseReason.covered, false);
    t = t.add(const Duration(seconds: 6));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('clock-label'))).data,
      '本次',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('clock-session'))).data,
      '03:10',
    );

    // Default: liquid-crystal face, docked bottom-right, 0.85 opaque; 0.70 when immersive.
    expect(find.byKey(const ValueKey('clock-lcd')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('reading-clock'))),
      FloatingReadingClock.slotOffset(ClockSlot.bottomRight, area),
    );
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0.85,
    );
    setOuter(() => immersive = true);
    await tester.pump();
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0.70,
    );

    // Tap: statistics.
    await tester.tap(find.byKey(const ValueKey('reading-clock')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 1);

    // Long press: switch to floating digits (remembered).
    await tester.longPress(find.byKey(const ValueKey('reading-clock')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浮动数字'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clock-digits')), findsOneWidget);
    expect(stows.mnoteClockStyle.value, ClockStyle.digits.index);

    // Drag towards the top-left: docks there (remembered).
    final from = tester.getCenter(find.byKey(const ValueKey('reading-clock')));
    final g = await tester.startGesture(from);
    await g.moveBy(const Offset(-40, -40));
    await tester.pump();
    await g.moveBy(const Offset(-900, -560));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('clock-slot-topLeft')),
      findsOneWidget,
      reason: 'slots shown while dragging',
    );
    await g.up();
    await tester.pumpAndSettle();
    expect(stows.mnoteClockSlot.value, ClockSlot.topLeft.index);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('reading-clock'))),
      FloatingReadingClock.slotOffset(ClockSlot.topLeft, area),
    );
    expect(find.byKey(const ValueKey('clock-slot-topLeft')), findsNothing);

    // Long press → 回到右下角.
    await tester.longPress(find.byKey(const ValueKey('reading-clock')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('回到右下角'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('reading-clock'))),
      FloatingReadingClock.slotOffset(ClockSlot.bottomRight, area),
    );

    // (writes started on the test clock are not awaited here)
    unawaited(s.close());
    await tester.pump();
  });

  group('screens', () {
    late Directory dir;
    late StudyStore store;
    late StudySet set;
    late StudyDoc doc;

    Future<void> setUpStore(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await pdfrxInitialize();
        dir = Directory.systemTemp.createTempSync('mnote_stats_ui');
        store = await StudyStore.open(dir);
        set = await store.createSet('Agent 决策失败');
        doc = await store.importPdf(
          set,
          'test/samples/usecases/arxiv-2610.18579v1.pdf',
          pageCount: 33,
        );
        final today = DateTime.now();
        final log = await store.readingLog(set);
        log.put(
          _seg(
            doc.id,
            DateTime(today.year, today.month, today.day, 0, 1),
            1500,
          ),
        );
        log.put(
          _seg(
            doc.id,
            DateTime(today.year, today.month, today.day - 3, 20),
            3600,
          ),
        );
        await log.save();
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

    testWidgets(
      'reader: clock, pauses (page over it, background), dialogs keep counting, doc stats',
      (tester) async {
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
        final dynamic ws = tester.state(find.byType(WorkspacePage));
        final ReadingSession session = ws.readingSession as ReadingSession;

        expect(find.byKey(const ValueKey('reading-clock')), findsOneWidget);
        final t = DateTime.now();
        expect(
          find.text(
            '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('clock-label'))).data,
          '本次',
        );
        expect(session.running, isTrue);

        // A dialog over the reader: still reading.
        showDialog<void>(
          context: nav.currentContext!,
          builder: (_) => const AlertDialog(content: Text('x')),
        );
        await frames(tester);
        expect(session.running, isTrue);
        nav.currentState!.pop();
        await frames(tester);

        // Another page over the reader: paused; back: counting again.
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('settings')),
          ),
        );
        // (until the page transition has finished, the reader still shows)
        await frames(tester, 30);
        expect(session.running, isFalse);
        nav.currentState!.pop();
        await frames(tester, 30);
        expect(session.running, isTrue);

        // Background / screen locked.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(session.running, isFalse);
        // (no frames are drawn while the app is in the background)
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(session.running, isTrue);

        // Tap the clock: this document's reading.
        await tester.tap(find.byKey(const ValueKey('reading-clock')));
        await frames(tester, 10);
        expect(find.byKey(const ValueKey('doc-stats')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('stat-today'))).data,
          '25 分',
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('stat-week'))).data,
          '1 小时 25 分',
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('stat-total'))).data,
          '1 小时 25 分',
        );
        // The 2 stored stretches, plus the seconds this test itself read.
        final count = int.parse(
          RegExp(r'共 (\d+) 次阅读')
              .firstMatch(
                tester
                    .widget<Text>(find.byKey(const ValueKey('stat-sessions')))
                    .data!,
              )!
              .group(1)!,
        );
        expect(count, greaterThanOrEqualTo(2));
        expect(find.textContaining('本次已读'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.runAsync(() => store.flush());
      },
    );

    testWidgets('set page: 阅读统计 for the set and each document', (tester) async {
      await setUpStore(tester);
      late StudyDoc other;
      await tester.runAsync(() async {
        other = await store.importPdf(
          set,
          'test/samples/usecases/arxiv-2610.18579v1.pdf',
          title: '第二篇',
          pageCount: 33,
        );
        final log = await store.readingLog(set);
        final today = DateTime.now();
        log.put(
          _seg(
            other.id,
            DateTime(today.year, today.month, today.day, 0, 2),
            600,
          ),
        );
        log.put(
          _seg(
            'gone',
            DateTime(today.year, today.month, today.day - 1, 9),
            300,
          ),
        ); // a deleted document
      });
      await tester.pumpWidget(
        MaterialApp(
          home: StudySetPage(store: store, set: set),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn-set-stats')));
      await frames(tester, 10);
      expect(find.byKey(const ValueKey('set-stats')), findsOneWidget);
      expect(find.text('阅读统计 · Agent 决策失败'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('stat-today'))).data,
        '35 分',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('stat-total'))).data,
        '1 小时 40 分',
      );
      expect(find.byKey(ValueKey('set-stats-doc-${doc.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('set-stats-doc-${other.id}')), findsOneWidget);
      expect(
        find.textContaining('今日 25 分　近 7 天 1 小时 25 分　总计 1 小时 25 分'),
        findsOneWidget,
      );
      expect(find.textContaining('今日 10 分'), findsOneWidget);
      expect(find.textContaining('已删除的文档：总计 5 分'), findsOneWidget);
      // Most read first.
      final y1 = tester
          .getTopLeft(find.byKey(ValueKey('set-stats-doc-${doc.id}')))
          .dy;
      final y2 = tester
          .getTopLeft(find.byKey(ValueKey('set-stats-doc-${other.id}')))
          .dy;
      expect(y1, lessThan(y2));
    });
  });
}
