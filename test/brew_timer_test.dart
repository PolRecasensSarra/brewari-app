import 'package:brewari/core/router.dart';
import 'package:brewari/data/coffee_repository.dart';
import 'package:brewari/domain/equipment.dart';
import 'package:brewari/domain/models.dart';
import 'package:brewari/features/recipes/brew_timer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_harness.dart';

void main() {
  group('brewMarks', () {
    List<(String, int)> marks(EquipmentType type, Map<String, Object?> values,
            [List<EquipmentParam> more = const []]) =>
        [
          for (final m in brewMarks(Recipe(coffeeId: 1, equipmentId: 1, drink: 'D', values: values),
              Equipment.fromTemplate(type, name: 'E')..params.addAll(more)))
            (m.label, m.seconds),
        ];

    test('the times of the recipe, the first one first', () {
      expect(marks(EquipmentType.pourOver, {'total_time': 180, 'bloom': 45, 'dose': 15}),
          [('Bloom', 45), ('Total time', 180)]);
      expect(marks(EquipmentType.espressoMachine, {'time': 28.4, 'dose': 18}), [('Time', 28)]);
      expect(
          marks(EquipmentType.espressoMachine, {'time': 28, 'pre': 6}, [
            EquipmentParam(key: 'pre', label: 'Pre', kind: ParamKind.number, unit: 's'),
          ]),
          [('Pre', 6), ('Time', 28)]);
    });

    test('one for each time, and none without any', () {
      expect(marks(EquipmentType.pourOver, {'total_time': 45, 'bloom': 45}), hasLength(1));
      expect(marks(EquipmentType.pourOver, {'total_time': 0, 'dose': 15}), isEmpty);
      expect(marks(EquipmentType.moka, {'dose': 15}), isEmpty);
      expect(brewMarks(Recipe(coffeeId: 1, equipmentId: 1, drink: 'D'), null), isEmpty);
    });
  });

  group('the timer', () {
    late int signals;
    late DateTime Function() now;

    Future<void> open(WidgetTester tester, EquipmentType type, Map<String, Object?> values,
        {Size size = const Size(360, 780),
        double textScale = 1,
        Duration Function()? ahead}) async {
      signals = 0;
      now = () => tester.binding.clock.now().add(ahead?.call() ?? Duration.zero);
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('brewari/brew');
      messenger.setMockMethodCallHandler(channel, (_) async => signals++);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      late int id;
      await pumpLibrary(tester, size: size, textScale: textScale, overrides: [
        brewClockProvider.overrideWithValue(() => now()),
      ], seed: (CoffeeRepository r) async {
        final e = await r.saveEquipment(Equipment.fromTemplate(type, name: 'Mine'));
        final c = await r.saveCoffee(Coffee(name: 'Alfa'));
        id = await r.saveRecipe(
            Recipe(coffeeId: c, equipmentId: e, drink: 'Espresso', values: values, notes: 'N\n' * 30));
      });
      appRouter.push('/recipe/$id');
      await settle(tester);
    }

    Future<void> start(WidgetTester tester) async {
      await tester.tap(find.text('Timer'));
      await tester.pump();
    }

    /// The clock as a screen reader says it, null at rest.
    String? clock(WidgetTester tester) {
      final at = find.byWidgetPredicate((w) =>
          w is Semantics && RegExp(r'^\d+:\d\d$').hasMatch(w.properties.label ?? ''));
      if (at.evaluate().isEmpty) return null;
      return tester.widget<Semantics>(at).properties.label;
    }

    Finder button(String label) =>
        find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);
    final stop = button('Stop');
    final close = button('Close');

    /// It stays until the cross is tapped.
    Future<void> closes(WidgetTester tester, String at) async {
      expect(stop, findsNothing);
      await tester.pump(const Duration(minutes: 5));
      expect(clock(tester), at);
      await tester.tap(close);
      await tester.pump();
      expect(clock(tester), isNull);
      expect(find.text('Timer'), findsOneWidget);
    }

    const v60 = {'dose': 15, 'water': 250, 'bloom': 45, 'total_time': 180};
    const shot = {'dose': 18, 'yield': 36, 'time': 28};

    testWidgets('is not there without a time', (tester) async {
      await open(tester, EquipmentType.moka, {'dose': 15});
      expect(find.byType(BrewTimerBar), findsNothing);
    });

    testWidgets('of a filter signals each time and ends by itself', (tester) async {
      await open(tester, EquipmentType.pourOver, v60);
      await start(tester);
      expect(clock(tester), '0:00');
      expect(find.text('Bloom until 0:45'), findsOneWidget);
      await tester.pump(const Duration(seconds: 44));
      expect((clock(tester), signals), ('0:44', 0));
      await tester.pump(const Duration(seconds: 2));
      expect((clock(tester), signals), ('0:46', 1));
      expect(find.text('Until 3:00'), findsOneWidget);
      await tester.pump(const Duration(seconds: 134));
      expect((clock(tester), signals), ('3:00', 2));
      expect(find.text('Ready'), findsOneWidget);
      await closes(tester, '3:00');
    });

    testWidgets('of a filter says what was left when it is stopped, and starts again at zero',
        (tester) async {
      await open(tester, EquipmentType.pourOver, v60);
      await start(tester);
      await tester.pump(const Duration(milliseconds: 32200));
      expect(close, findsNothing);
      await tester.tap(stop);
      await tester.pump();
      expect(find.text('Stopped · 2:28 under'), findsOneWidget);
      await closes(tester, '0:32');
      await start(tester);
      expect(clock(tester), '0:00');
    });

    testWidgets('of an espresso goes past its time until it is stopped', (tester) async {
      await open(tester, EquipmentType.espressoMachine, shot);
      await start(tester);
      await tester.pump(const Duration(milliseconds: 28200));
      expect((clock(tester), signals), ('0:28', 1));
      expect(find.textContaining('over'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect((clock(tester), signals), ('0:31', 1));
      expect(find.text('3 s over'), findsOneWidget);
      await tester.tap(stop);
      await tester.pump(const Duration(milliseconds: 300));
      // A second tap in the same place, too soon.
      await tester.tap(close);
      await tester.pump();
      expect(find.text('Stopped · 3 s over'), findsOneWidget);
      await closes(tester, '0:31');
    });

    for (final (ms, text) in [(25200, 'Stopped · 3 s under'), (28200, 'Ready')]) {
      testWidgets('of an espresso says «$text»', (tester) async {
        await open(tester, EquipmentType.espressoMachine, shot);
        await start(tester);
        await tester.pump(Duration(milliseconds: ms));
        await tester.tap(stop);
        await tester.pump();
        expect(find.text(text), findsOneWidget);
        await closes(tester, brewTime(ms ~/ 1000));
      });
    }

    testWidgets('of a forgotten espresso stops at twice its time', (tester) async {
      await open(tester, EquipmentType.espressoMachine, shot);
      await start(tester);
      await tester.pump(const Duration(milliseconds: 55800));
      expect(clock(tester), '0:55');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Stopped · 28 s over'), findsOneWidget);
      await closes(tester, '0:56');
    });

    testWidgets('counts the time the phone slept, without a late signal', (tester) async {
      var slept = Duration.zero;
      await open(tester, EquipmentType.pourOver, v60, ahead: () => slept);
      await start(tester);
      slept = const Duration(seconds: 100);
      await tester.pump(const Duration(milliseconds: 200));
      expect((clock(tester), signals), ('1:40', 0));
      slept = const Duration(seconds: 300);
      await tester.pump(const Duration(milliseconds: 200));
      expect((clock(tester), signals), ('3:00', 0));
      expect(find.text('Ready'), findsOneWidget);
    });

    testWidgets('stops and goes back to zero on leaving the recipe', (tester) async {
      await open(tester, EquipmentType.pourOver, v60);
      final route = appRouter.routerDelegate.currentConfiguration.last.matchedLocation;
      await start(tester);
      await tester.pump(const Duration(seconds: 40));
      appRouter.pop();
      await settle(tester, 12);
      expect(find.byType(BrewTimerBar), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      expect(signals, 0);
      appRouter.push(route);
      await settle(tester);
      expect(clock(tester), isNull);
      expect(find.text('Timer'), findsOneWidget);
    });

    testWidgets('keeps counting when the recipe is marked as a favourite', (tester) async {
      await open(tester, EquipmentType.pourOver, v60);
      await start(tester);
      await tester.pump(const Duration(seconds: 10));
      await tester.tap(find.byIcon(Icons.favorite_border));
      await settle(tester);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(clock(tester), '0:10');
    });

    testWidgets('leaves the values of the recipe in sight on a small phone', (tester) async {
      await open(tester, EquipmentType.pourOver, {...v60, 'water_temp': 93, 'grind': 22},
          size: const Size(360, 560));
      await start(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final panel = tester.getRect(find.byType(BrewTimerBar)).top;
      expect(tester.getRect(find.text('3:00').first).bottom, lessThan(panel));
      expect(tester.getRect(find.text('250 g')).top, greaterThan(56));
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      await open(tester, EquipmentType.espressoMachine, shot,
          size: const Size(320, 640), textScale: 2);
      expect(tester.takeException(), isNull);
      await start(tester);
      await tester.pump(const Duration(seconds: 31));
      expect(tester.takeException(), isNull);
      await tester.tap(stop);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
