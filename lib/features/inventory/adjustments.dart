import '../../data/store.dart';
import '../../domain/money.dart';

/// A signed difference between a physical count and a ledger snapshot.
class StockChange {
  final int quantity, value;
  final bool opening;
  const StockChange._(this.quantity, this.value, this.opening);

  factory StockChange.fromCount(
    DbRow row,
    int counted,
    int unitCost,
    bool opening,
  ) {
    final stock = row['stock'] as int;
    final value = row['stock_value'] as int;
    final delta = counted - stock;
    if (counted < 0 ||
        counted > 999999999 ||
        delta == 0 ||
        stock < 0 ||
        value < 0) {
      throw StateError(
        'Enter a different, non-negative stock count up to 999999999.',
      );
    }
    if (opening && row['entries'] != 0) {
      throw StateError('Opening stock requires a product with no movements.');
    }
    if (delta > 0 && (unitCost <= 0 || unitCost > 99999999999)) {
      throw StateError('Enter a positive unit cost.');
    }
    // Match sales costing including residual minor units on full depletion.
    final change =
        delta > 0
            ? BigInt.from(unitCost) * BigInt.from(delta)
            : (BigInt.from(value) * BigInt.from(delta)) ~/ BigInt.from(stock);
    if (change == BigInt.zero ||
        change.abs() > BigInt.from(999999999999999) ||
        !(change + BigInt.from(value)).isValidInt) {
      throw StateError('The stock value is outside the supported range.');
    }
    return StockChange._(delta, change.toInt(), opening);
  }

  List<JournalLine> get entries => [
    JournalLine('Inventory', value > 0 ? value : 0, value < 0 ? -value : 0),
    JournalLine(
      opening ? 'Opening equity' : 'Expenses',
      value < 0 ? -value : 0,
      value > 0 ? value : 0,
    ),
  ];
}

class StockLedger {
  final Store store;
  final String business;
  const StockLedger(this.store, this.business);

  static const _snapshot = '''
    SELECT p.*, COALESCE(SUM(m.quantity),0) AS stock,
      COALESCE(SUM(m.value),0) AS stock_value, COUNT(m.id) AS entries
    FROM product p LEFT JOIN movement m ON m.product=p.id
    WHERE p.business=?''';

  Future<List<DbRow>> products() => store.db.rawQuery(
    '$_snapshot GROUP BY p.id ORDER BY p.name COLLATE NOCASE',
    [business],
  );

  Future<List<DbRow>> history(String product) => store.db.rawQuery(
    '''
    SELECT d.created,d.note,d.kind,m.quantity,m.value,a.action
    FROM movement m JOIN document d ON d.id=m.document
    JOIN product p ON p.id=m.product
    LEFT JOIN audit a ON a.document=d.id AND a.action='stock_count'
    WHERE d.business=? AND p.business=? AND p.id=?
    ORDER BY d.created DESC,m.rowid DESC LIMIT 100''',
    [business, business, product],
  );

  Future<void> reconcile(
    DbRow snapshot, {
    required int counted,
    required int unitCost,
    required bool opening,
    required String reason,
    required String document,
  }) async {
    if (reason.trim().isEmpty || document.trim().isEmpty) {
      throw StateError('Enter a reason for the stock change.');
    }
    await store.db.transaction((tx) async {
      final rows = await tx.rawQuery('$_snapshot AND p.id=? GROUP BY p.id', [
        business,
        snapshot['id'],
      ]);
      if (rows.isEmpty ||
          [
            'entries',
            'stock',
            'stock_value',
            'sku',
            'name',
          ].any((key) => snapshot[key] != rows.single[key])) {
        throw StateError(
          'Stock changed. Go back and refresh before recounting.',
        );
      }
      final row = rows.single;
      final change = StockChange.fromCount(row, counted, unitCost, opening);
      final journal = change.entries;
      validateJournal(journal);
      final stamp = Store.now();
      final event = {
        'business': business,
        'document': document,
        'created': stamp,
      };
      final label = opening ? 'Opening stock' : 'Stock count';
      final note =
          "$label · ${row['name']} (${row['sku']}) · ${row['stock']} → $counted · ${reason.trim()}";
      await tx.insert('document', {
        'id': document,
        'business': business,
        'kind': 'expense',
        'total': change.value.abs(),
        'paid': change.value.abs(),
        'note': note,
        'created': stamp,
      });
      await tx.insert('movement', {
        'id': Store.id(),
        'document': document,
        'product': row['id'],
        'quantity': change.quantity,
        'value': change.value,
      });
      for (final line in journal) {
        await tx.insert('journal', {
          'id': Store.id(),
          'document': document,
          'account': line.account,
          'debit': line.debit,
          'credit': line.credit,
        });
      }
      await tx.insert('audit', {
        ...event,
        'id': Store.id(),
        'action': 'stock_count',
      });
      await tx.insert('outbox', {...event, 'id': document, 'version': 1});
    });
  }
}
