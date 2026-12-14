import 'dart:async';

import 'package:saber/mnote/stats/reading_stats_ui.dart';

/// mNote widget tests: the reading clock does not redraw every second (it
/// would keep pumpAndSettle from settling). reading_stats_test turns it on.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ReadingClock.tickEvery = null;
  await testMain();
}
