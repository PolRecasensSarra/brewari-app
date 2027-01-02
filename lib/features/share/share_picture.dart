import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../wrapped/wrapped_text.dart';

/// The picture is drawn at this size and shared three times bigger, at
/// 1080 × 1920. Its measures are written in those pixels, divided by three.
const sharePictureSize = Size(360, 640);

const _paper = Color(0xFFFFF5E8);
const _ink = Color(0xFF1A110B);
const _textWidth = 928 / 3;

/// The name hangs a little to the left of the other texts.
const _nameShift = 6 / 3;

final _roasterStyle = mona(38 / 3, 600, height: 48 / 38, color: _ink);
final _brandStyle = mona(38 / 3, 850, spacing: -.04, height: 48 / 38, color: _ink);
final _factsStyle = mona(38 / 3, 600, height: 52 / 38, color: _ink);
final _tastesStyle = mona(38 / 3, 450, height: 52 / 38, color: _ink);

TextStyle _nameStyle(double size) => mona(size / 3, 880, spacing: -.05, height: .95, color: _ink);

// -------------------------------------------------------------------- texts

/// "Natural, washed": only the first one keeps its capital, but for those with
/// another one inside ("Earl Grey").
String _listed(Iterable<String> words) => words.indexed
    .map((item) {
      final (i, word) = item;
      if (i == 0 || word.isEmpty) return word;
      final rest = word.substring(1);
      return rest == rest.toLowerCase() ? word[0].toLowerCase() + rest : word;
    })
    .join(', ');

/// "Blend · Brazil, Colombia · Natural, washed": only what is known.
String shareFacts(Coffee coffee) => [
  if (coffee.composition == Composition.blend) l10n.blend,
  {
    for (final o in coffee.origins)
      if (o.countryCode != null) countryName(o.countryCode),
  }.join(', '),
  _listed([
    for (final p in coffee.processes)
      if (p != ProcessMethod.other) p.label,
    if (coffee.isDecaf) l10n.decaf,
  ]),
].where((part) => part.isNotEmpty).join(' · ');

/// What it tastes of: for the user, else for the roaster.
List<String> shareTastes(Coffee coffee) =>
    noteLabels(coffee.flavorTags.isNotEmpty ? coffee.flavorTags : coffee.roasterNotes);

/// The lines of [tastes], four at most: those that do not fit are left out
/// whole, from the last one.
List<String> shareTasteLines(List<String> tastes) {
  for (var n = tastes.length; n > 0; n--) {
    final lines = breakLines(_listed(tastes.take(n)), _tastesStyle, _textWidth);
    if (lines.length <= 4) return lines;
    if (n == 1) return breakLines(tastes.first, _tastesStyle, _textWidth, maxLines: 4);
  }
  return const [];
}

/// The name in its lines and the size of its letters, in pixels of the shared
/// picture: as big as it fits, and in as few lines as it can.
({List<String> lines, double size}) fitShareName(String name) {
  const width = _textWidth + _nameShift;
  for (final (count, high, low) in const [(1, 170, 104), (2, 112, 76), (3, 76, 64)]) {
    for (var size = high; size >= low; size -= 2) {
      final style = _nameStyle(size.toDouble());
      final painter = TextPainter(
        text: TextSpan(text: name, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      // No word is cut in two.
      final fits =
          painter.minIntrinsicWidth <= width && painter.computeLineMetrics().length <= count;
      painter.dispose();
      if (fits) {
        return (lines: breakLines(name, style, width, balance: true), size: size.toDouble());
      }
    }
  }
  return (lines: breakLines(name, _nameStyle(64), width, maxLines: 3), size: 64);
}

// -------------------------------------------------------------------- photo

/// Where the photo is in its frame: how much bigger than what covers it, and
/// how far its centre is from that of the frame.
@immutable
class PhotoView {
  const PhotoView({this.zoom = 1, this.offset = Offset.zero});

  static const maxZoom = 4.0;

  final double zoom;
  final Offset offset;

  /// The size of a photo of [photo] in [frame].
  Size sizeIn(Size frame, Size photo) =>
      photo * (math.max(frame.width / photo.width, frame.height / photo.height) * zoom);

  /// Moved so that what was under [from] is under [to], both from the centre
  /// of the frame, and at [zoom]. The photo always covers the whole frame.
  PhotoView moved({
    required Offset from,
    required Offset to,
    required double zoom,
    required Size frame,
    required Size photo,
  }) {
    final next = PhotoView(zoom: zoom.clamp(1, maxZoom));
    final size = next.sizeIn(frame, photo);
    final x = math.max(0.0, (size.width - frame.width) / 2);
    final y = math.max(0.0, (size.height - frame.height) / 2);
    final at = to - (from - offset) * (next.zoom / this.zoom);
    return PhotoView(zoom: next.zoom, offset: Offset(at.dx.clamp(-x, x), at.dy.clamp(-y, y)));
  }

  Rect rectIn(Size frame, Size photo) {
    final size = sizeIn(frame, photo);
    return Rect.fromCenter(center: frame.center(offset), width: size.width, height: size.height);
  }
}

/// The photo in its frame: one finger moves it and two make it bigger.
class SharePhoto extends StatefulWidget {
  const SharePhoto({super.key, required this.image});
  final ui.Image image;

  @override
  State<SharePhoto> createState() => SharePhotoState();
}

class SharePhotoState extends State<SharePhoto> {
  PhotoView view = const PhotoView();
  double _startZoom = 1;
  Offset _last = Offset.zero;

  @override
  void didUpdateWidget(SharePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) view = const PhotoView();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final frame = box.biggest;
      final photo = Size(widget.image.width.toDouble(), widget.image.height.toDouble());
      return GestureDetector(
        onScaleStart: (d) {
          _startZoom = view.zoom;
          _last = d.localFocalPoint;
        },
        onScaleUpdate: (d) => setState(() {
          final center = frame.center(Offset.zero);
          view = view.moved(
            from: _last - center,
            to: d.localFocalPoint - center,
            zoom: _startZoom * d.scale,
            frame: frame,
            photo: photo,
          );
          _last = d.localFocalPoint;
        }),
        child: CustomPaint(
          size: frame,
          painter: _PhotoPainter(widget.image, view.rectIn(frame, photo)),
        ),
      );
    },
  );
}

