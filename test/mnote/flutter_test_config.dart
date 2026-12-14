import 'dart:async';

import 'package:saber/data/flavor_config.dart';
import 'package:saber/mnote/stats/floating_clock.dart';

/// mNote widget tests: the floating reading clock does not redraw every half second (it
/// would keep pumpAndSettle from settling). reading_stats_test turns it on.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  FloatingReadingClock.tickEvery = null;
  // Saved settings (stows) need the flavor, as in main().
  FlavorConfig.setup(shouldCheckForUpdatesByDefault: false);
  await testMain();
}
