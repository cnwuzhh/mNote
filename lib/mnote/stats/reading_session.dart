import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/stats/reading_log.dart';

/// Why reading is paused.
enum PauseReason {
  /// The app is in the background or the screen is locked.
  background,

  /// Another page covers the reader.
  covered,

  /// The reader was closed.
  closed,
}

/// The reading time of one visit to a document: counts while the reader is
/// in front, pauses otherwise. Each active stretch becomes a
/// [ReadingSegment], saved while running (every [checkpointEvery]) and when
/// paused.
class ReadingSession extends ChangeNotifier {
  new({
    required this.docId,
    required this.loadLog,
    DateTime Function()? now,
    this.checkpointEvery = const Duration(seconds: 30),
  }) : now = now ?? DateTime.now {
    _resume();
  }

  final String docId;
  final Future<ReadingLog> Function() loadLog;
  final DateTime Function() now;
  final Duration checkpointEvery;

  final _paused = <PauseReason>{};
  Duration _done = Duration.zero;
  DateTime? _since;
  ReadingSegment? _segment;
  Timer? _checkpoint;
  var _writes = Future<void>.value();

  bool get running => _since != null;

  /// Active reading time of this visit.
  Duration get elapsed =>
      _done + (running ? now().difference(_since!) : Duration.zero);

  /// Turns one pause reason on or off; counting runs when none is on.
  void setPaused(PauseReason reason, bool paused) {
    final changed = paused ? _paused.add(reason) : _paused.remove(reason);
    if (!changed) return;
    if (_paused.isEmpty) {
      _resume();
    } else if (running) {
      _pause();
    }
    notifyListeners();
  }

  void _resume() {
    if (running || _paused.isNotEmpty) return;
    final t = now();
    _since = t;
    _segment = ReadingSegment(id: newId(), docId: docId, start: t, seconds: 0);
    _checkpoint?.cancel();
    _checkpoint = Timer.periodic(checkpointEvery, (_) => _save());
  }

  void _pause() {
    _checkpoint?.cancel();
    _checkpoint = null;
    _save();
    _done += now().difference(_since!);
    _since = null;
    _segment = null;
  }

  /// Writes the running segment's current length.
  void _save() {
    final seg = _segment;
    if (seg == null) return;
    seg.seconds = now().difference(seg.start).inSeconds;
    if (seg.seconds <= 0) return;
    final copy = ReadingSegment(
      id: seg.id,
      docId: seg.docId,
      start: seg.start,
      seconds: seg.seconds,
    );
    // Written in the root zone: saving never depends on the zone of the
    // caller (a timer, a lifecycle callback, a test clock).
    _writes = Zone.root.run(
      () => _writes.then((_) async {
        try {
          final log = await loadLog();
          log.put(copy);
          await log.save();
        } on FileSystemException {
          // The set's folder went away meanwhile (set deleted): nothing to keep.
        } catch (e) {
          debugPrint('ReadingSession: could not save: $e');
        }
      }),
    );
  }

  /// Ends the visit (leaving the reader); resolves when saved.
  Future<void> close() {
    setPaused(PauseReason.closed, true);
    return _writes;
  }

  /// Saved so far (tests).
  @visibleForTesting
  Future<void> get saved => _writes;

  @override
  void dispose() {
    _checkpoint?.cancel();
    super.dispose();
  }
}
