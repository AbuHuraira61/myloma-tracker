import 'package:bizentra/data/backup.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/features/inventory/adjustments.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Store store;
  late String business;
  late StockLedger ledger;
  Future<Store> open() =>
      Store.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
  setUp(() async {
    store = await open();
    await store.createBusiness('Inventory test', 'PKR');
    business = (await store.businesses()).single['id'] as String;
    await store.addProduct(business, 'Rice', 'R1', 200, 2);
    ledger = StockLedger(store, business);
  });
  tearDown(() => store.db.close());

  Future<void> post(
    String id,
    int count,
    int cost, {
    bool opening = false,
  }) async {
    await ledger.reconcile(
      (await ledger.products()).single,
      counted: count,
      unitCost: cost,
      opening: opening,
      reason: 'Count',
      document: id,
    );
  }

  test('opening equity, gain, weighted shrinkage and final residual', () async {
    await post('start', 2, 100, opening: true);
    await post('gain', 3, 102);
    await post('loss', 2, 0);
    expect((await ledger.products()).single['stock_value'], 202);
    await post('deplete', 0, 0);
    expect((await ledger.products()).single['stock_value'], 0);
    expect(await store.balances(business), {
      'Inventory': 0,
      'Opening equity': -200,
      'Expenses': 200,
    });
    expect(
      await store.db.query('audit', where: "action='stock_count'"),
      hasLength(4),
    );
    expect(await store.db.query('outbox'), hasLength(4));
    await expectLater(
      store.reverseCash(
        business: business,
        original: 'start',
        replacement: 'reverse',
        reason: 'Invalid',
      ),
      throwsStateError,
    );
    final copy = await open();
    try {
      await BackupService(copy).restore(await BackupService(store).snapshot());
      expect(await copy.balances(business), await store.balances(business));
      final id = (await ledger.products()).single['id'] as String;
      expect(await StockLedger(copy, business).history(id), hasLength(4));
    } finally {
      await copy.db.close();
    }
  });

  test(
    'reject stale counts, duplicate documents and cross-business input',
    () async {
      final before = (await ledger.products()).single;
      await post('start', 4, 10, opening: true);
      await expectLater(
        ledger.reconcile(
          before,
          counted: 6,
          unitCost: 12,
          opening: false,
          reason: 'Count',
          document: 'late',
        ),
        throwsStateError,
      );
      await expectLater(post('again', 8, 15, opening: true), throwsStateError);
      await expectLater(post('start', 2, 0), throwsA(isA<DatabaseException>()));
      await expectLater(post('negative', -1, 0), throwsStateError);
      await expectLater(
        StockLedger(store, 'different').reconcile(
          (await ledger.products()).single,
          counted: 1,
          unitCost: 0,
          opening: false,
          reason: 'Count',
          document: 'foreign',
        ),
        throwsStateError,
      );
      expect((await ledger.products()).single['stock'], 4);
      expect(await store.db.query('movement'), hasLength(1));
    },
  );
}
