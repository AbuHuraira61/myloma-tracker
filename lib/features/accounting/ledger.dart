import '../../data/store.dart';

class Ledger {
  final Store store;
  final String business;
  const Ledger(this.store, this.business);

  Future<List<DbRow>> document(String id) => store.db.rawQuery(
    '''
    SELECT j.account,j.debit,j.credit,a.action,d.created FROM journal j
    JOIN document d ON d.id=j.document
    LEFT JOIN audit a ON a.id=(SELECT id FROM audit WHERE business=d.business AND document=d.id ORDER BY created DESC LIMIT 1)
    WHERE d.business=? AND d.id=? ORDER BY j.rowid
  ''',
    [business, id],
  );

  Future<List<DbRow>> account(String name, {int offset = 0}) =>
      store.db.rawQuery(
        '''
    SELECT d.id,d.created,d.note,p.name AS party,j.debit,j.credit,
      CASE WHEN a.action='stock_count' THEN 'Stock count' ELSE d.kind END AS kind,
      r.original AS reversal_of
    FROM journal j JOIN document d ON j.document=d.id
    LEFT JOIN party p ON p.id=d.party AND p.business=d.business
    LEFT JOIN audit a ON a.document=d.id AND a.business=d.business AND a.action='stock_count'
    LEFT JOIN reversal r ON r.replacement=d.id
    WHERE d.business=? AND j.account=?
    ORDER BY d.created DESC,d.rowid DESC,j.rowid DESC LIMIT 51 OFFSET ?
  ''',
        [business, name, offset],
      );
}
