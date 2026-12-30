import 'dart:convert';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/features/quotations/quotation_book.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'quotation preserves offered amounts and converts once without reserving stock',
    () async {
      final store = await Store.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      await store.createBusiness('Shop', 'PKR');
      final b = (await store.businesses()).single['id'] as String;
      await store.addProduct(b, 'Tea', 'tea', 250, 1);
      final p = (await store.products(b)).single['id'] as String;
      final book = QuotationBook(store, b);
      final draft = {
        'id': 'proposed',
        'items': [
          {'product': p, 'qty': '2', 'price': '2.50'},
        ],
        'discount': '1',
        'tax': '10',
        'note': '',
        'fullPayment': true,
        'paid': '4.40',
      };
      await store.saveDraft(b, true, draft);
      await book.issue(draft, 'Cafe');
      expect(await store.loadDraft(b, true), isNull);
      expect(await store.documents(b), isEmpty);
      expect(await store.balances(b), isEmpty);
      await store.updateProduct(b, p, 'Coffee', 'coffee', 400, 1);
      final row = (await book.list()).single;
      final payload = jsonDecode(row['payload'] as String);
      expect(payload['total'], 440);
      expect(payload['items'][0]['name'], 'Tea');
      final key = row['kind'] as String;
      await expectLater(
        QuotationBook(store, 'other').convert(key),
        throwsStateError,
      );
      await book.convert(key);
      expect((await store.loadDraft(b, true))!['paid'], '0');
      await expectLater(book.convert(key), throwsStateError);
      await store.postInvoice(
        business: b,
        document: 'purchase',
        sale: false,
        lines: [InvoiceLine(p, 2, 100)],
        paid: 200,
      );
      await store.postInvoice(
        business: b,
        document: 'proposed',
        sale: true,
        lines: [InvoiceLine(p, 2, 250)],
        paid: 440,
        discount: 100,
        taxBasisPoints: 1000,
      );
      expect((await book.list()).single['invoice'], 'proposed');
      await expectLater(book.convert(key), throwsStateError);
    },
  );
}
