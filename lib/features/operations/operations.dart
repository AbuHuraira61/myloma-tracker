import '../../data/store.dart';

/// Current open items include earlier days. Sales, cash flow and journal
/// activity use the operator's local calendar day, including reversals.
class Operations {
  final int netSales, cashFlow;
  final List<DbRow> collect, pay, reorder, activity;
  const Operations(
    this.netSales,
    this.cashFlow,
    this.collect,
    this.pay,
    this.reorder,
    this.activity,
  );

  static Future<Operations> read(
    Store store,
    String business, {
    DateTime? date,
  }) async {
    final local = (date ?? DateTime.now()).toLocal();
    final day = [
      business,
      DateTime(local.year, local.month, local.day).toUtc().toIso8601String(),
      DateTime(
        local.year,
        local.month,
        local.day + 1,
      ).toUtc().toIso8601String(),
    ];
    return store.db.transaction((tx) async {
      final totals =
          (await tx.rawQuery("""
        SELECT COALESCE(SUM(CASE WHEN j.account='Sales' THEN j.credit-j.debit ELSE 0 END),0) sales,
          COALESCE(SUM(CASE WHEN j.account='Cash' THEN j.debit-j.credit ELSE 0 END),0) cash
        FROM document d JOIN journal j ON d.id=j.document
        WHERE d.business=? AND d.created>=? AND d.created<?
      """, day)).single;
      final open = await tx.rawQuery(
        """
        SELECT d.id,d.party,d.created,d.kind,p.name,p.phone,d.note,
          d.total-d.paid-COALESCE(SUM(a.amount),0) AS outstanding
        FROM document d JOIN party p ON p.business=d.business AND p.id=d.party
        LEFT JOIN allocation a ON a.invoice=d.id
        WHERE d.business=? AND d.kind IN ('sale','purchase') AND d.paid<d.total
        GROUP BY d.id HAVING outstanding>0 ORDER BY d.created,d.rowid
      """,
        [business],
      );
      final low = await tx.rawQuery(
        """
        SELECT p.id,p.name,p.sku,p.reorder,COALESCE(SUM(m.quantity),0) AS stock
        FROM product p LEFT JOIN movement m ON m.product=p.id
        WHERE p.business=? AND NOT EXISTS (SELECT 1 FROM service s WHERE s.product=p.id) GROUP BY p.id HAVING stock<=p.reorder
        ORDER BY stock,p.name COLLATE NOCASE
      """,
        [business],
      );
      final activity = await tx.rawQuery("""
        SELECT d.id,d.created,d.note,d.total,p.name,r.original,
        CASE WHEN d.kind='expense' AND EXISTS (SELECT 1 FROM movement m WHERE m.document=d.id)
          THEN 'Stock count' ELSE d.kind END AS kind
        FROM document d LEFT JOIN party p ON p.id=d.party AND p.business=d.business
        LEFT JOIN reversal r ON r.replacement=d.id
        WHERE d.business=? AND d.created>=? AND d.created<? ORDER BY d.created DESC,d.rowid DESC
      """, day);
      return Operations(
        totals['sales'] as int,
        totals['cash'] as int,
        open.where((r) => r['kind'] == 'sale').toList(),
        open.where((r) => r['kind'] == 'purchase').toList(),
        low,
        activity,
      );
    });
  }

  static Future<void> settle(
    Store store,
    String business,
    DbRow invoice,
    int amount,
    String document,
  ) async {
    if (amount <= 0 || amount > (invoice['outstanding'] as int)) {
      throw StateError('Enter a positive amount within the open balance.');
    }
    await store.postMoney(
      business: business,
      document: document,
      kind: invoice['kind'] == 'sale' ? 'receipt' : 'payment',
      party: invoice['party'] as String,
      amount: amount,
      note: '',
      allocations: {invoice['id'] as String: amount},
    );
  }
}
