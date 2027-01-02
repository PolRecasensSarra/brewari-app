import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:brewari/core/brewari_icons.dart';
import 'package:brewari/core/providers.dart';
import 'package:brewari/core/router.dart';
import 'package:brewari/core/theme.dart';
import 'package:brewari/data/catalog/catalog_photos.dart';
import 'package:brewari/data/coffee_repository.dart';
import 'package:brewari/domain/catalog_coffee.dart';
import 'package:brewari/domain/enums.dart';
import 'package:brewari/domain/models.dart';
import 'package:brewari/features/detail/coffee_sheet_sections.dart';
import 'package:brewari/features/share/share_picture.dart';
import 'package:brewari/features/share/share_screen.dart';
import 'package:brewari/features/wrapped/wrapped_text.dart';
import 'package:brewari/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/fake_content.dart';
import '../library_harness.dart';
import 'wrapped_people.dart';

Origin _from(String? country, [ProcessMethod? process]) =>
    Origin(countryCode: country, process: process);

Coffee _blend(List<Origin> origins) => Coffee(composition: Composition.blend, origins: origins);

/// Night Swim, as it is in the mockup.
Coffee _swim({String? photo}) => Coffee(
  name: 'Night Swim',
  roaster: 'Pocket Comet',
  rating: 4.5,
  roasterNotes: ['Blueberry', 'Jasmine', 'Dark chocolate'],
  origins: [_from('ET', ProcessMethod.natural)],
  photoPath: photo,
);

/// A plain picture of [width] × [height] in a file.
Future<String> _photo(Directory folder, String name, int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF00FF00), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final file = File('${folder.path}/$name.png')..writeAsBytesSync(png!.buffer.asUint8List());
  return file.path;
}

