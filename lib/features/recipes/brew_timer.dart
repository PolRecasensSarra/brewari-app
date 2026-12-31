import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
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
const _soft = Color(0xFFE3CDBB);
const _caramel = Color(0xFFE0A267);
const _title = Color(0xFFF4C596);
const _over = Color(0xFFFF9E80);
const _light = Color(0xFF6B4833);
const _deep = Color(0xFF4A3022);
const _empty = Color(0xFF6F4E3A);

/// Around the card at the bottom of the page.
const _margin = 20.0;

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
    setState(() => _ended = true);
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
    final below = top + box.size.height + 8 - card.localToGlobal(Offset.zero).dy;
    final by = above < 0 ? above : math.min(above, math.max(0.0, below));
    if (by == 0) return;
    final at = list.position;
    at.animateTo((at.pixels + by).clamp(at.minScrollExtent, at.maxScrollExtent),
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final page = Theme.of(context).colorScheme.surface;
    return DecoratedBox(
      // The page fades out under the card instead of being cut.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, .22],
          colors: [page.withValues(alpha: 0), page],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_margin, _margin, _margin, 4),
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
    );
  }

  /// Without an [icon], a cross as heavy as the square that stops.
  Widget _circle(IconData? icon, double size) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: _cream),
        child: icon == null
            ? const CustomPaint(painter: _CrossPainter())
            : Icon(icon, size: size * .56, color: _deep),
      );

  Widget _button(String label, IconData? icon, VoidCallback onTap) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: _circle(icon, 56),
        ),
      );

  Widget _rest(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _begin,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
            child: Row(children: [
              const SizedBox(
                  width: 34, height: 28, child: CustomPaint(painter: CupPainter(null))),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(l10n.brewTimer,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: _cream, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(width: 14),
              _circle(Icons.play_arrow_rounded, 48),
            ]),
          ),
        ),
      );

  /// Every figure as wide as the next, so that the clock does not shake.
  Widget _clock(int seconds) {
    const size = 58.0;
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
                  height: 1.05,
                  fontWeight: FontWeight.w600,
                  fontVariations: [FontVariation('wght', 600)],
                  color: _cream,
                )),
          ),
      ]),
    );
  }

  Widget _panel(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final marks = widget.marks;
    final seconds = _now.inSeconds;
    final exact = _now.inMilliseconds / 1000;
    final over = seconds - _total;
    final phase = marks.firstWhere((m) => seconds < m.seconds, orElse: () => marks.last);
    final title = over > 0
        ? l10n.brewOver(_span(over))
        : !_ended
            ? phase.label
            : over < 0
                ? l10n.brewUnder(_span(-over))
                : l10n.brewReady;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          SizedBox(
              width: 72, height: 60, child: CustomPaint(painter: CupPainter(exact / _total))),
          const SizedBox(width: 18),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Smaller rather than cut, unless someone wrote a very long name.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: scaler,
                      style: t.titleSmall?.copyWith(
                          color: over > 0 ? _over : _title, fontWeight: FontWeight.w600)),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _clock(seconds),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          SizedBox.square(
            dimension: 56,
            child: _ended
                ? _button(l10n.close, null, _reset)
                : _button(l10n.brewStop, Icons.stop_rounded, _end),
          ),
        ]),
        const SizedBox(height: 14),
        ExcludeSemantics(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
            for (final (i, m) in marks.indexed)
              _segment(m, i == 0 ? 0 : marks[i - 1].seconds, exact, scaler, t.bodySmall,
                  current: m == phase),
            // The seconds past the time of the recipe.
            if (over > 0)
              Expanded(
                flex: over,
                child: Container(
                  height: 6,
                  decoration:
                      BoxDecoration(color: _over, borderRadius: BorderRadius.circular(3)),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  /// From one time of the recipe to the next, as long as it lasts.
  Widget _segment(BrewMark m, int from, double now, TextScaler scaler, TextStyle? style,
          {required bool current}) =>
      Expanded(
        flex: m.seconds - from,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          LinearProgressIndicator(
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            backgroundColor: _cream.withValues(alpha: .2),
            color: _caramel,
            value: ((now - from) / (m.seconds - from)).clamp(0.0, 1.0),
          ),
          const SizedBox(height: 6),
          // Smaller rather than on two lines when the segment is short.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(brewTime(m.seconds),
                textScaler: scaler,
                style: style?.copyWith(
                    color: current ? _cream : _soft,
                    fontWeight: current ? FontWeight.w700 : FontWeight.w500)),
          ),
        ]),
      );
}

/// As the recipe writes its times.
String _span(int seconds) => seconds < 60 ? '$seconds s' : brewTime(seconds);

String brewTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// A cup that fills with coffee, drawn in a 72 × 60 box. Null is the cup at rest.
class CupPainter extends CustomPainter {
  const CupPainter(this.progress);
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 72, size.height / 60);
    final f = progress?.clamp(0.0, 1.0);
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
    if (f == null) return;
    // The inside, with a wall as thick as the handle.
    canvas.save();
    canvas.translate(28, 30);
    canvas.scale(.82, .80);
    canvas.translate(-28, -30);
    canvas.clipPath(cup);
    canvas.drawRect(const Rect.fromLTRB(0, 0, 60, 60), Paint()..color = _empty);
    canvas.drawRect(Rect.fromLTRB(0, 56 - 52 * f, 60, 60), Paint()..color = _caramel);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CupPainter old) => old.progress != progress;
}

class _CrossPainter extends CustomPainter {
  const _CrossPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _deep
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    final c = size.center(Offset.zero);
    canvas.drawLine(c - const Offset(6.5, 6.5), c + const Offset(6.5, 6.5), paint);
    canvas.drawLine(c - const Offset(6.5, -6.5), c + const Offset(6.5, -6.5), paint);
  }

  @override
  bool shouldRepaint(_CrossPainter old) => false;
}
