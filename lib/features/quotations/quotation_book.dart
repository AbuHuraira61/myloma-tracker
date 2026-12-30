import 'dart:convert';
import '../../data/store.dart';
import '../../domain/money.dart';

/// A quotation preserves the offered prices and names even if the catalog changes.
/// It has no accounting effect. Conversion uses the reserved invoice ID once.
class QuotationBook {
  final Store store;
  final String business;
  const QuotationBook(this.store, this.business);

  Future<void> issue(Map<String, Object?> draft, String reference) async {
    final id = draft['id'] as String;
    final items = draft['items'] as List;
    if (id.isEmpty ||
        reference.trim().isEmpty ||
        items.isEmpty ||
        items.length > 100) {
      throw StateError('Enter a reference and 1–100 products.');
    }
    await store.db.transaction((tx) async {
      final active = await tx.query(
        'draft',
        where: "business=? AND kind='sale'",
        whereArgs: [business],
      );
      if (active.isNotEmpty &&
          jsonDecode(active.single['payload'] as String)['id'] != id) {
        throw StateError('The active sale changed. Reopen it first.');
      }
      final shop =
          (await tx.query(
            'business',
            where: 'id=?',
            whereArgs: [business],
          )).single;
      String customer = 'Walk-in';
      if (draft['party'] != null) {
        final found = await tx.query(
          'party',
          where: "business=? AND id=? AND role IN ('both','customer')",
          whereArgs: [business, draft['party']],
        );
        if (found.isEmpty)
          throw StateError('Select a customer in this business.');
        customer = found.single['name'] as String;
      }
      final lines = <Map<String, Object?>>[];
      int subtotal = 0;
      for (final raw in items) {
        final item = Map<String, Object?>.from(raw as Map);
        final product = await tx.query(
          'product',
          where: 'business=? AND id=?',
          whereArgs: [business, item['product']],
        );
        if (product.isEmpty)
          throw StateError('Product unavailable in this business.');
        final line = InvoiceLine(
          item['product'] as String,
          int.tryParse(item['qty'] as String) ?? 0,
          parseMoney(item['price'] as String),
        );
        subtotal += line.total;
        lines.add({
          ...item,
          'name': product.single['name'],
          'amount': line.total,
        });
      }
      final totals = InvoiceTotals(
        subtotal,
        parseMoney(draft['discount'] as String),
        parseMoney(draft['tax'] as String),
      );
      final payload = {
        ...draft,
        'label': reference.trim(),
        'items': lines,
        'subtotal': subtotal,
        'total': totals.total,
        'taxAmount': totals.tax,
        'shop': shop['name'],
        'currency': shop['currency'],
        'customer': customer,
        'paid': '0',
        'fullPayment': false,
      };
      final key = 'quote:$id';
      if ((await tx.query(
        'draft',
        where: 'business=? AND kind=?',
        whereArgs: [business, key],
      )).isNotEmpty) {
        throw StateError(
          'This sale already has a quotation. Start a new sale to issue another.',
        );
      }
      await tx.insert('draft', {
        'business': business,
        'kind': key,
        'updated': Store.now(),
        'payload': jsonEncode(payload),
      });
      await tx.delete(
        'draft',
        where: "business=? AND kind='sale'",
        whereArgs: [business],
      );
    });
  }

  Future<List<DbRow>> list() => store.db.rawQuery(
    """
    SELECT q.*, d.id AS invoice, r.replacement AS reversed
    FROM draft q LEFT JOIN document d ON d.id=substr(q.kind,7) AND d.business=q.business AND d.kind='sale'
    LEFT JOIN reversal r ON r.original=d.id
    WHERE q.business=? AND q.kind GLOB 'quote:*' ORDER BY q.updated DESC
  """,
    [business],
  );

  Future<void> convert(String key) => store.db.transaction((tx) async {
    if (!key.startsWith('quote:')) throw StateError('Invalid quotation.');
    final quotes = await tx.query(
      'draft',
      where: 'business=? AND kind=?',
      whereArgs: [business, key],
    );
    if (quotes.isEmpty) throw StateError('Quotation unavailable.');
    final id = key.substring(6);
    final payload = quotes.single['payload'] as String;
    if (jsonDecode(payload)['id'] != id)
      throw StateError('Invalid quotation reference.');
    if ((await tx.query(
      'document',
      where: 'id=?',
      whereArgs: [id],
    )).isNotEmpty) {
      throw StateError('This quotation has already been invoiced.');
    }
    if ((await tx.query(
      'draft',
      where: "business=? AND kind IN ('sale',?)",
      whereArgs: [business, 'held:sale:$id'],
    )).isNotEmpty) {
      throw StateError(
        'Finish the current sale or resume the held quotation first.',
      );
    }
    await tx.insert('draft', {
      'business': business,
      'kind': 'sale',
      'updated': Store.now(),
      'payload': payload,
    });
  });
}
