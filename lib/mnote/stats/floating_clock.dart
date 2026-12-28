import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/stats/reading_log.dart';
import 'package:saber/mnote/stats/reading_session.dart';

/// Look of the floating clock (design clock-v1): A liquid-crystal watch
/// face, C bare floating digits.
enum ClockStyle { lcd, digits }

/// Where the clock docks inside the reading area.
enum ClockSlot { bottomRight, topRight, topLeft, bottomCenter }

/// The floating reading clock: current time (large, seven-segment, blinking
/// colon) and this visit's reading time. Tap: statistics. Drag: moves and
/// docks to the nearest slot (remembered). Long press: style menu.
/// Fills the reading area; only the clock itself takes touches.
class FloatingReadingClock extends StatefulWidget {
  const new({
    super.key,
    required this.session,
    required this.onTap,
    required this.immersive,
    required this.night,
    this.onHidden,
    this.now = DateTime.now,
  });

  final ReadingSession session;
  final VoidCallback onTap;
  final bool immersive, night;

  /// Called after 「隐藏时钟」 (e.g. to say how to bring it back).
  final VoidCallback? onHidden;
  final DateTime Function() now;

  static const width = 164.0, height = 72.0;

  /// Blinks the colon / redraws every half second; null = only when the
  /// session changes (widget tests, so pumpAndSettle can settle).
  static Duration? tickEvery = const Duration(milliseconds: 500);

  /// Opacity of the whole clock (design: 0.85, immersive 0.70).
  static double opacityFor({required bool immersive}) =>
      immersive ? 0.70 : 0.85;

  /// Top-left of [slot] in a reading area of [size].
  static Offset slotOffset(ClockSlot slot, Size size) {
    const margin = 16.0, scrollbar = 12.0;
    final right = size.width - scrollbar - margin - width;
    final bottom = size.height - 18 - height;
    return switch (slot) {
      ClockSlot.bottomRight => Offset(right, bottom),
      ClockSlot.topRight => Offset(right, margin),
      ClockSlot.topLeft => const Offset(margin + 8, margin),
      // Bottom-left is the excerpt toolbar: the fourth slot is centred.
      ClockSlot.bottomCenter => Offset((size.width - width) / 2, bottom),
    };
  }

  /// The slot nearest to a clock placed at [topLeft].
  static ClockSlot nearestSlot(Offset topLeft, Size size) {
    var best = ClockSlot.bottomRight;
    var bestD = double.infinity;
    for (final s in ClockSlot.values) {
      final d = (slotOffset(s, size) - topLeft).distance;
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    return best;
  }

  @override
  State<FloatingReadingClock> createState() => _FloatingReadingClockState();
}

class _FloatingReadingClockState extends State<FloatingReadingClock> {
  Timer? _tick;
  Offset? _drag; // top-left while dragging
  var _colonOn = true;

  ClockStyle get style =>
      ClockStyle.values[stows.mnoteClockStyle.value.clamp(
        0,
        ClockStyle.values.length - 1,
      )];
  ClockSlot get slot =>
      ClockSlot.values[stows.mnoteClockSlot.value.clamp(
        0,
        ClockSlot.values.length - 1,
      )];

  @override
  void initState() {
    super.initState();
    final every = FloatingReadingClock.tickEvery;
    if (every != null) {
      _tick = Timer.periodic(every, (_) {
        if (mounted) setState(() => _colonOn = !_colonOn);
      });
    }
    widget.session.addListener(_changed);
    stows.mnoteClockStyle.addListener(_changed);
    stows.mnoteClockSlot.addListener(_changed);
  }

