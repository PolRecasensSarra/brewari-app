import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/data/db/app_database.dart';
import 'package:brewari/data/db/schema.dart';
import 'package:brewari/data/freshness_notifications.dart';
import 'package:brewari/data/sync/library_items.dart';
import 'package:brewari/data/widgets/widget_data.dart';
import 'package:brewari/data/coffee_repository.dart';
import 'package:brewari/domain/coffee_filter.dart';
import 'package:brewari/domain/enums.dart';
import 'package:brewari/domain/freshness.dart';
import 'package:brewari/domain/models.dart';
import 'package:brewari/features/common/widgets.dart';
import 'package:brewari/features/library/coffee_card.dart';
import 'package:brewari/features/library/open_coffee_cards.dart';
import 'package:brewari/l10n/l10n.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';
import 'library_harness.dart';

/// Bags in the freezer, where they do not age.
void main() {
  final roast = DateTime(2026, 11, 1);
  DateTime day(int n) => DateTime(2026, 11, 1 + n);
  final coffee = Coffee(id: 1, name: 'Beans');

  group('freshness', () {
    Freshness of(int now,
            {int? frozen, List<FreezerStay> stays = const [], int? opened, int? finished}) =>
        Freshness.of(coffee,
            roastDate: roast,
            openedDate: opened == null ? null : day(opened),
            frozenDate: frozen == null ? null : day(frozen),
            freezerStays: stays,
            now: day(now))!;

    test('stops on the day it goes in', () {
      final f = of(90, frozen: 10);
      expect((f.stage, f.daysSinceRoast, f.frozenSince), (FreshnessStage.peak, 10, day(10)));
      expect((f.summary, f.shortSummary), ('Frozen', 'Frozen'));
      expect(of(90).stage, FreshnessStage.past);
    });

    test('goes on where it was when it comes out', () {
      final f = of(55, stays: [(from: day(10), to: day(55))]);
      expect((f.stage, f.daysSinceRoast), (FreshnessStage.peak, 10));
      expect((f.roastDate, f.agedFrom, f.bestUntil), (roast, day(45), day(87)));
      expect(f.summary, 'At its best · day 10');
    });

    test('the rest that was left is still to do', () {
      final f = of(33, stays: [(from: day(3), to: day(33))]);
      expect((f.stage, f.readyOn), (FreshnessStage.resting, day(37)));
      expect(f.summary, 'Resting · ready in 4 days');
    });

    test('adds up several times in the freezer', () {
      final stays = [(from: day(10), to: day(20)), (from: day(25), to: day(45))];
      expect(of(50, stays: stays).daysSinceRoast, 20);
      expect(of(80, stays: stays, frozen: 50).daysSinceRoast, 20);
    });

    test('of the days since it was opened, only those after opening count', () {
      // Opened on day 5, best for 30 days: until day 35, and 20 more.
      expect(of(40, opened: 5, stays: [(from: day(10), to: day(30))]).bestUntil, day(55));
      // Out of the freezer before it was opened.
      expect(of(40, opened: 35, stays: [(from: day(10), to: day(30))]).bestUntil, day(62));
    });

    test('a clock change loses no day', () {
      final f = Freshness.of(coffee,
          roastDate: DateTime(2027, 3, 1),
          freezerStays: [(from: DateTime(2027, 3, 20), to: DateTime(2027, 4, 9))],
          now: DateTime(2027, 4, 10))!;
      expect(f.daysSinceRoast, 20);
    });
  });

  group('the bag', () {
    test('thaw keeps the time it was in, and nothing of the same day', () {
      final p = Purchase(coffeeId: 1, frozenDate: DateTime(2026, 11, 11, 22));
      expect((p.isFrozen, p.wasFrozen), (true, true));
      p.thaw(DateTime(2026, 11, 11, 23));
      expect((p.isFrozen, p.wasFrozen), (false, false));
      p.thaw(DateTime(2026, 12, 1));
      expect(p.freezerStays, isEmpty);

      p.frozenDate = DateTime(2026, 11, 11, 22);
      p.thaw(DateTime(2026, 11, 13, 8));
      expect(p.freezerStays, [(from: DateTime(2026, 11, 11), to: DateTime(2026, 11, 13))]);
      expect((p.isFrozen, p.wasFrozen), (false, true));
    });

    test('goes to a row and back', () {
      final p = Purchase(
          coffeeId: 1, frozenDate: day(30), freezerStays: [(from: day(1), to: day(9))]);
      final back = Purchase.fromRow(p.toRow());
      expect((back.frozenDate, back.freezerStays.single), (day(30), (from: day(1), to: day(9))));
      expect(Purchase(coffeeId: 1).toRow()['freezer_json'], isNull);
      for (final odd in ['', '{}', '[[1]]', '["a"]', 7]) {
        expect(freezerStaysFrom(odd), isEmpty, reason: '$odd');
      }
    });

    test('the days open do not count those in the freezer', () {
      final p = Purchase(
          coffeeId: 1,
          openedDate: day(5),
          freezerStays: [(from: day(1), to: day(7)), (from: day(10), to: day(40))]);
      expect(p.daysOpen, isNull);
      p.finishedDate = day(50);
      expect(p.daysOpen, 13);
    });

    Purchase bag(int id, int bought, {int? opened, int? finished, int? frozen}) => Purchase(
        id: id,
        coffeeId: 1,
        date: day(bought),
        openedDate: opened == null ? null : day(opened),
        finishedDate: finished == null ? null : day(finished),
        frozenDate: frozen == null ? null : day(frozen));

    test('one kept in the freezer stays at home when a newer one is finished', () {
      final kept = bag(1, 0, frozen: 1), done = bag(2, 10, opened: 11, finished: 20);
      expect(bagsAtHome([kept, done]), [kept]);
      kept.thaw(day(30));
      expect(bagsAtHome([kept, done]), [kept]);
      expect(currentBag([kept, done]), kept);
    });

    test('the current one is not in the freezer if another is in the same state', () {
      final frozen = bag(1, 0, frozen: 1), sealed = bag(2, 5);
      expect(currentBag([frozen, sealed]), sealed);
      expect(currentBag([frozen]), frozen);
      final open = bag(3, 0, opened: 3), openFrozen = bag(4, 0, opened: 9, frozen: 10);
      expect(currentBag([frozen, sealed, openFrozen, open]), open);
      expect(currentBag([frozen, sealed, openFrozen]), openFrozen);
    });
  });

  group('the library', () {
    test('says the same as the bags: at home, current and apart', () async {
      final repo = await openTestRepo(separate: true);
      final id = await repo.saveCoffee(Coffee(name: 'Kenya'));
      Future<void> bag(int bought, {int? opened, int? finished, int? frozen}) =>
          repo.savePurchase(Purchase(
              coffeeId: id,
              date: day(bought),
              roastDate: day(bought),
              openedDate: opened == null ? null : day(opened),
              finishedDate: finished == null ? null : day(finished),
              frozenDate: frozen == null ? null : day(frozen)));
      await bag(0, frozen: 1);
      await bag(1, frozen: 2);
      await bag(5, opened: 6, finished: 9);
      await bag(10);
      await bag(11, opened: 14, frozen: 15);
      await bag(12, opened: 13);

      final home = await repo.search(const CoffeeFilter(shelf: ShelfView.atHome));
      expect(
          {for (final i in home) (i.state, i.frozenDate, i.roastDate, i.bagCount)},
          {
            (BagState.open, null, day(12), 1),
            (BagState.open, day(15), day(11), 1),
            (BagState.unopened, null, day(10), 1),
            (BagState.unopened, day(1), day(0), 2),
          });
      expect([for (final b in await repo.openBags()) b.bag.roastDate], [day(12), day(11)]);

      Future<void> sameCurrent() async {
        final item = (await repo.search(const CoffeeFilter())).single;
        final now = currentBag((await repo.getDetail(id))!.purchases)!;
        expect((item.roastDate, item.frozenDate), (now.roastDate, now.frozenDate));
      }

      await sameCurrent();
      final bags = (await repo.getDetail(id))!.purchases;
      for (final n in [12, 11, 10, 1]) {
        await repo.deletePurchase(bags.firstWhere((p) => p.roastDate == day(n)).id!);
        await sameCurrent();
      }
      // Only the frozen one and the newer one, finished.
      expect((await repo.search(const CoffeeFilter())).single.state, BagState.unopened);
    });

    test('a v14 library upgrades', () async {
      sqfliteFfiInit();
      final path = tempDbPath('v14');
      final old = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(
            version: 14,
            onCreate: (db, _) async {
              await createCoreTables(db);
              await createEquipmentTables(db);
              await createWishlistTable(db);
              await createSyncTables(db);
              await migrateToV13(db);
              for (final column in ['frozen_date', 'freezer_json']) {
                await db.execute('ALTER TABLE purchases DROP COLUMN $column');
              }
            },
          ));
      await old.close();
      final repo = CoffeeRepository(await AppDatabase.open(databaseFactoryFfi, path));
      addTearDown(repo.close);
      final id = await repo.saveCoffee(Coffee(name: 'Kenya'));
      await repo.savePurchase(Purchase(
          coffeeId: id, frozenDate: day(3), freezerStays: [(from: day(1), to: day(2))]));
      final bag = (await repo.getDetail(id))!.purchases.single;
      expect((bag.frozenDate, bag.freezerStays.length), (day(3), 1));
    });

    test('the freezer travels to the cloud', () {
      final shape = itemShapes['purchase']!;
      final row = shape.row({'date': 0, 'frozen_date': 5, 'freezer_json': '[[1,2]]'})!;
      expect((row['frozen_date'], row['freezer_json']), (5, '[[1,2]]'));
    });
  });

  CoffeeListItem item(String name,
          {bool open = false, int? frozen, List<FreezerStay> stays = const [], bool roasted = true}) =>
      CoffeeListItem(Coffee(id: 1, name: name), null, 1,
          roastDate: roasted ? roast : null,
          openedDate: open ? day(8) : null,
          frozenDate: frozen == null ? null : day(frozen),
          freezerStays: stays,
          state: open ? BagState.open : BagState.unopened,
          bagCount: 1);

  test('no reminders from the freezer; after it, moved on', () {
    List<PlannedReminder> plan(CoffeeListItem i, int now) =>
        FreshnessNotifications.planReminders([i], day(now));
    expect(plan(item('A', frozen: 3), 4), isEmpty);
    final after = plan(item('A', stays: [(from: day(3), to: day(33))]), 33);
    expect([for (final r in after) r.when], [
      day(37).add(const Duration(hours: 10)),
      DateTime(2026, 11, 1 + 65, 10),
    ]);
  });

  test('ground coffee needs no rest after the freezer either', () {
    // In on the day it was roasted, out early on a later one.
    final ground = CoffeeListItem(Coffee(id: 1, name: 'A'), null, 1,
        roastDate: roast,
        bagForm: CoffeeForm.ground,
        freezerStays: [(from: roast, to: day(20))],
        state: BagState.unopened,
        bagCount: 1);
    final plan = FreshnessNotifications.planReminders(
        [ground], day(20).add(const Duration(hours: 8)));
    expect([for (final r in plan) r.id], [14]);
  });

  test('the widgets get it, those in the freezer at the end', () {
    final data = widgetData(
      openBags: const [],
      atHome: [
        item('Frozen', frozen: 10, roasted: false),
        item('Out', stays: [(from: day(10), to: day(20))]),
        item('Open frozen', open: true, frozen: 10),
        item('Open', open: true),
      ],
      origins: const {},
      photoOf: (_) => null,
    );
    final bags = [for (final b in data['atHome']! as List) b as Map<String, Object?>];
    expect([for (final b in bags) b['name']], ['Open', 'Open frozen', 'Out', 'Frozen']);
    expect([for (final b in bags) b['frozen']], [null, '2026-11-11', null, '2026-11-11']);
    expect([for (final b in bags) b['aged']], [null, null, '2026-11-11', null]);
    expect(bags.first.containsKey('frozen') || bags.first.containsKey('aged'), isFalse);
    expect(jsonEncode(data), isNotEmpty);
  });

  group('screens', () {
    final now = DateTime.now();
    DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);

    /// Kenya with one bag, and the app at its page.
    Future<CoffeeRepository> pumpBag(WidgetTester tester, Purchase Function(int id) bag,
        {Size size = const Size(360, 1700)}) async {
      final repo = await pumpLibrary(tester, size: size, seed: (r) async {
        final id = await r.saveCoffee(Coffee(name: 'Kenya', rating: 4));
        await r.savePurchase(bag(id));
      });
      await tester.tap(find.text('Kenya').first);
      await settle(tester, 12);
      return repo;
    }

    Future<Purchase> saved(WidgetTester tester, CoffeeRepository repo) async =>
        (await tester.runAsync(() => repo.getDetail(1)))!.purchases.single;

    Future<void> tap(WidgetTester tester, Finder what) async {
      await tester.ensureVisible(what);
      await tester.pump();
      await tester.tap(what);
      await settle(tester, 12);
    }

    testWidgets('freeze, undo, freeze and thaw a sealed bag', (tester) async {
      final repo = await pumpBag(
          tester, (id) => Purchase(coffeeId: id, date: ago(20), roastDate: ago(20)));
      expect(find.text('Open this bag'), findsOneWidget);
      await tap(tester, find.text('Freeze'));
      expect(find.text('Bag frozen'), findsOneWidget);
      expect(find.byType(FrozenBadge), findsOneWidget);
      expect(find.text('Thaw'), findsOneWidget);
      expect(find.text('Open this bag'), findsNothing);
      expect((await saved(tester, repo)).isFrozen, isTrue);

      await tap(tester, find.text('Undo'));
      expect((await saved(tester, repo)).wasFrozen, isFalse);
      expect(find.text('Freeze'), findsOneWidget);
    });

    testWidgets('an open bag in the freezer can only be thawed', (tester) async {
      final repo = await pumpBag(
          tester,
          (id) => Purchase(
              coffeeId: id,
              date: ago(60),
              roastDate: ago(60),
              openedDate: ago(52),
              frozenDate: ago(45)));
      expect(find.text('Mark as finished'), findsNothing);
      expect(find.textContaining('best until'), findsNothing);
      expect(find.textContaining('frozen\u00A0'), findsOneWidget);
      await tap(tester, find.text('Thaw'));
      expect(find.text('Bag thawed'), findsOneWidget);
      expect(find.text('At its best'), findsOneWidget);
      expect(find.text('Mark as finished'), findsOneWidget);
      expect(find.text('Freeze'), findsOneWidget);
      expect((await saved(tester, repo)).freezerStays, [(from: ago(45), to: ago(0))]);
    });

    testWidgets('a bag past its best has nothing to keep', (tester) async {
      await pumpBag(tester, (id) => Purchase(coffeeId: id, date: ago(90), roastDate: ago(90)));
      expect(find.text('Open this bag'), findsOneWidget);
      expect(find.text('Freeze'), findsNothing);
    });

    testWidgets('frozen without a roast date says so too', (tester) async {
      await pumpBag(tester, (id) => Purchase(coffeeId: id, date: ago(9), frozenDate: ago(3)));
      expect(find.byType(FrozenBadge), findsOneWidget);
      expect(find.textContaining('Unopened · frozen'), findsOneWidget);
      expect(find.text('Add roast date'), findsOneWidget);
    });

    testWidgets('the switch of the form', (tester) async {
      final repo = await pumpBag(tester,
          (id) => Purchase(coffeeId: id, date: ago(20), roastDate: ago(20), frozenDate: ago(8)));
      await tap(tester, find.byTooltip('Edit bag').first);
      Switch toggle() => tester.widget<Switch>(find.byType(Switch));
      final since = find.textContaining('since ');
      expect(toggle().value, isTrue);
      final before = tester.widget<Text>(since).data;

      // Off and on again by mistake: the day it went in is not lost.
      await tap(tester, find.byType(Switch));
      expect((toggle().value, since.evaluate().isEmpty), (false, true));
      expect(find.text('At its best · day 12'), findsOneWidget);
      await tap(tester, find.byType(Switch));
      expect(tester.widget<Text>(since).data, before);

      // Another day, from the calendar.
      await tap(tester, since);
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(tester.widget<Text>(since).data, before);

      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('Save changes'));
      final bag = await saved(tester, repo);
      expect(bag.isFrozen, isFalse);
      expect(bag.freezerStays, [(from: ago(8), to: ago(0))]);
    });

    testWidgets('frozen on the day it was bought it stays, what came before does not', (tester) async {
      final repo = await pumpBag(
          tester,
          (id) => Purchase(
              coffeeId: id,
              date: ago(1),
              roastDate: ago(20),
              frozenDate: ago(0),
              freezerStays: [(from: ago(1), to: ago(0))]));
      await tap(tester, find.byTooltip('Edit bag').first);
      Switch toggle() => tester.widget<Switch>(find.byType(Switch));

      // On the same day it can be.
      final bought = find.text('Today').at(0);
      await tap(tester, bought);
      expect(toggle().value, isTrue);
      await tap(tester, find.text('Save changes'));
      final bag = await saved(tester, repo);
      expect(bag.isFrozen, isTrue);
      expect(bag.freezerStays, isEmpty);
    });

    testWidgets('a purchase moved past the freezer, and back', (tester) async {
      final repo = await pumpBag(tester,
          (id) => Purchase(coffeeId: id, date: ago(20), roastDate: ago(20), frozenDate: ago(8)));
      await tap(tester, find.byTooltip('Edit bag').first);
      Switch toggle() => tester.widget<Switch>(find.byType(Switch));
      expect(toggle().value, isTrue);
      await tap(tester, find.text('Yesterday').at(1));
      expect(toggle().value, isFalse);

      // On again, it is from today, and its calendar opens.
      await tap(tester, find.byType(Switch));
      await tap(tester, find.textContaining('since '));
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(tester.takeException(), isNull);

      await tap(tester, find.text('Save changes'));
      final bag = await saved(tester, repo);
      expect(DateUtils.isSameDay(bag.frozenDate, ago(0)), isTrue);
      expect(bag.freezerStays, isEmpty);
    });

    testWidgets('a purchase in the future corrected: not frozen in the future', (tester) async {
      final repo = await pumpBag(
          tester,
          (id) => Purchase(
              coffeeId: id, date: ago(-5), roastDate: ago(20), frozenDate: ago(-5)));
      await tap(tester, find.byTooltip('Edit bag').first);
      await tap(tester, find.text('Yesterday').at(1));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tap(tester, find.text('Save changes'));
      expect((await saved(tester, repo)).wasFrozen, isFalse);
    });

    testWidgets('off, bought later and on: from today', (tester) async {
      final repo = await pumpBag(tester,
          (id) => Purchase(coffeeId: id, date: ago(20), roastDate: ago(20), frozenDate: ago(8)));
      await tap(tester, find.byTooltip('Edit bag').first);
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('Yesterday').at(1));
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('Save changes'));
      final bag = await saved(tester, repo);
      expect(DateUtils.isSameDay(bag.frozenDate, ago(0)), isTrue);
      expect(bag.freezerStays, isEmpty);
    });

    testWidgets('on and off by mistake leaves no trace', (tester) async {
      final repo = await pumpBag(
          tester, (id) => Purchase(coffeeId: id, date: ago(20), roastDate: ago(20)));
      await tap(tester, find.byTooltip('Edit bag').first);
      await tap(tester, find.byType(Switch));
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('Save changes'));
      expect((await saved(tester, repo)).wasFrozen, isFalse);
    });

    testWidgets('finished from the form, it leaves the freezer that day', (tester) async {
      final repo = await pumpBag(
          tester,
          (id) => Purchase(
              coffeeId: id,
              date: ago(20),
              roastDate: ago(20),
              openedDate: ago(12),
              frozenDate: ago(8)));
      await tap(tester, find.byTooltip('Edit bag').first);
      await tap(tester, find.text('Today').last);
      expect(find.byType(Switch), findsNothing);
      await tap(tester, find.text('Save changes'));
      final bag = await saved(tester, repo);
      expect((bag.isFinished, bag.frozenDate, bag.daysOpen), (true, null, 4));
      expect(find.textContaining('lasted 4 days'), findsWidgets);
    });

    Future<void> pumpHome(WidgetTester tester,
            {double textScale = 1, double width = 360}) =>
        pumpLibrary(tester, size: Size(width, 2600), textScale: textScale, seed: (r) async {
          Future<void> bag(int id, {bool open = false, bool frozen = false, bool roasted = true}) =>
              r.savePurchase(Purchase(
                  coffeeId: id,
                  date: ago(20),
                  roastDate: roasted ? ago(20) : null,
                  openedDate: open ? ago(9) : null,
                  frozenDate: frozen ? ago(4) : null));
          final both = await r.saveCoffee(Coffee(name: 'Both'));
          await bag(both, open: true);
          await bag(both, open: true, frozen: true);
          await bag(both);
          await bag(both, frozen: true);
          await bag(await r.saveCoffee(Coffee(name: 'Undated')), frozen: true, roasted: false);
          await bag(await r.saveCoffee(Coffee(name: 'Sealed')));
        });

    testWidgets('At home: at the end of their list, the same coffee twice', (tester) async {
      await pumpHome(tester);
      final open = tester.widgetList<OpenCoffeeCard>(find.byType(OpenCoffeeCard)).toList();
      expect([for (final c in open) (c.item.frozenDate != null, c.hero)],
          [(false, true), (true, false)]);
      expect(find.byKey(const ValueKey('open-frozen')), findsOneWidget);
      expect(find.textContaining('Since '), findsOneWidget);
      final sealed = tester.widgetList<CoffeeCard>(find.byType(CoffeeCard)).toList();
      expect([for (final c in sealed) c.item.frozenDate != null], [false, false, true, true]);
      expect(find.descendant(of: find.byType(CoffeeCard), matching: find.byType(FrozenBadge)),
          findsNWidgets(2));

      // Its page opens and closes: no two photos fly with the same name.
      await tester.tap(find.text('Both').first);
      await settle(tester, 12);
      expect(tester.takeException(), isNull);
    });

    testWidgets('At home with large text on a small phone', (tester) async {
      await pumpHome(tester, textScale: 2, width: 320);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an open one without a roast date', (tester) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: OpenCoffeeCard(item('Kenya', open: true, frozen: 10, roasted: false),
                  width: 320))));
      expect(find.text('Frozen'), findsOneWidget);
      expect(find.text('Since Nov 11'), findsOneWidget);
    });

    testWidgets('the texts in Catalan and Spanish', (tester) async {
      addTearDown(() => useLanguage('en'));
      useLanguage('ca');
      expect((l10n.freezeBag, l10n.thawBag, l10n.bagFrozen), ('Congela', 'Descongela', 'Congelada'));
      expect(withDay(l10n.frozenSince('11 de nov.')), "Des de l'11 de nov.");
      expect(withDay(l10n.bagFrozenOnAfter('1 de nov.')), "congelada l'1 de nov.");
      useLanguage('es');
      expect((l10n.freezeBag, l10n.thawBag), ('Congelar', 'Descongelar'));
      expect(l10n.inFreezerSince('16 nov'), 'desde el 16 nov');
    });
  });
}
