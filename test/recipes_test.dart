import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/core/router.dart';
import 'package:brewari/data/coffee_repository.dart';
import 'package:brewari/domain/equipment.dart';
import 'package:brewari/domain/models.dart';
import 'package:brewari/features/common/catalog_photo.dart';
import 'package:brewari/features/common/widgets.dart';
import 'package:brewari/features/detail/recipes_section.dart';
import 'package:brewari/features/recipes/recipe_screen.dart';
import 'package:brewari/features/recipes/recipes_screen.dart';

import 'catalog/fake_content.dart';
import 'library_harness.dart';

void main() {
  final day = DateTime(2026, 11, 1);

  Future<Equipment> save(CoffeeRepository r, EquipmentType type, String name) async {
    final e = Equipment.fromTemplate(type, name: name);
    e.id = await r.saveEquipment(e);
    return e;
  }

  group('RecipePour', () {
    String? ratio(EquipmentType type, Map<String, Object?> values) => RecipePour.of(
            Recipe(coffeeId: 1, equipmentId: 1, drink: 'D', values: values),
            Equipment.fromTemplate(type, name: 'E'))
        ?.ratioText;

    test('coffee to cup or to water, without a needless decimal', () {
      expect(ratio(EquipmentType.espressoMachine, {'dose': 18, 'yield': 36}), '1:2');
      expect(ratio(EquipmentType.espressoMachine, {'dose': 18, 'yield': 27}), '1:1.5');
      expect(ratio(EquipmentType.espressoMachine, {'dose': 18.1, 'yield': 36}), '1:2');
      expect(ratio(EquipmentType.pourOver, {'dose': 15, 'water': 250}), '1:17');
    });

    test('none without both amounts', () {
      expect(ratio(EquipmentType.pourOver, {'dose': 15}), isNull);
      expect(ratio(EquipmentType.pourOver, {'dose': 0, 'water': 250}), isNull);
      expect(ratio(EquipmentType.moka, {'dose': 15}), isNull);
      expect(ratio(EquipmentType.superAutomatic, {'volume': 40}), isNull);
    });
  });

  group('the Recipes tab', () {
    Future<void> seed(CoffeeRepository r) async {
      final v60 = await save(r, EquipmentType.pourOver, 'V60');
      final lelit = await save(r, EquipmentType.espressoMachine, 'Lelit');
      final photo = jsonEncode(coffeeJson('zeta', extra: {
        'photo': {'front': '/img/x/front.webp', 'thumb': '/img/x/thumb.webp'},
      }));
      final open = await r.saveCoffee(
          Coffee(name: 'Zeta', roaster: 'Cafés Órbita', catalogSnapshot: photo));
      final sealed = await r.saveCoffee(Coffee(name: 'Alfa', roaster: 'Nomad'));
      final finished = await r.saveCoffee(Coffee(name: 'Beta', roaster: 'Nomad'));
      await r.savePurchase(Purchase(coffeeId: open, date: day, openedDate: day));
      await r.savePurchase(Purchase(coffeeId: sealed, date: day));
      await r.savePurchase(
          Purchase(coffeeId: finished, date: day, openedDate: day, finishedDate: day));
      Future<void> recipe(int coffee, Equipment e, String drink, {bool favourite = false}) =>
          r.saveRecipe(Recipe(
              coffeeId: coffee,
              equipmentId: e.id!,
              drink: drink,
              isFavorite: favourite,
              values: {...?templateFor(e.type).defaults[drink]}));
      await recipe(sealed, v60, 'Filter', favourite: true);
      await recipe(finished, v60, 'Filter');
      await recipe(open, lelit, 'Espresso');
      await recipe(open, v60, 'Filter', favourite: true);
    }

    double top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

    Future<void> open(WidgetTester tester) async {
      await pumpLibrary(tester, seed: seed, size: const Size(360, 1200));
      appRouter.go('/recipes');
      await settle(tester);
    }

    testWidgets('leads with the open coffees, the favourite recipe first', (tester) async {
      await open(tester);
      expect([for (final l in tester.widgetList<SectionLabel>(find.byType(SectionLabel))) l.text],
          ['Open coffees', 'V60']);
      expect(find.text('Zeta'), findsNWidgets(2));
      // Its equipment is said on the row, as there is no heading for it.
      expect(top(tester, 'Filter · V60'), lessThan(top(tester, 'Espresso · Lelit')));
      expect(top(tester, 'Espresso · Lelit'), lessThan(top(tester, 'Alfa')));
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Filter · Nomad'), findsNWidgets(2));
    });

    testWidgets('shows the catalog photo', (tester) async {
      await open(tester);
      expect(
          find.descendant(of: find.byType(RecipesScreen), matching: find.byType(CatalogPhotoImage)),
          findsNWidgets(2));
    });

    testWidgets('finds without accents, every word anywhere', (tester) async {
      await open(tester);
      for (final (text, found) in [
        ('cafes orbita', 2),
        ('ESPRESSO zeta', 1),
        ('Órbita', 2),
        ('zeta nomad', 0),
        ('·', 0),
      ]) {
        await tester.enterText(find.byType(TextField), text);
        await settle(tester);
        expect(find.text('Zeta'), findsNWidgets(found), reason: text);
      }
    });

    testWidgets('has no heading for open coffees when none is open', (tester) async {
      await pumpLibrary(tester, seed: (r) async {
        final v60 = await save(r, EquipmentType.pourOver, 'V60');
        final c = await r.saveCoffee(Coffee(name: 'Alfa'));
        await r.saveRecipe(Recipe(coffeeId: c, equipmentId: v60.id!, drink: 'Filter'));
      });
      appRouter.go('/recipes');
      await settle(tester);
      expect(find.text('OPEN COFFEES'), findsNothing);
      expect(find.text('Alfa'), findsOneWidget);
    });
  });

  group('a recipe', () {
    Future<void> open(WidgetTester tester,
        {double textScale = 1, String language = 'english', String? note}) async {
      late int id;
      await pumpLibrary(tester,
          textScale: textScale,
          size: const Size(320, 1600),
          prefs: {'language': language}, seed: (r) async {
        final v60 = Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60');
        v60.params.add(EquipmentParam(key: 'pours', label: 'Pours', kind: ParamKind.text));
        final e = await r.saveEquipment(v60);
        final c = await r.saveCoffee(Coffee(name: 'Alfa'));
        id = await r.saveRecipe(Recipe(coffeeId: c, equipmentId: e, drink: 'Filter', name: 'Mine',
            values: {'dose': 15, 'water': 250, 'water_temp': 93, 'grind': 22, 'bloom': 45,
              'total_time': 180, 'pours': ?note}));
      });
      appRouter.push('/recipe/$id');
      await settle(tester);
    }

    testWidgets('leads with the coffee, the water and their ratio', (tester) async {
      await open(tester, note: 'Three slow pours');
      for (final text in ['15 g', '1:17', '250 g', '93 °C', '22', '45 s', '3:00']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.widgetWithText(RecipeValueRow, 'Three slow pours'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      await open(tester, textScale: 2);
      // On one line, and two values to a row.
      expect(tester.getRect(find.text('250 g')).height,
          lessThanOrEqualTo(tester.getRect(find.text('15 g')).height));
      expect(tester.getTopLeft(find.text('3:00')).dy,
          greaterThan(tester.getTopLeft(find.text('93 °C')).dy + 40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('its copy is named in the language of the app', (tester) async {
      await open(tester, language: 'catalan');
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duplica'));
      await settle(tester);
      expect(find.text('Mine còpia'), findsOneWidget);
    });
  });
}
