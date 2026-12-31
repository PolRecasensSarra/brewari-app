import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/equipment.dart';
import '../../l10n/l10n.dart';

/// A time written in a recipe.
class BrewMark {
  const BrewMark(this.label, this.seconds);
  final String label;
  final int seconds;
}

/// The times written in [recipe], in the order they come. Empty without any:
/// a moka pot and a fully automatic machine have none.
List<BrewMark> brewMarks(Recipe recipe, Equipment? equipment) {
  final bySecond = <int, BrewMark>{};
  for (final p in equipment?.params ?? const <EquipmentParam>[]) {
    final value = recipe.values[p.key];
    if (p.kind != ParamKind.number || p.unit?.trim() != 's' || value is! num) continue;
    final seconds = value.round();
    if (seconds > 0) bySecond[seconds] = BrewMark(p.title, seconds);
  }
  return bySecond.values.toList()..sort((a, b) => a.seconds.compareTo(b.seconds));
}

/// The time now, replaced in the tests. Not a stopwatch, which stands still
/// while the phone sleeps.
final brewClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

const _phone = MethodChannel('brewari/brew');

/// A short sound and a vibration, as the ringer mode of the phone allows.
Future<void> _signal() async {
  try {
    await _phone.invokeMethod<void>('signal');
  } on MissingPluginException {
    // Not on Android.
  }
}

// The colours of coffee, the same in the light and the dark theme.
const _cream = Color(0xFFFFF1E6);
const _caramel = Color(0xFFE0A267);
const _title = Color(0xFFF4C596);
const _over = Color(0xFFFF9E80);
const _light = Color(0xFF6B4833);
const _deep = Color(0xFF4A3022);
const _empty = Color(0xFF5C3E2D);

/// Around the card at the bottom of the page.
const _margin = 20.0;

/// Above the card, where the page fades out instead of being cut.
const _fade = 36.0;

/// The timer of a recipe: a small card at the bottom of its page that grows
/// until it is closed. Leaving the page resets it.
class BrewTimerBar extends ConsumerStatefulWidget {
  const BrewTimerBar({super.key, required this.marks, required this.isShot, required this.values});

  /// The times of the recipe, at least one.
  final List<BrewMark> marks;

  /// An espresso may go past its time, as its weight says when it is done.
  final bool isShot;

  /// The card with the values of the recipe, kept in sight while it counts.
  final GlobalKey values;

  @override
  ConsumerState<BrewTimerBar> createState() => _BrewTimerBarState();
}

class _BrewTimerBarState extends ConsumerState<BrewTimerBar> {
  final _card = GlobalKey();
  Timer? _timer;

  /// Null at rest.
  DateTime? _start;
  Duration _now = Duration.zero;
  bool _ended = false;
  DateTime? _endedAt;