class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.image, this.rect);
  final ui.Image image;
  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    rect,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_PhotoPainter old) => old.image != image || old.rect != rect;
}

// -------------------------------------------------------------------- stars

class _Stars extends StatelessWidget {
  const _Stars(this.rating);

  /// In halves.
  final double rating;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size((52 * 5 + 5 * 4) / 3, 52 / 3), painter: _StarsPainter(rating));
}

class _StarsPainter extends CustomPainter {
  _StarsPainter(this.rating);
  final double rating;

  /// In a square of 24.
  static final _star = Path()
    ..addPolygon(const [
      Offset(12, 2.2),
      Offset(15, 8.7),
      Offset(22.1, 9.5),
      Offset(16.8, 14.3),
      Offset(18.3, 21.3),
      Offset(12, 17.7),
      Offset(5.7, 21.3),
      Offset(7.2, 14.3),
      Offset(1.9, 9.5),
      Offset(9, 8.7),
    ], true);

  @override
  void paint(Canvas canvas, Size size) {
    final full = Paint()..color = _ink;
    final empty = Paint()..color = _ink.withValues(alpha: .18);
    canvas.scale(size.height / 24);
    for (var i = 0; i < 5; i++) {
      final split = 24 * (rating - i).clamp(0.0, 1.0);
      for (final (from, to, paint) in [(0.0, split, full), (split, 24.0, empty)]) {
        if (from == to) continue;
        canvas
          ..save()
          ..clipRect(Rect.fromLTRB(from, 0, to, 24))
          ..drawPath(_star, paint)
          ..restore();
      }
      canvas.translate(24 * 57 / 52, 0);
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) => old.rating != rating;
}

// ------------------------------------------------------------------ picture

/// The picture of a coffee that is shared: [photo] in its frame and, under it,
/// what the coffee is. What is not known takes no room, and the photo gets it.
/// It looks the same whatever the theme and the size of the letters.
class SharePicture extends StatefulWidget {
  const SharePicture({super.key, required this.coffee, required this.photo});
  final Coffee coffee;
  final Widget photo;

  @override
  State<SharePicture> createState() => _SharePictureState();
}

class _SharePictureState extends State<SharePicture> {
  // Measured once, not each time the photo changes.
  late var _name = fitShareName(widget.coffee.name.trim());
  late var _facts = _factLines();
  late var _tastes = shareTasteLines(shareTastes(widget.coffee));

  List<String> _factLines() {
    final facts = shareFacts(widget.coffee);
    return facts.isEmpty ? const [] : breakLines(facts, _factsStyle, _textWidth, maxLines: 3);
  }

  @override
  void didUpdateWidget(SharePicture old) {
    super.didUpdateWidget(old);
    if (old.coffee == widget.coffee) return;
    _name = fitShareName(widget.coffee.name.trim());
    _facts = _factLines();
    _tastes = shareTasteLines(shareTastes(widget.coffee));
  }

  @override
  Widget build(BuildContext context) {
    final coffee = widget.coffee;
    final rating = ((coffee.rating ?? 0) * 2).round() / 2;
    return Theme(
      data: AppTheme.light(),
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling, boldText: false),
        child: SizedBox.fromSize(
          size: sharePictureSize,
          child: ColoredBox(
            color: _paper,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(56 / 3, 56 / 3, 56 / 3, 150 / 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      key: const ValueKey('share-frame'),
                      borderRadius: BorderRadius.circular(36 / 3),
                      child: widget.photo,
                    ),
                  ),
                  const SizedBox(height: 56 / 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20 / 3),
                    child: Column(
                      key: const ValueKey('share-text'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: coffee.hasRoaster
                                  ? Line(coffee.roaster!, _roasterStyle)
                                  : const SizedBox.shrink(),
                            ),
                            const SizedBox(width: 40 / 3),
                            Line('Brewari', _brandStyle),
                          ],
                        ),
                        const SizedBox(height: 10 / 3),
                        // As wide as its room, which starts before the others'.
                        Transform.translate(
                          offset: const Offset(-_nameShift, 0),
                          child: SizedBox(
                            height: _name.lines.length * _name.size * .95 / 3,
                            child: OverflowBox(
                              alignment: Alignment.topLeft,
                              maxWidth: _textWidth + _nameShift,
                              child: Lines(_name.lines, _nameStyle(_name.size)),
                            ),
                          ),
                        ),
                        if (_facts.isNotEmpty || _tastes.isNotEmpty) const SizedBox(height: 24 / 3),
                        // Flutter rounds where these letters go inside their
                        // lines, one unit too low.
                        Transform.translate(
                          offset: const Offset(0, -1),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [Lines(_facts, _factsStyle), Lines(_tastes, _tastesStyle)],
                          ),
                        ),
                        if (rating > 0) ...[const SizedBox(height: 28 / 3), _Stars(rating)],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
