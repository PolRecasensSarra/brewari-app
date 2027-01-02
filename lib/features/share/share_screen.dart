import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../detail/coffee_sheet_sections.dart';
import 'share_picture.dart';

/// Photos are taken and opened at this size at most, in pixels.
const _maxSide = 2160;

const _buttonText = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w500,
  letterSpacing: 0,
  color: Color(0xFF3A2014),
);

/// The picture of a coffee, ready to share, over the whole screen. The photo
/// in it can be another one, which is not kept anywhere.
class ShareScreen extends ConsumerStatefulWidget {
  const ShareScreen({super.key, required this.coffeeId});
  final int coffeeId;

  @override
  ConsumerState<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends ConsumerState<ShareScreen> {
  final _picture = GlobalKey();

  /// Read once: it does not change while it is open.
  Coffee? _coffee;
  ui.Image? _photo;

  /// The drawing is shown: the coffee has no photo, or it is not here yet.
  bool _drawn = false;

  /// The user chose a photo: the one of the coffee, if late, is not for now.
  bool _chosen = false;
  bool _picking = false;
  bool _sharing = false;

  /// The photo being opened, which Share waits for.
  Future<void> _opening = Future.value();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // A screen cannot be left while it is built.
    await Future<void>.value();
    if (!mounted) return;
    Coffee? coffee;
    try {
      coffee = (await ref.read(coffeeDetailProvider(widget.coffeeId).future))?.coffee;
    } catch (e) {
      debugPrint('Coffee to share not read: $e');
    }
    if (!mounted) return;
    if (coffee == null) return _leave();
    setState(() => _coffee = coffee);
    await _openOwn(coffee);
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/');

  /// The photo at the top of the sheet: the user's, else the published one.
  Future<void> _openOwn(Coffee coffee) async {
    final path = coffee.photoPath;
    if (path != null && File(path).existsSync() && await _open(File(path))) return;
    final front = CatalogPhoto.ofSnapshot(coffee.catalogSnapshot)?.front;
    final photos = ref.read(catalogPhotosProvider);
    if (front != null && photos != null) {
      var file = photos.cached(front);
      if (file == null) {
        _draw();
        file = await photos.fetch(front);
      }
      if (file != null && !_chosen && await _open(file)) return;
    }
    _draw();
  }

  void _draw() {
    if (mounted && _photo == null) setState(() => _drawn = true);
  }

  /// Puts the photo of [file] in the picture; false leaves the one there was,
  /// when it cannot be opened. With [chosen] it is the user who wants it.
  Future<bool> _open(File file, {bool chosen = false}) {
    final opened = _decode(file).then((image) {
      if (image == null) return false;
      if (!mounted || (_chosen && !chosen)) {
        image.dispose();
        return true;
      }
      final before = _photo;
      setState(() {
        _photo = image;
        _chosen = chosen;
      });
      before?.dispose();
      return true;
    });
    _opening = opened;
    return opened;
  }

  static Future<ui.Image?> _decode(File file) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes());
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final k = math.min(1.0, _maxSide / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * k).round()),
            height: math.max(1, (height * k).round()),
          );
        },
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      return image;
    } catch (e) {
      debugPrint('Photo to share not opened: $e');
      return null;
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_picking) return;
    _picking = true;
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: _maxSide.toDouble(),
        maxHeight: _maxSide.toDouble(),
        imageQuality: 92,
      );
      if (file != null && mounted) await _open(File(file.path), chosen: true);
    } catch (e) {
      debugPrint('No photo from ${source.name}: $e');
      if (mounted && source == ImageSource.camera) {
        showAppMessage(context, l10n.cameraUnavailable);
      }
    } finally {
      _picking = false;
    }
  }

  Future<void> _share() async {
    if (_sharing || _coffee == null) return;
    _sharing = true;
    try {
      await _opening;
      // Painted with the last photo.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final box = _picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1080 / sharePictureSize.width);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final folder = await getTemporaryDirectory();
      final file = File(p.join(folder.path, 'brewari.png'));
      await file.writeAsBytes(png!.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')]));
    } catch (e) {
      debugPrint('Coffee not shared: $e');
      if (mounted) {
        showAppMessage(context, l10n.wrappedShareFailed, icon: Icons.error_outline);
      }
    } finally {
      _sharing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final coffee = _coffee;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: coffee == null ? null : LayoutBuilder(builder: (_, box) => _layout(coffee, box)),
      ),
    );
  }

  Widget _layout(Coffee coffee, BoxConstraints box) {
    final padding = MediaQuery.viewPaddingOf(context);
    final bar = 84.0 + math.max(24.0, padding.bottom + 8);
    final room = Size(box.maxWidth, math.max(0.0, box.maxHeight - padding.top - bar));
    // As wide as the screen, or less when that would be too tall.
    final size = applyBoxFit(BoxFit.contain, sharePictureSize, room).destination;
    final photo = _photo;
    return Padding(
      padding: EdgeInsets.only(top: padding.top),
      child: Column(
        children: [
          SizedBox.fromSize(
            size: size,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: FittedBox(
                    child: RepaintBoundary(
                      key: _picture,
                      child: SharePicture(
                        coffee: coffee,
                        photo: photo != null
                            ? SharePhoto(image: photo)
                            : _drawn
                            ? CoffeeDrawing(coffee: coffee)
                            : const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                Positioned(left: 28, top: 28, child: _CloseButton(onTap: _leave)),
              ],
            ),
          ),
          // What is left over goes half above the bar and half below.
          SizedBox(height: (room.height - size.height) / 2),
          SizedBox(
            height: bar,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: _Bar(onPick: _pick, onShare: _share),
            ),
          ),
        ],
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: l10n.close,
    onPressed: onTap,
    style: IconButton.styleFrom(
      backgroundColor: Colors.black.withValues(alpha: .45),
      foregroundColor: Colors.white,
      fixedSize: const Size.square(40),
      minimumSize: const Size.square(40),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: const Icon(Icons.close, size: 24),
  );
}

/// Camera and Gallery on the left, Share on the right.
class _Bar extends StatelessWidget {
  const _Bar({required this.onPick, required this.onShare});
  final void Function(ImageSource source) onPick;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Stack(
      children: [
        // Each name can be wider than its circle: both are centred in 76.
        Positioned(
          left: 26 - 13,
          top: 14,
          child: _PhotoButton(
            icon: Icons.photo_camera_outlined,
            label: l10n.shareCamera,
            onTap: () => onPick(ImageSource.camera),
          ),
        ),
        Positioned(
          left: 102 - 13,
          top: 14,
          child: _PhotoButton(
            icon: Icons.image_outlined,
            label: l10n.shareGallery,
            onTap: () => onPick(ImageSource.gallery),
          ),
        ),
        Positioned(
          // Never over Gallery.
          left: 102 + 50 + 8,
          right: 16,
          top: 14,
          child: Align(
            alignment: Alignment.centerRight,
            child: _ShareButton(onTap: onShare),
          ),
        ),
      ],
    ),
  );
}

class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              Ink(
                width: 50,
                height: 50,
                decoration: const ShapeDecoration(shape: CircleBorder(), color: Color(0xFF2B2320)),
                child: InkWell(
                  excludeFromSemantics: true,
                  customBorder: const CircleBorder(),
                  splashColor: Colors.white12,
                  highlightColor: Colors.white10,
                  onTap: onTap,
                  child: Icon(icon, size: 24, color: const Color(0xFFF3E6DC)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 12,
                  height: 14 / 12,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0,
                  color: Color(0xFFF3E6DC),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final text = TextPainter(
        text: TextSpan(
          text: l10n.wrappedShare,
          style: DefaultTextStyle.of(context).style.merge(_buttonText),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      // On a narrow screen the sides give way first, and then the text.
      final side = ((box.maxWidth - 24 - 10 - text.width.ceil()) / 2).clamp(14.0, 26.0);
      text.dispose();
      return Material(
        color: const Color(0xFFFFF1E6),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 52,
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.share_outlined, size: 24, color: Color(0xFF3A2014)),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(l10n.wrappedShare, maxLines: 1, style: _buttonText),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