  int get _total => widget.marks.last.seconds;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _begin() {
    _timer?.cancel();
    setState(() {
      _start = ref.read(brewClockProvider)();
      _now = Duration.zero;
      _ended = false;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _showValues());
  }

  void _tick() {
    final before = _now;
    final now = ref.read(brewClockProvider)().difference(_start!);
    if (now <= before) return; // The clock of the phone was changed.
    for (final m in widget.marks) {
      final late = now - Duration(seconds: m.seconds);
      // Not when coming back to the app long after.
      if (before.inSeconds < m.seconds && !late.isNegative && late.inSeconds < 2) {
        unawaited(_signal());
      }
    }
    // An espresso only gets to twice its time when it was forgotten.
    final last = Duration(seconds: widget.isShot ? _total * 2 : _total);
    setState(() => _now = now < last ? now : last);
    if (now >= last) _end();
  }

  /// Says how it went until it is closed: whoever brews may be busy.
  void _end() {
    _timer?.cancel();
    setState(() {
      _ended = true;
      _endedAt = ref.read(brewClockProvider)();
    });
  }

  /// The cross takes the place of the square: a double tap must not lose the
  /// result before it is seen.
  void _close() {
    final shown = ref.read(brewClockProvider)().difference(_endedAt!);
    if (shown.isNegative || shown >= const Duration(seconds: 1)) _reset();
  }

  void _reset() {
    _timer?.cancel();
    setState(() {
      _start = null;
      _ended = false;
    });
  }

  /// Scrolls the page when the timer would cover the values of the recipe.
  void _showValues() {
    final values = widget.values.currentContext;
    final card = _card.currentContext?.findRenderObject() as RenderBox?;
    if (!mounted || values == null || card == null) return;
    final list = Scrollable.of(values);
    final box = values.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset.zero).dy;
    final above = top - (list.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    final below = top + box.size.height + _fade + 4 - card.localToGlobal(Offset.zero).dy;
    final by = above < 0 ? above : math.min(above, math.max(0.0, below));
    if (by == 0) return;
    final at = list.position;
    at.animateTo((at.pixels + by).clamp(at.minScrollExtent, at.maxScrollExtent),
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final page = Theme.of(context).colorScheme.surface;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IgnorePointer(
        child: Container(
          height: _fade,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [page.withValues(alpha: 0), page],
            ),
          ),
        ),
      ),
      ColoredBox(
        color: page,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_margin, 4, _margin, 4),
            child: DecoratedBox(
              key: _card,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_light, _deep],
                ),
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6)),
                ],
              ),
              child: _start == null ? _rest(context) : _panel(context),
            ),
          ),
        ),
      ),
    ]);
  }

  /// The cup and the button weigh the same at both sides of what is in the
  /// middle, which stays in the centre of the card.
  Widget _row(double size, double progress, Widget middle, Widget button) => Row(children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: _cream.withValues(alpha: .08)),
          child: Transform.translate(
            // Its handle weighs less than its body.
            offset: const Offset(2, 0),
            child: CustomPaint(
                size: Size(size * .72, size * .6), painter: CupPainter(progress)),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FittedBox(fit: BoxFit.scaleDown, child: middle),
          ),
        ),
        button,
      ]);

  Widget _circle(_Sign sign, double size) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: _cream),
        child: CustomPaint(painter: _SignPainter(sign)),
      );

  Widget _button(String label, _Sign sign, VoidCallback onTap) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: _circle(sign, 60),
        ),
      );

  Widget _rest(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _begin,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: _row(
              48,
              0,
              Text(l10n.brewTimer,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                  style: _text(18, FontWeight.w500, _cream)),
              _circle(_Sign.play, 48),
            ),
          ),
        ),
      );

  TextStyle _text(double size, FontWeight weight, Color color) => Theme.of(context)
      .textTheme
      .titleMedium!
      .copyWith(fontSize: size, height: 26 / size, letterSpacing: 0, fontWeight: weight, color: color);

  /// Every figure as wide as the next, so that the clock does not shake.
  Widget _clock(int seconds) {
    const size = 56.0;
    final text = brewTime(seconds);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final c in text.split(''))
          SizedBox(
            width: size * (c == ':' ? .27 : .625),
            child: Text(c,
                textAlign: TextAlign.center,
                softWrap: false,
                overflow: TextOverflow.visible,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  fontFamily: 'Mona Sans',
                  fontSize: size,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  fontVariations: [FontVariation('wght', 600)],
                  color: _cream,
                )),
          ),
      ]),
    );
  }

  String _say(int over) {
    if (!_ended) {
      if (over > 0) return l10n.brewOver(_span(over));
      final marks = widget.marks;
      final next = marks.firstWhere((m) => _now.inSeconds < m.seconds, orElse: () => marks.last);
      final time = brewTime(next.seconds);
      // The last one is the end of the recipe: its name adds nothing.
      return next == marks.last ? l10n.brewEnds(time) : l10n.brewUntil(next.label, time);
    }
    if (over == 0) return l10n.brewReady;
    return l10n.brewStopped(
        over > 0 ? l10n.brewOver(_span(over)) : l10n.brewUnder(_span(-over)));
  }

  Widget _panel(BuildContext context) {
    final marks = widget.marks;
    final exact = _now.inMilliseconds / 1000;
    final over = _now.inSeconds - _total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // Smaller rather than cut, unless someone wrote a very long name.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(_say(over),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                style: _text(_ended ? 21 : 18, _ended ? FontWeight.w700 : FontWeight.w500,
                    over > 0 ? _over : _title)),
          ),
        ),
        const SizedBox(height: 8),
        _row(
          60,
          exact / _total,
          _clock(_now.inSeconds),
          _ended
              ? _button(l10n.close, _Sign.cross, _close)
              : _button(l10n.brewStop, _Sign.square, _end),
        ),
        const SizedBox(height: 16),
        ExcludeSemantics(
          child: Row(spacing: 4, children: [
            for (final (i, m) in marks.indexed)
              _segment(i == 0 ? 0 : marks[i - 1].seconds, m.seconds, exact),
            // The seconds past the time of the recipe.
            if (over > 0)
              Expanded(
                flex: over,
                child: Container(
                  height: 8,
                  decoration:
                      BoxDecoration(color: _over, borderRadius: BorderRadius.circular(4)),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  /// From one time of the recipe to the next, as long as it lasts.
  Widget _segment(int from, int to, double now) => Expanded(
        flex: to - from,
        child: LinearProgressIndicator(
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: _cream.withValues(alpha: .36),
          color: _caramel,
          value: ((now - from) / (to - from)).clamp(0.0, 1.0),
        ),
      );
}

/// As the recipe writes its times.
String _span(int seconds) => seconds < 60 ? '$seconds s' : brewTime(seconds);

String brewTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// A cup that fills with coffee, drawn in a 72 × 60 box.
class CupPainter extends CustomPainter {
  const CupPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 72, size.height / 60);
    final f = progress.clamp(0.0, 1.0);
    final cup = Path()
      ..moveTo(6, 4)
      ..lineTo(50, 4)
      ..quadraticBezierTo(54, 4, 54, 8)
      ..lineTo(54, 32)
      ..cubicTo(54, 47, 44, 56, 28, 56)
      ..cubicTo(12, 56, 2, 47, 2, 32)
      ..lineTo(2, 8)
      ..quadraticBezierTo(2, 4, 6, 4)
      ..close();
    canvas.drawPath(
        Path()
          ..moveTo(50, 14)
          ..lineTo(56, 14)
          ..cubicTo(72, 14, 72, 36, 56, 36)
          ..lineTo(48, 36),
        Paint()
          ..color = _cream
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6);
    canvas.drawPath(cup, Paint()..color = _cream);
    // The inside, with a wall as thick as the handle.
    canvas.save();
    canvas.translate(28, 30);
    canvas.scale(.80, .78);
    canvas.translate(-28, -30);
    canvas.clipPath(cup);
    canvas.drawRect(const Rect.fromLTRB(0, 0, 60, 60), Paint()..color = _empty);
    canvas.drawRect(Rect.fromLTRB(0, 56 - 52 * f, 60, 60), Paint()..color = _caramel);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CupPainter old) => old.progress != progress;
}

enum _Sign { play, square, cross }

/// The sign of a button, drawn in a 56 × 56 box so that all weigh the same.
class _SignPainter extends CustomPainter {
  const _SignPainter(this.sign);
  final _Sign sign;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 56, size.height / 56);
    final paint = Paint()
      ..color = _deep
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    switch (sign) {
      case _Sign.play:
        const corner = Radius.circular(1.6);
        canvas.drawPath(
            Path()
              ..moveTo(23, 18.5)
              ..lineTo(23, 37.5)
              ..arcToPoint(const Offset(25.4, 38.9), radius: corner, clockwise: false)
              ..lineTo(40.6, 29.4)
              ..arcToPoint(const Offset(40.6, 26.6), radius: corner, clockwise: false)
              ..lineTo(25.4, 17.1)
              ..arcToPoint(const Offset(23, 18.5), radius: corner, clockwise: false)
              ..close(),
            paint);
      case _Sign.square:
        canvas.drawRRect(
            RRect.fromLTRBR(19, 19, 37, 37, const Radius.circular(4.5)), paint);
      case _Sign.cross:
        canvas.drawLine(const Offset(21.5, 21.5), const Offset(34.5, 34.5), paint);
        canvas.drawLine(const Offset(34.5, 21.5), const Offset(21.5, 34.5), paint);
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.sign != sign;
}
