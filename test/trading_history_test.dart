import 'package:bizentra/features/trading/held_orders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Store store;
  late String b, p, q;
  setUp(() async {
    store = await Store.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await store.createBusiness('Shop', 'PKR');
    b = (await store.businesses()).single['id'] as String;
    for (final name in ['Tea', 'Coffee']) {
      await store.addProduct(b, name, name, 150, 0);
    }
    final products = await store.products(b);
    p = products.first['id'] as String;
    q = products.last['id'] as String;
    await store.postInvoice(
      business: b,
      document: 'bulk',
      sale: false,
      lines: [InvoiceLine(p, 2, 100), InvoiceLine(q, 1, 100)],
      discount: 1,
      paid: 299,
      note: 'Early delivery',
    );
  });
  tearDown(() async => store.db.close());
  test(
    'purchase discount conserves inventory, cash and ledger across reversal',
    () async {
      expect((await store.products(b)).map((r) => r['stock_value']), [
        199,
        100,
      ]);
      expect((await store.balances(b))['Inventory'], 299);
      await store.reverseCash(
        business: b,
        original: 'bulk',
        replacement: 'undo',
        reason: 'Duplicate',
      );
      expect((await store.products(b)).map((r) => r['stock_value']), [0, 0]);
      expect((await store.balances(b)).values.every((v) => v == 0), isTrue);
    },
  );
  test('subsequent movement prevents purchase reversal atomically', () async {
    await store.postInvoice(
      business: b,
      document: 'sold',
      sale: true,
      lines: [InvoiceLine(p, 1, 150)],
      paid: 150,
    );
    await expectLater(
      store.reverseCash(
        business: b,
        original: 'bulk',
        replacement: 'undo',
        reason: 'Duplicate',
      ),
      throwsStateError,
    );
    expect((await store.documents(b)).length, 2);
    expect((await store.products(b)).first['stock'], 1);
  });
  test(
    'search spans all pages, treats percent literally, isolates businesses',
    () async {
      for (var i = 0; i < 102; i++) {
        await store.postMoney(
          business: b,
          document: 'fee-$i',
          kind: 'expense',
          amount: 1,
          note: '1%',
        );
      }
      expect(
        (await store.documents(b, search: 'DELIVERY')).single['id'],
        'bulk',
      );
      expect((await store.documents(b, search: '%', offset: 100)).length, 2);
      expect(await store.documents(b, unpaid: true), isEmpty);
      expect(await store.documents('other', search: 'Early'), isEmpty);
    },
  );
  test(
    'held orders survive conflicts, never touch stock and resume once',
    () async {
      final orders = HeldOrders(store, b);
      final active = {
        'id': 'one',
        'items': [
          {'product': p},
        ],
      };
      await store.saveDraft(b, true, active);
      await orders.hold(true, active, 'Counter 1');
      expect(await store.loadDraft(b, true), isNull);
      final key = (await orders.list()).single['kind'] as String;
      await store.saveDraft(b, true, {'id': 'two'});
      await expectLater(orders.resume(key), throwsStateError);
      expect((await store.loadDraft(b, true))!['id'], 'two');
      await store.discardDraft(b, true);
      await expectLater(
        HeldOrders(store, 'another').resume(key),
        throwsStateError,
      );
      expect(await orders.resume(key), isTrue);
      expect((await store.loadDraft(b, true))!['id'], 'one');
      expect(await orders.list(), isEmpty);
      expect((await store.documents(b)).length, 1);
    },
  );
}