void main() {
  setUpAll(() async {
    await loadMona();
    // The letters of the app, a little wider than the real ones: those of the
    // tests are all squares.
    final bytes = File('assets/fonts/MonaSans.ttf').readAsBytesSync();
    await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  group('the facts', () {
    tearDown(() => useLanguage('en'));

    test('are only those known', () {
      final facts = {
        'Ethiopia · Natural': _swim(),
        'Ethiopia': Coffee(origins: [_from('ET')]),
        'Washed': Coffee(origins: [_from(null, ProcessMethod.washed)]),
        'Blend': _blend([]),
        'Blend · Brazil, Colombia · Natural, washed': _blend([
          _from('BR', ProcessMethod.natural),
          _from('CO', ProcessMethod.washed),
        ]),
        'Blend · Brazil · Natural': _blend([
          _from('BR', ProcessMethod.natural),
          _from('BR', ProcessMethod.natural),
        ]),
        'Blend · Colombia': _blend([_from(null), _from('CO')]),
        'Kenya': Coffee(origins: [_from('KE', ProcessMethod.other)]),
        'Colombia · Washed, decaf': Coffee(
          isDecaf: true,
          origins: [_from('CO', ProcessMethod.washed)],
        ),
        'Peru · Decaf': Coffee(isDecaf: true, origins: [_from('PE')]),
        '': Coffee(name: 'Nothing known'),
      };
      facts.forEach((text, coffee) => expect(shareFacts(coffee), text));
    });

    test('are in the language of the app', () {
      final coffee = _blend([_from('ET', ProcessMethod.washed)])..isDecaf = true;
      useLanguage('ca');
      expect(shareFacts(coffee), 'Blend · Etiòpia · Rentat, descafeïnat');
      useLanguage('es');
      expect(shareFacts(coffee), 'Blend · Etiopía · Lavado, descafeinado');
    });
  });

  group('the tastes', () {
    tearDown(() => useLanguage('en'));

    test('are those of the user before those of the roaster', () {
      final coffee = _swim();
      expect(shareTastes(coffee), ['Blueberry', 'Jasmine', 'Dark chocolate']);
      expect(shareTastes(coffee..flavorTags = ['Honey']), ['Honey']);
      useLanguage('es');
      expect(shareTastes(coffee), ['Miel']);
    });

    test('keep only the first capital, and those inside a word', () {
      expect(shareTasteLines(['Blueberry', 'Jasmine', 'Earl Grey']), [
        'Blueberry, jasmine, Earl Grey',
      ]);
      expect(shareTasteLines([]), isEmpty);
    });

    test('that do not fit in four lines are left out whole', () {
      final many = [for (var i = 0; i < 40; i++) 'Dark chocolate $i'];
      final lines = shareTasteLines(many);
      expect(lines, hasLength(4));
      final shown = lines.join(' ').split(', ');
      expect(shown.length, inExclusiveRange(4, 40));
      expect(shown.last, 'dark chocolate ${shown.length - 1}');
      expect(shareTasteLines(['word ' * 100]), hasLength(4));
    });
  });

  group('the name', () {
    test('is as big as it fits', () {
      final cases = {
        'Night Swim': (['Night Swim'], 170.0),
        'Fazenda do Salto Bourbon amarillo': (['Fazenda do Salto', 'Bourbon amarillo'], 112.0),
      };
      cases.forEach((name, fit) {
        final (:lines, :size) = fitShareName(name);
        expect((size, lines.join('|')), (fit.$2, fit.$1.join('|')));
      });
    });

    test('takes three lines, then is cut', () {
      const long = 'Finca La Esperanza del Carmen Gesha Natural Anaerobic Reserve';
      final three = fitShareName(long);
      expect(three.lines, hasLength(3));
      expect(three.lines.join(' '), long);
      expect(three.size, inInclusiveRange(64, 76));

      final cut = fitShareName('Supercalifragilistic' * 8);
      expect(cut.lines, hasLength(3));
      expect(cut.size, 64);
    });
  });

  group('the picture', () {
    Future<void> pump(
      WidgetTester tester,
      Coffee coffee, {
      bool dark = false,
      double text = 1,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(text)),
            child: Center(
              child: OverflowBox(
                maxHeight: 640,
                child: RepaintBoundary(
                  child: SharePicture(
                    coffee: coffee,
                    photo: CoffeeDrawing(coffee: coffee),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }

    /// In the pixels of the shared picture.
    Rect at(WidgetTester tester, Finder finder) {
      final origin = tester.getTopLeft(find.byType(SharePicture));
      final r = tester.getRect(finder).shift(-origin);
      return Rect.fromLTRB(r.left * 3, r.top * 3, r.right * 3, r.bottom * 3);
    }

    final frame = find.byKey(const ValueKey('share-frame'));
    final text = find.byKey(const ValueKey('share-text'));
    final stars = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter.runtimeType.toString() == '_StarsPainter',
    );

    testWidgets('is that of the mockup', (tester) async {
      await pump(tester, _swim());
      expect(
        at(tester, frame),
        rectMoreOrLessEquals(const Rect.fromLTWH(56, 56, 968, 1230), epsilon: 2),
      );
      expect(at(tester, text).top, closeTo(1342, 2));
      expect(at(tester, find.widgetWithText(Line, 'Night Swim')).top, closeTo(1400, 2));
      expect(at(tester, stars).top, closeTo(1718, 2));
      expect(at(tester, stars).bottom, closeTo(1770, 1));
    });

    testWidgets('its text always ends at the same height', (tester) async {
      for (final coffee in [
        _swim(),
        Coffee(name: 'México', roaster: 'D·Origen', origins: [_from('MX')]),
        Coffee(name: 'Alone'),
        _swim()
          ..name = 'Supercalifragilistic' * 8
          ..roaster = 'A roaster with a very long name ' * 4
          ..roasterNotes = [for (var i = 0; i < 40; i++) 'Dark chocolate $i']
          ..origins = [
            for (final c in [
              'NI',
              'CO',
              'KE',
              'BR',
              'ET',
              'GT',
              'CR',
              'RW',
              'PA',
              'PE',
              'HN',
              'MX',
            ])
              _from(c, ProcessMethod.natural),
          ],
      ]) {
        await pump(tester, coffee);
        expect(at(tester, text).bottom, closeTo(1770, 1), reason: coffee.name);
        expect(at(tester, text).top - at(tester, frame).bottom, closeTo(56, 1));
      }
    });

    testWidgets('leaves out what is not known', (tester) async {
      for (final rating in [null, 0.0]) {
        await pump(tester, Coffee(name: 'Alone', rating: rating));
        expect(stars, findsNothing);
        expect(find.byType(Line), findsNWidgets(2));
        expect(find.text('Brewari'), findsOneWidget);
        expect(find.text('Unknown roaster'), findsNothing);
      }
    });

    testWidgets('draws the beans, whole or ground', (tester) async {
      await pump(tester, Coffee(name: 'A'));
      expect(tester.widget<Icon>(find.byType(Icon)).icon, BrewariIcons.wholeBean);
      await pump(
        tester,
        Coffee(
          name: 'B',
          packages: [CoffeePackage(form: CoffeeForm.ground)],
        ),
      );
      expect(tester.widget<Icon>(find.byType(Icon)).icon, BrewariIcons.ground);
      expect(tester.getSize(find.byType(Icon)), const Size.square(110));
    });

    testWidgets('is the same in the dark and with big letters', (tester) async {
      Future<List<int>> pixels() async => (await tester.runAsync(() async {
        final image = await captureImage(tester.element(find.byType(SharePicture)));
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
      final coffee = _swim();
      await pump(tester, coffee);
      final light = await pixels();
      await pump(tester, coffee, dark: true, text: 2);
      await tester.pumpAndSettle();
      expect(await pixels(), light);
    });
  });

  group('the photo', () {
    const frame = Size(300, 400), wide = Size(800, 400);

    test('starts centred and covers the frame', () {
      expect(
        const PhotoView().rectIn(frame, wide),
        Rect.fromCenter(center: const Offset(150, 200), width: 800, height: 400),
      );
    });

    test('never shows what is behind it', () {
      var view = const PhotoView();
      for (final (to, zoom) in [
        (const Offset(5000, 5000), 1.0),
        (const Offset(-5000, 300), 9.0),
        (const Offset(4000, -4000), 2.0),
        (const Offset(10, 10), .1),
      ]) {
        view = view.moved(from: Offset.zero, to: to, zoom: zoom, frame: frame, photo: wide);
        final rect = view.rectIn(frame, wide).inflate(.001);
        expect(rect.contains(Offset.zero) && rect.contains(frame.bottomRight(Offset.zero)), isTrue);
        expect(view.zoom, inInclusiveRange(1, 4));
      }
    });

    test('grows around the fingers', () {
      const point = Offset(40, -60);
      final view = const PhotoView().moved(
        from: point,
        to: point,
        zoom: 2,
        frame: frame,
        photo: wide,
      );
      expect((point - view.offset) / 2, point);
    });
  });

  group('in the app', () {
    late Directory folder;
    late int id;
    late String tall, wide;
    late CoffeeRepository repo;

    /// What the phone answers to Camera and Gallery.
    late Future<Object?> Function() answer;
    late List<Map<Object?, Object?>> asked;
    late List<String> sent;
    late Future<Object?> Function() onSend;

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(360, 780),
      double text = 1,
      bool photo = true,
      Map<String, Object> prefs = const {},
    }) async {
      folder = Directory.systemTemp.createTempSync('brewari_share_');
      addTearDown(() => folder.deleteSync(recursive: true));
      answer = () async => null;
      asked = [];
      sent = [];
      onSend = () async => 'ok';
      void on(String name, Future<Object?> Function(MethodCall) reply) {
        final messenger = tester.binding.defaultBinaryMessenger, channel = MethodChannel(name);
        messenger.setMockMethodCallHandler(channel, reply);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }

      on('plugins.flutter.io/path_provider', (_) async => folder.path);
      on('plugins.flutter.io/image_picker', (call) {
        asked.add(call.arguments as Map);
        return answer();
      });
      on('dev.fluttercommunity.plus/share', (call) {
        sent.add(((call.arguments as Map)['paths'] as List).single as String);
        return onSend();
      });
      await tester.runAsync(() async {
        tall = await _photo(folder, 'tall', 300, 600);
        wide = await _photo(folder, 'wide', 900, 300);
      });
      repo = await pumpLibrary(
        tester,
        size: size,
        textScale: text,
        prefs: prefs,
        seed: (r) async => id = await r.saveCoffee(_swim(photo: photo ? tall : null)),
      );
      unawaited(appRouter.push('/coffee/$id'));
      await settle(tester);
    }

    Future<void> openShare(WidgetTester tester) async {
      await tester.tap(find.byTooltip(l10n.wrappedShare));
      await settle(tester);
      expect(find.byType(ShareScreen), findsOneWidget);
    }

    SharePhotoState photo(WidgetTester tester) => tester.state(find.byType(SharePhoto));
    int width(WidgetTester tester) =>
        tester.widget<SharePhoto>(find.byType(SharePhoto)).image.width;

    /// The app away, so that nothing is left running.
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    }

    testWidgets('the sheet opens it, and the X and back leave it', (tester) async {
      await open(tester);
      for (final leave in [
        () => tester.tap(find.byTooltip('Close')),
        () => tester.binding.handlePopRoute(),
      ]) {
        await openShare(tester);
        expect(width(tester), 300);
        await leave();
        await settle(tester, 12);
        expect(find.byType(ShareScreen), findsNothing);
        expect(find.text('Compare'), findsOneWidget);
      }
    });

    testWidgets('only the sheet of the library has the button', (tester) async {
      await open(tester);
      expect(find.byTooltip('Share'), findsOneWidget);
      await tester.runAsync(() => repo.addToWishlist(id));
      unawaited(appRouter.push('/wishlist/coffee/$id'));
      await settle(tester, 20);
      expect(find.text('Compare'), findsOneWidget);
      expect(find.byTooltip('Share'), findsNothing);
    });

    testWidgets('the header has no button unless it is asked for', (tester) async {
      // As the sheets of the catalog and of the wishlist use it.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoffeeSheetHeader(coffee: _swim(), compareKey: 'c'),
          ),
        ),
      );
      expect(find.text('Compare'), findsOneWidget);
      expect(find.byIcon(Icons.share_outlined), findsNothing);
    });

    testWidgets('both buttons start at the left when there is no origin', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: CoffeeSheetHeader(
                coffee: Coffee(name: 'Alpha'),
                compareKey: 'c',
                onShare: () {},
              ),
            ),
          ),
        ),
      );
      Rect seen(IconData icon) => tester.getRect(
        find.ancestor(of: find.byIcon(icon), matching: find.byType(Material)).first,
      );
      final share = seen(Icons.share_outlined), compare = seen(Icons.compare_arrows);
      expect(share.size, const Size.square(32));
      expect(share.left, 20);
      expect(compare.left, share.right + 8);
      expect(compare.height, share.height);
      expect(compare.top, share.top);
    });

    testWidgets('a coffee that is gone closes it', (tester) async {
      await open(tester);
      unawaited(appRouter.push('/coffee/9999/share'));
      await settle(tester, 12);
      expect(find.byType(ShareScreen), findsNothing);
    });

    testWidgets('Gallery changes the photo, and only here', (tester) async {
      await open(tester);
      await openShare(tester);
      await tester.tap(find.text('Gallery'));
      await settle(tester);
      expect(width(tester), 300, reason: 'nothing was chosen');

      answer = () async => wide;
      await tester.tap(find.byIcon(Icons.image_outlined));
      await settle(tester);
      expect(width(tester), 900);
      expect(asked.last, containsPair('maxWidth', 2160.0));

      // What cannot be opened leaves the one there was.
      final broken = File('${folder.path}/broken.jpg')..writeAsStringSync('no');
      answer = () async => broken.path;
      await tester.tap(find.text('Gallery'));
      await settle(tester);
      expect(width(tester), 900);

      answer = () async => throw PlatformException(code: 'no');
      await tester.tap(find.text('Gallery'));
      await settle(tester);
      expect(find.byType(SnackBar), findsNothing);

      final kept = await tester.runAsync(() => repo.getCoffee(id));
      expect(kept!.photoPath, tall);
      await close(tester);
    });

    testWidgets('one photo is asked for at a time', (tester) async {
      await open(tester, photo: false);
      await openShare(tester);
      expect(find.byType(CoffeeDrawing), findsWidgets);
      expect(find.byType(SharePhoto), findsNothing);
      final late = Completer<Object?>();
      answer = () => late.future;
      await tester.tap(find.text('Camera'));
      await tester.tap(find.text('Gallery'));
      await settle(tester);
      expect(asked, hasLength(1));
      expect(asked.single['source'], 0, reason: 'the camera');
      late.complete(wide);
      await settle(tester);
      expect(width(tester), 900);
    });

    testWidgets('says when there is no camera', (tester) async {
      await open(tester);
      await openShare(tester);
      answer = () async => throw PlatformException(code: 'camera_access_denied');
      await tester.tap(find.text('Camera'));
      await settle(tester);
      expect(find.text('Camera unavailable'), findsOneWidget);
      expect(width(tester), 300);
      await close(tester);
    });

    testWidgets('the fingers move the photo and make it bigger', (tester) async {
      await open(tester);
      await openShare(tester);
      final center = tester.getCenter(find.byType(SharePhoto));
      await tester.dragFrom(center, const Offset(0, 5000));
      await tester.pump();
      final down = photo(tester).view;
      expect(down.zoom, 1);
      expect(down.offset.dx, 0);
      expect(down.offset.dy, greaterThan(0));

      final a = await tester.startGesture(center - const Offset(20, 0));
      final b = await tester.startGesture(center + const Offset(20, 0));
      for (var i = 0; i < 5; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
      }
      await a.up();
      await b.up();
      await tester.pump();
      expect(photo(tester).view.zoom, greaterThan(1.5));

      // Another photo starts again.
      answer = () async => wide;
      await tester.tap(find.text('Gallery'));
      await settle(tester);
      expect(photo(tester).view.zoom, 1);
      expect(photo(tester).view.offset, Offset.zero);
    });

    for (final size in const [Size(360, 780), Size(360, 640)]) {
      testWidgets('Share sends 1080 × 1920 from ${size.width} × ${size.height}', (tester) async {
        await open(tester, size: size);
        await openShare(tester);
        await tester.tap(find.text('Share'));
        await tester.tap(find.text('Share'));
        await settle(tester, 12);
        expect(sent.single, endsWith('brewari.png'));
        final (width, height, corner) = (await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(await File(sent.single).readAsBytes());
          final image = (await codec.getNextFrame()).image;
          final data = await image.toByteData();
          return (image.width, image.height, data!.getUint32(0));
        }))!;
        expect((width, height), (1080, 1920));
        expect(corner, 0xFFF5E8FF, reason: 'the corners of the screen are not in it');
        expect(find.byType(ShareScreen), findsOneWidget);

        onSend = () async => throw PlatformException(code: 'no');
        await tester.tap(find.text('Share'));
        await settle(tester, 12);
        expect(find.text("Couldn't share the image"), findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('fits a narrow phone with big letters', (tester) async {
      await open(tester, size: const Size(320, 640), text: 2, prefs: {'language': 'catalan'});
      expect(tester.takeException(), isNull);
      await openShare(tester);
      expect(tester.takeException(), isNull);
      final share = tester.getRect(find.text('Comparteix'));
      expect(share.right, lessThan(320 - 16));
      expect(share.left, greaterThan(tester.getRect(find.byIcon(Icons.image_outlined)).right));
      useLanguage('en');
    });

    testWidgets('a taller phone shares out the room around the bar', (tester) async {
      await open(tester, size: const Size(360, 900));
      await openShare(tester);
      final picture = tester.getRect(find.byType(SharePicture));
      final bar = tester.getRect(find.byTooltip('Close'));
      expect(picture, const Rect.fromLTWH(0, 0, 360, 640));
      expect(bar.topLeft, const Offset(28, 28));
      // 900 − 640 − 108 = 152: half above the bar.
      final circle = find.ancestor(
        of: find.byIcon(Icons.photo_camera_outlined),
        matching: find.byType(InkWell),
      );
      expect(tester.getRect(circle), const Rect.fromLTWH(26, 640 + 76 + 14, 50, 50));
    });
  });

  testWidgets('the published photo comes when it is here', (tester) async {
    final folder = Directory.systemTemp.createTempSync('brewari_share_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final entry = CatalogEntry(
      CatalogCoffee.fromJson(
        coffeeJson(
          'swim',
          name: 'Night Swim',
          extra: {
            'photo': {'front': '/img/swim/front.webp', 'thumb': '/img/swim/thumb.webp'},
          },
        ),
      )!,
      roasterName: 'Pocket Comet',
    );
    final photos = _LatePhotos(folder);
    late int id;
    await pumpLibrary(
      tester,
      seed: (r) async => id = await r.addFromCatalog(entry),
      overrides: [catalogPhotosProvider.overrideWithValue(photos)],
    );
    unawaited(appRouter.push('/coffee/$id/share'));
    await settle(tester);
    expect(find.byType(CoffeeDrawing), findsOneWidget);
    photos.front.complete(File((await tester.runAsync(() => _photo(folder, 'front', 40, 50)))!));
    await settle(tester);
    expect(tester.widget<SharePhoto>(find.byType(SharePhoto)).image.width, 40);
  });
}

/// A published photo that is still on its way.
class _LatePhotos extends CatalogPhotos {
  _LatePhotos(Directory folder) : super(content: FakeContent().client, directory: folder);

  final front = Completer<File?>();

  @override
  File? cached(String path) => null;

  @override
  Future<File?> fetch(String path) => path.contains('front') ? front.future : Future.value();
}
