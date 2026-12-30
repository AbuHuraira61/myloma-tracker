import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/data/backup.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/features/inventory/adjustments.dart';
import 'package:bizentra/features/operations/company_view.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  Future<Store> open() async {
    final store = await Store.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(store.db.close);
    return store;
  }

  test(
    'service invoices, POS and regular drafts are independent and restore correctly',
    () async {
      final store = await open();
      final b = await store.createWorkspace('Studio', 'PKR', 'Services');
      await store.addService(b, 'Consulting', 700);
      final product = (await store.products(b)).single;
      expect(product['service'], 1);
      expect(await StockLedger(store, b).products(), isEmpty);
      await store.saveDraft(b, true, {'id': 'regular'});
      final lines = [InvoiceLine(product['id'] as String, 2, 700)];
      await store.postInvoice(
        business: b,
        document: 'sale',
        sale: true,
        lines: lines,
        paid: 1400,
        clearDraft: false,
      );
      expect((await store.loadDraft(b, true))!['id'], 'regular');
      expect(await store.balances(b), {'Cash': 1400, 'Sales': -1400});
      expect(await store.db.query('movement'), isEmpty);
      await expectLater(
        store.postInvoice(
          business: b,
          document: 'buy',
          sale: false,
          lines: lines,
          paid: 1400,
        ),
        throwsStateError,
      );
      expect((await store.documents(b)).length, 1);
      final copy = await open();
      await BackupService(copy).restore(await BackupService(store).snapshot());
      expect((await copy.products(b)).single['service'], 1);
      expect((await copy.businesses()).single['mode'], 'Services');
      await copy.reverseCash(
        business: b,
        original: 'sale',
        replacement: 'undo',
        reason: 'cancel',
      );
      expect((await copy.balances(b))['Sales'], 0);
      expect(await copy.db.query('movement'), isEmpty);
    },
  );
  test('opening units and their ledger post together or roll back', () async {
    final s = await open();
    final b = await s.createWorkspace('Shop', 'USD', 'Retail');
    final ledger = StockLedger(s, b);
    Future<void> add(int cost) => ledger.createProduct(
      name: 'Tea',
      sku: '',
      price: 150,
      count: 4,
      cost: cost,
      reorder: 1,
    );
    await expectLater(add(0), throwsStateError);
    expect(await s.products(b), isEmpty);
    await add(100);
    expect((await s.products(b)).single['stock'], 4);
    expect(await s.balances(b), {'Inventory': 400, 'Opening equity': -400});
    await s.setMode(b, 'Wholesale');
    expect((await s.businesses()).single['mode'], 'Wholesale');
  });
  test(
    'company summary separates currencies and shows empty businesses',
    () async {
      final s = await open();
      final b = await s.createWorkspace('Management', 'USD', 'Management');
      await s.createWorkspace('Warehouse', 'PKR', 'Wholesale');
      await s.postMoney(
        business: b,
        document: 'shipping',
        kind: 'expense',
        amount: 200,
        note: '',
      );
      final rows = await companySummary(s);
      expect(rows.length, 2);
      expect(rows.first['profit'], 0);
      expect(rows.last['profit'], -200);
      expect(rows.last['currency'], 'USD');
    },
  );
  test(
    'legacy v3 restore defaults to retail and preserves stock goods',
    () async {
      final s = await open();
      final b = await s.createWorkspace('Old', 'PKR', 'Retail');
      await s.addProduct(b, 'Tea', 'TEA', 100, 1);
      final backup = await BackupService(s).snapshot();
      backup['schema'] = 3;
      (backup['tables'] as Map)
        ..remove('workspace')
        ..remove('service');
      final copy = await open();
      await BackupService(copy).restore(backup);
      expect((await copy.businesses()).single['mode'], 'Retail');
      expect((await copy.products(b)).single['service'], 0);
    },
  );

  test('existing v3 file upgrades without losing its catalog', () async {
    final folder = await Directory.systemTemp.createTemp('bizentra-upgrade');
    final path = folder.path + '/shop.db';
    try {
      final db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (d, _) async {
            for (final sql in Store.schema) {
              await d.execute(sql);
            }
            await Store.migrateV2(d);
            await Store.migrateV3(d);
          },
        ),
      );
      await db.insert('business', {
        'id': 'shop',
        'name': 'Shop',
        'currency': 'PKR',
      });
      await db.insert('product', {
        'id': 'one',
        'business': 'shop',
        'name': 'Tea',
        'sku': 'T',
        'price': 100,
        'reorder': 0,
      });
      await db.close();
      final store = await Store.open(path: path, factory: databaseFactoryFfi);
      try {
        expect(await store.db.getVersion(), 4);
        expect((await store.products('shop')).single['name'], 'Tea');
        expect((await store.businesses()).single['mode'], 'Retail');
        await store.addService('shop', 'Delivery', 100);
        expect((await store.products('shop')).length, 2);
      } finally {
        await store.db.close();
      }
    } finally {
      await folder.delete(recursive: true);
    }
  });
}
