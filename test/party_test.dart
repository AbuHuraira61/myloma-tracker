import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/features/parties/party_statement.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test('age bands use calendar days and inclusive boundaries', () {
    final now = DateTime(2026, 12, 30);
    expect(
      [
        for (final days in [0, 30, 31, 60, 61, 90, 91])
          ageBand(DateTime(2026, 12, 30 - days, 23), now),
      ],
      [0, 0, 1, 1, 2, 2, 3],
    );
  });

  test('separate receivables and payables after partial settlements', () async {
    final store = await Store.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(store.db.close);
    await store.createBusiness('Shop', 'PKR');
    final business = (await store.businesses()).single['id'] as String;
    await store.addParty(business, 'Both', '', 'both');
    final party = (await store.parties(business)).single['id'] as String;
    await store.addProduct(business, 'Paper', 'A', 500, 0);
    final product = (await store.products(business)).single['id'] as String;
    await store.postInvoice(
      business: business,
      document: 'purchase',
      sale: false,
      party: party,
      lines: [InvoiceLine(product, 3, 200)],
      paid: 100,
    );
    await store.postInvoice(
      business: business,
      document: 'sale',
      sale: true,
      party: party,
      lines: [InvoiceLine(product, 1, 500)],
      paid: 50,
    );
    await store.postMoney(
      business: business,
      document: 'r',
      kind: 'receipt',
      amount: 200,
      party: party,
      note: 'Deposit',
    );
    await store.postMoney(
      business: business,
      document: 'p',
      kind: 'payment',
      amount: 100,
      party: party,
      note: '',
    );
    final s = await PartyStatement.load(store, business, party);
    expect(s.receivable, 250);
    expect(s.payable, 400);
    expect(s.collect, [250, 0, 0, 0]);
    expect(s.pay, [400, 0, 0, 0]);
    expect(s.entries.singleWhere((e) => e.matches('DEPOSIT')).reference, 'r');
    await expectLater(
      PartyStatement.load(store, 'other', party),
      throwsStateError,
    );
  });
}
