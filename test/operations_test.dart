import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/features/operations/operations.dart';

void main() {
  sqfliteFfiInit();
  test(
    'operations scope, service exclusion, invoice-specific receipts and stock threshold',
    () async {
      final store = await Store.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      final b = await store.createWorkspace('Shop', 'PKR', 'Retail');
      final other = await store.createWorkspace('Other', 'PKR', 'Retail');
      await store.addProduct(b, 'Tea', 'T', 400, 1);
      final p = (await store.products(b)).single['id'] as String;
      await store.addService(b, 'Installation', 500);
      await store.addParty(b, 'Partner', '', 'both');
      final party = (await store.parties(b)).single['id'] as String;
      await store.postInvoice(
        business: b,
        document: 'purchase',
        sale: false,
        lines: [InvoiceLine(p, 3, 100)],
        party: party,
        paid: 100,
      );
      for (final id in ['first', 'second']) {
        await store.postInvoice(
          business: b,
          document: id,
          sale: true,
          lines: [InvoiceLine(p, 1, 400)],
          party: party,
          paid: 50,
        );
      }
      final before = await Operations.read(store, b);
      expect(before.netSales, 800);
      expect(before.cashFlow, 0);
      expect(before.reorder.single['id'], p);
      expect(before.activity.length, 3);
      expect(before.collect.length, 2);
      expect(before.pay.single['outstanding'], 200);
      final second = before.collect.last;
      await Operations.settle(store, b, second, 350, 'receipt');
      await Operations.settle(store, b, before.pay.single, 100, 'payment');
      final after = await Operations.read(store, b);
      expect(after.cashFlow, 250);
      expect(after.collect.single['id'], 'first');
      expect(after.pay.single['outstanding'], 100);
      await expectLater(
        Operations.settle(store, b, second, 350, 'stale'),
        throwsStateError,
      );
      expect((await Operations.read(store, b)).activity.length, 5);
      final empty = await Operations.read(store, other);
      expect([
        ...empty.reorder,
        ...empty.collect,
        ...empty.pay,
        ...empty.activity,
      ], isEmpty);
      final old = await Operations.read(store, b, date: DateTime(2001, 1, 1));
      expect(old.activity, isEmpty);
      expect(old.cashFlow, 0);
      expect(old.netSales, 0);
    },
  );
}