  @override
  void dispose() {
    _tick?.cancel();
    widget.session.removeListener(_changed);
    stows.mnoteClockStyle.removeListener(_changed);
    stows.mnoteClockSlot.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _menu(Offset at) async {
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        CheckedPopupMenuItem(
          key: const ValueKey('clock-style-lcd'),
          value: 'lcd',
          checked: style == ClockStyle.lcd,
          child: const Text('液晶表盘'),
        ),
        CheckedPopupMenuItem(
          key: const ValueKey('clock-style-digits'),
          value: 'digits',
          checked: style == ClockStyle.digits,
          child: const Text('浮动数字'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          key: ValueKey('clock-reset'),
          value: 'reset',
          child: Text('回到右下角'),
        ),
        const PopupMenuItem(
          key: ValueKey('clock-stats'),
          value: 'stats',
          child: Text('阅读统计'),
        ),
        const PopupMenuItem(
          key: ValueKey('clock-hide'),
          value: 'hide',
          child: Text('隐藏时钟'),
        ),
      ],
    );
    switch (choice) {
      case 'lcd':
        stows.mnoteClockStyle.value = ClockStyle.lcd.index;
      case 'digits':
        stows.mnoteClockStyle.value = ClockStyle.digits.index;
      case 'reset':
        stows.mnoteClockSlot.value = ClockSlot.bottomRight.index;
      case 'stats':
        widget.onTap();
      case 'hide':
        stows.mnoteClockVisible.value = false;
        widget.onHidden?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final dragging = _drag != null;
        final pos = _drag ?? FloatingReadingClock.slotOffset(slot, size);
        final near = dragging
            ? FloatingReadingClock.nearestSlot(pos, size)
            : null;
        return Stack(
          children: [
            // Docking slots while dragging.
            if (dragging)
              for (final s in ClockSlot.values)
                Positioned(
                  left: FloatingReadingClock.slotOffset(s, size).dx - 8,
                  top: FloatingReadingClock.slotOffset(s, size).dy - 6,
                  width: FloatingReadingClock.width + 16,
                  height: FloatingReadingClock.height + 12,
                  child: IgnorePointer(
                    child: Container(
                      key: ValueKey('clock-slot-${s.name}'),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: const Color(0xFFB4532A)
                            .withValues(alpha: s == near ? 0.14 : 0.06),
                        border: Border.all(
                          color: const Color(0xFFB4532A)
                              .withValues(alpha: s == near ? 0.9 : 0.5),
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
            AnimatedPositioned(
              duration: dragging
                  ? Duration.zero
                  : const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
              child: GestureDetector(
                key: const ValueKey('reading-clock'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                onLongPressStart: (d) => _menu(d.globalPosition),
                onPanStart: (_) => setState(() => _drag = pos),
                onPanUpdate: (d) => setState(() {
                  final p = _drag! + d.delta;
                  _drag = Offset(
                    p.dx.clamp(0, size.width - FloatingReadingClock.width),
                    p.dy.clamp(0, size.height - FloatingReadingClock.height),
                  );
                }),
                onPanEnd: (_) {
                  stows.mnoteClockSlot.value = FloatingReadingClock.nearestSlot(
                    _drag!,
                    size,
                  ).index;
                  setState(() => _drag = null);
                },
                onPanCancel: () => setState(() => _drag = null),
                child: AnimatedScale(
                  scale: dragging ? 1.08 : 1,
                  duration: const Duration(milliseconds: 180),
                  child: AnimatedOpacity(
                    opacity: dragging
                        ? 1
                        : FloatingReadingClock.opacityFor(
                            immersive: widget.immersive,
                          ),
                    duration: const Duration(milliseconds: 250),
                    child: Semantics(
                      label: '阅读时钟。点按：阅读统计；拖动：移动；长按：样式',
                      child: style == ClockStyle.lcd ? _lcd() : _digits(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String get _time {
    final t = widget.now();
    return '${t.hour.toString().padLeft(2, '0')}${_colonOn ? ':' : ' '}${t.minute.toString().padLeft(2, '0')}';
  }

  String get _label => widget.session.running ? '本次' : '已暂停';

  /// A: liquid-crystal plate, dark segments, faint 88:88 ghost.
  Widget _lcd() {
    final night = widget.night;
    final plateAlpha = (night ? 0.82 : 0.62) * (widget.immersive ? 0.6 : 1);
    const ink = Color(0xFF1F2416), sub = Color(0xFF2E3522);
    return Container(
      key: const ValueKey('clock-lcd'),
      width: FloatingReadingClock.width,
      padding: const EdgeInsets.fromLTRB(13, 9, 13, 8),
      decoration: BoxDecoration(
        color: (night ? const Color(0xFF96A27C) : const Color(0xFFC4CCAA))
            .withValues(alpha: plateAlpha),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: night
              ? Colors.black.withValues(alpha: 0.4)
              : const Color(0xFF464E34).withValues(alpha: 0.5),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x24282314),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            alignment: Alignment.centerRight,
            children: [
              Text(
                '88:88',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: 'DSEG7Classic',
                  fontWeight: FontWeight.w700,
                  fontSize: 33,
                  height: 1,
                  color: ink.withValues(alpha: 0.09),
                ),
              ),
              Text(
                _time,
                key: const ValueKey('clock-time'),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontFamily: 'DSEG7Classic',
                  fontWeight: FontWeight.w700,
                  fontSize: 33,
                  height: 1,
                  color: ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(height: 1, color: sub.withValues(alpha: 0.22)),
          const SizedBox(height: 5),
          _subLine(color: sub, pip: sub),
        ],
      ),
    );
  }

  /// C: bare digits with a halo (dark on day / paper, light at night).
  Widget _digits() {
    final night = widget.night;
    final fg = night ? const Color(0xFFE8DECC) : const Color(0xFF2A251E);
    final halo = night ? Colors.black : const Color(0xFFFFFDF8);
    final shadows = [
      Shadow(color: halo.withValues(alpha: 0.9), blurRadius: 2),
      Shadow(
        color: halo.withValues(alpha: 0.7),
        blurRadius: 3,
        offset: const Offset(0, 1),
      ),
    ];
    return Container(
      key: const ValueKey('clock-digits'),
      width: FloatingReadingClock.width - 4,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Opacity(
            opacity: widget.session.running ? 1 : 0.78,
            child: Text(
              _time,
              key: const ValueKey('clock-time'),
              style: TextStyle(
                fontFamily: 'DSEG7Modern',
                fontSize: 34,
                height: 1,
                color: fg,
                shadows: shadows,
              ),
            ),
          ),
          const SizedBox(height: 5),
          _subLine(
            color: fg,
            pip: const Color(0xFFB4532A),
            shadows: [Shadow(color: halo, blurRadius: 2)],
            end: true,
          ),
        ],
      ),
    );
  }

  Widget _subLine({
    required Color color,
    required Color pip,
    List<Shadow>? shadows,
    bool end = false,
  }) {
    final running = widget.session.running;
    return Row(
      mainAxisAlignment: end
          ? MainAxisAlignment.end
          : MainAxisAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: running ? 6 : 5,
              height: running ? 6 : 8,
              decoration: running
                  ? BoxDecoration(color: pip, shape: BoxShape.circle)
                  : BoxDecoration(
                      border: Border.symmetric(
                        vertical: BorderSide(color: color, width: 2),
                      ),
                    ),
            ),
            const SizedBox(width: 5),
            Text(
              _label,
              key: const ValueKey('clock-label'),
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.5,
                color: color,
                shadows: shadows,
              ),
            ),
          ],
        ),
        if (end) const SizedBox(width: 8),
        Text(
          formatClock(widget.session.elapsed),
          key: const ValueKey('clock-session'),
          style: TextStyle(
            fontFamily: 'DSEG7Classic',
            fontSize: 12,
            height: 1,
            color: color,
            shadows: shadows,
          ),
        ),
      ],
    );
  }
}
