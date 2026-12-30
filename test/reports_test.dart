import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/features/reports/report_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'profit excludes tax, honors reversals, dates and workspace scope',
    () async {
      final store = await Store.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      final start = DateTime.now();
      await store.createBusiness('A', 'PKR');
      await store.createBusiness('B', 'USD');
      final businesses = await store.businesses();
      final id = businesses.first['id'] as String;
      await store.postMoney(
        business: businesses.last['id'] as String,
        document: 'hidden',
        kind: 'expense',
        note: '',
        amount: 1500,
      );
      await store.addProduct(id, 'Milk', 'M', 200, 0);
      final product = (await store.products(id)).single['id'] as String;
      await store.postInvoice(
        business: id,
        document: 'buy',
        sale: false,
        lines: [InvoiceLine(product, 2, 100)],
        paid: 200,
      );
      await store.postInvoice(
        business: id,
        document: 'sell',
        sale: true,
        lines: [InvoiceLine(product, 1, 200)],
        paid: 198,
        discount: 20,
        taxBasisPoints: 1000,
      );
      await store.postMoney(
        business: id,
        document: 'cost',
        kind: 'expense',
        note: 'Taxi',
        amount: 60,
      );
      await store.reverseCash(
        business: id,
        original: 'cost',
        replacement: 'undo',
        reason: 'Mistake',
      );
      final rows = await readPostings(store, id, start, DateTime.now());
      expect(rows.length, 4);
      expect(rows.where((row) => row.matches('taxi')).single.id, 'cost');
      final result = aggregate(rows, Grouping.party).single;
      expect(result.amount(Measure.profit), BigInt.from(80));
      expect(result.amount(Measure.tax), BigInt.from(18));
      expect(result.amount(Measure.expenses), BigInt.zero);
      expect(result.amount(Measure.cash), BigInt.from(-2));
      expect(
        await readPostings(store, id, DateTime(2000), DateTime(2001)),
        isEmpty,
      );
    },
  );

  test('CSV quotes untrusted names and retains exact negative minor units', () {
    final group = ReportGroup(' =SUM(1,2)"');
    group.totals[Measure.cash] = -BigInt.one;
    expect(
      reportCsv([group], [Measure.cash], 'USD'),
      contains('''"' =SUM(1,2)""",0,-0.01'''),
    );
    expect(
      decimalAmount(BigInt.parse('9223372036854775808')),
      '92233720368547758.08',
    );
  });

  test('same party name does not merge independent account IDs', () {
    final rows = [
      for (final id in ['a', 'b'])
        Posting('s$id', 'sale', id, 'Alex', '', DateTime(2026, 2), {}),
    ];
    expect(aggregate(rows, Grouping.party).length, 2);
    expect(aggregate(rows, Grouping.month).length, 1);
  });
}
