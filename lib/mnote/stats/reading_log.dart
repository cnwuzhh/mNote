import 'dart:convert';
import 'dart:io';

import 'package:saber/mnote/store/atomic_file.dart';

/// One stretch of active reading of a document.
class ReadingSegment {
  new({
    required this.id,
    required this.docId,
    required this.start,
    required this.seconds,
  });

  final String id;
  final String docId;
  final DateTime start;
  int seconds;

  DateTime get end => start.add(Duration(seconds: seconds));

  Map<String, dynamic> toJson() => {
    'id': id,
    'doc': docId,
    'start': start.toUtc().toIso8601String(),
    's': seconds,
  };

  factory fromJson(Map<String, dynamic> j) => ReadingSegment(
    id: j['id'] as String,
    docId: j['doc'] as String,
    start: DateTime.parse(j['start'] as String).toLocal(),
    seconds: (j['s'] as num).toInt(),
  );
}

/// Today / last 7 days (including today) / all time, in seconds.
class ReadingSummary {
  const new({
    required this.today,
    required this.week,
    required this.total,
    required this.days,
    required this.sessions,
  });
  final int today, week, total;

  /// Seconds per day for the last 7 days, oldest first (index 6 = today).
  final List<int> days;

  /// Number of reading stretches (all time).
  final int sessions;
}

/// All reading of one study set (`sets/<id>/reading.json`).
class ReadingLog {
  new(this.file, [List<ReadingSegment>? segments]) : segments = segments ?? [];

  final File file;
  final List<ReadingSegment> segments;

  static Future<ReadingLog> load(File file) async {
    if (!file.existsSync()) return ReadingLog(file);
    try {
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return ReadingLog(file, [
        for (final s in (j['segments'] as List? ?? const []))
          ReadingSegment.fromJson((s as Map).cast<String, dynamic>()),
      ]);
    } catch (_) {
      // Unreadable (e.g. cut off): keep a copy aside, start fresh.
      try {
        await file.rename(
          '${file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}',
        );
      } catch (_) {}
      return ReadingLog(file);
    }
  }

  Future<void> save() async {
    // The set was deleted (or its folder removed): nothing to keep.
    if (!file.parent.existsSync()) return;
    await _write();
  }

  Future<void> _write() => AtomicFile.write(
    file,
    utf8.encode(
      jsonEncode({
        'version': 1,
        'segments': [
          for (final s in segments)
            if (s.seconds > 0) s.toJson(),
        ],
      }),
    ),
  );

  /// Adds or updates a segment (by id).
  void put(ReadingSegment s) {
    final i = segments.indexWhere((x) => x.id == s.id);
    if (i < 0) {
      segments.add(s);
    } else {
      segments[i] = s;
    }
  }

  /// Totals for one document, or the whole set when [docId] is null.
  ReadingSummary summary({String? docId, required DateTime now}) => summarize([
    for (final s in segments)
      if (docId == null || s.docId == docId) s,
  ], now: now);
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Seconds per local calendar day; stretches over midnight are split.
Map<DateTime, int> secondsByDay(Iterable<ReadingSegment> segments) {
  final out = <DateTime, int>{};
  for (final s in segments) {
    var from = s.start;
    final end = s.end;
    while (from.isBefore(end)) {
      final day = _day(from);
      final next = DateTime(day.year, day.month, day.day + 1);
      final until = end.isBefore(next) ? end : next;
      out[day] = (out[day] ?? 0) + until.difference(from).inSeconds;
      from = until;
    }
  }
  return out;
}

ReadingSummary summarize(
  Iterable<ReadingSegment> segments, {
  required DateTime now,
}) {
  final list = segments.where((s) => s.seconds > 0).toList();
  final byDay = secondsByDay(list);
  final today = _day(now);
  final days = [
    for (var i = 6; i >= 0; i--)
      byDay[DateTime(today.year, today.month, today.day - i)] ?? 0,
  ];
  return ReadingSummary(
    today: days.last,
    week: days.fold(0, (a, b) => a + b),
    total: list.fold(0, (a, s) => a + s.seconds),
    days: days,
    sessions: list.length,
  );
}

/// 「1 小时 05 分」, 「12 分」, 「40 秒」.
String formatDuration(int seconds) {
  if (seconds < 60) return '$seconds 秒';
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
  if (h == 0) return '$m 分';
  return '$h 小时 ${m.toString().padLeft(2, '0')} 分';
}

/// 「05:07」 or 「1:05:07」 for the running clock.
String formatClock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
