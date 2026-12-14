import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/stats/reading_log.dart';
import 'package:saber/mnote/stats/reading_session.dart';
import 'package:saber/mnote/theme/mnote_theme.dart';

/// Top-bar clock: the current time and this visit's reading time.
class ReadingClock extends StatefulWidget {
  const new({
    super.key,
    required this.session,
    required this.onTap,
    this.now = DateTime.now,
  });
  final ReadingSession session;
  final VoidCallback onTap;
  final DateTime Function() now;

  /// How often the clock redraws; null = only when the session changes
  /// (widget tests, so pumpAndSettle can settle).
  static Duration? tickEvery = const Duration(seconds: 1);

  @override
  State<ReadingClock> createState() => _ReadingClockState();
}

class _ReadingClockState extends State<ReadingClock> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    final every = ReadingClock.tickEvery;
    if (every != null) {
      _tick = Timer.periodic(every, (_) {
        if (mounted) setState(() {});
      });
    }
    widget.session.addListener(_changed);
  }

  @override
  void dispose() {
    _tick?.cancel();
    widget.session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    final t = widget.now();
    final clock =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final s = widget.session;
    return Tooltip(
      message: '阅读统计',
      child: InkWell(
        key: const ValueKey('reading-clock'),
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule, size: 16, color: p.ink3),
              const SizedBox(width: 6),
              Text(
                clock,
                key: const ValueKey('reading-clock-time'),
                style: TextStyle(
                  fontSize: 14,
                  color: p.ink2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text('  ·  ', style: TextStyle(fontSize: 14, color: p.line)),
              Text(
                s.running
                    ? '本次 ${formatClock(s.elapsed)}'
                    : '已暂停 ${formatClock(s.elapsed)}',
                key: const ValueKey('reading-clock-session'),
                style: TextStyle(
                  fontSize: 14,
                  color: s.running ? p.ink2 : p.ink3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today / 7 days / total tiles and the last-7-days bars.
class ReadingSummaryView extends StatelessWidget {
  const new({super.key, required this.summary, required this.now});
  final ReadingSummary summary;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    Widget tile(String key, String label, int seconds) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 13, color: p.ink3)),
            const SizedBox(height: 4),
            Text(
              formatDuration(seconds),
              key: ValueKey(key),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
          ],
        ),
      ),
    );
    final maxDay = summary.days.fold(0, (a, b) => b > a ? b : a);
    const week = ['一', '二', '三', '四', '五', '六', '日'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            tile('stat-today', '今日', summary.today),
            const SizedBox(width: 10),
            tile('stat-week', '近 7 天', summary.week),
            const SizedBox(width: 10),
            tile('stat-total', '总计', summary.total),
          ],
        ),
        const SizedBox(height: 16),
        Text('近 7 天', style: TextStyle(fontSize: 13, color: p.ink3)),
        const SizedBox(height: 8),
        SizedBox(
          height: 120,
          child: Row(
            key: const ValueKey('stat-days'),
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final day = DateTime(
                        now.year,
                        now.month,
                        now.day - (6 - i),
                      );
                      final v = summary.days[i];
                      return Tooltip(
                        message:
                            '${day.month} 月 ${day.day} 日：${formatDuration(v)}',
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (v > 0)
                              Text(
                                v >= 3600
                                    ? '${(v / 3600).toStringAsFixed(1)}h'
                                    : '${(v / 60).ceil()}m',
                                style: TextStyle(fontSize: 11, color: p.ink3),
                              ),
                            const SizedBox(height: 2),
                            Container(
                              height: maxDay == 0 ? 2 : (2 + 74 * v / maxDay),
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                              decoration: BoxDecoration(
                                color: i == 6
                                    ? p.accent
                                    : p.accent.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              i == 6 ? '今天' : '周${week[day.weekday - 1]}',
                              style: TextStyle(
                                fontSize: 12,
                                color: i == 6 ? p.ink : p.ink3,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '共 ${summary.sessions} 次阅读',
          key: const ValueKey('stat-sessions'),
          style: TextStyle(fontSize: 12, color: p.ink3),
        ),
      ],
    );
  }
}

/// Tapping the clock: this document's reading.
Future<void> showDocReadingStats(
  BuildContext context, {
  required StudyDoc doc,
  required ReadingLog log,
  required ReadingSession session,
  DateTime Function() now = DateTime.now,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => MnoteThemed(
      child: Builder(
        builder: (ctx) {
          final p = MnotePalette.of(ctx);
          final t = now();
          return SafeArea(
            child: Padding(
              key: const ValueKey('doc-stats'),
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('阅读统计', style: TextStyle(fontSize: 13, color: p.ink3)),
                  const SizedBox(height: 2),
                  Text(
                    doc.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: serifStyle(p.ink, size: 18, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '本次已读 ${formatDuration(session.elapsed.inSeconds)}',
                    key: const ValueKey('doc-stats-session'),
                    style: TextStyle(fontSize: 13, color: p.ink2),
                  ),
                  const SizedBox(height: 14),
                  ReadingSummaryView(
                    summary: log.summary(docId: doc.id, now: t),
                    now: t,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// 学习集页 → 阅读统计: the whole set and each document.
class SetReadingStatsPage extends StatelessWidget {
  const new({
    super.key,
    required this.set,
    required this.log,
    this.now = DateTime.now,
  });
  final StudySet set;
  final ReadingLog log;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final t = now();
    return MnoteThemed(
      child: Builder(
        builder: (context) {
          final p = MnotePalette.of(context);
          final perDoc = [
            for (final d in set.docs) (d, log.summary(docId: d.id, now: t)),
          ]..sort((a, b) => b.$2.total.compareTo(a.$2.total));
          final known = {for (final d in set.docs) d.id};
          final deleted = summarize(
            log.segments.where((s) => !known.contains(s.docId)),
            now: t,
          );
          return Scaffold(
            backgroundColor: p.board,
            appBar: AppBar(
              backgroundColor: p.paper,
              title: Text('阅读统计 · ${set.name}'),
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView(
                  key: const ValueKey('set-stats'),
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
                  children: [
                    ReadingSummaryView(
                      summary: log.summary(now: t),
                      now: t,
                    ),
                    const SizedBox(height: 22),
                    Text('各文档', style: TextStyle(fontSize: 13, color: p.ink3)),
                    const SizedBox(height: 8),
                    if (set.docs.isEmpty)
                      Text('还没有文档', style: TextStyle(color: p.ink3)),
                    for (final (d, s) in perDoc)
                      Container(
                        key: ValueKey('set-stats-doc-${d.id}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: p.card,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.line),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                d.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15, color: p.ink),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '今日 ${formatDuration(s.today)}　近 7 天 ${formatDuration(s.week)}　总计 ${formatDuration(s.total)}',
                              style: TextStyle(fontSize: 13, color: p.ink2),
                            ),
                          ],
                        ),
                      ),
                    if (deleted.total > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '已删除的文档：总计 ${formatDuration(deleted.total)}（计入学习集总计）',
                          key: const ValueKey('set-stats-deleted'),
                          style: TextStyle(fontSize: 12, color: p.ink3),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
