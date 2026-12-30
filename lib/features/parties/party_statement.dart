import '../../data/store.dart';

/// Invoice age is measured in local calendar days. No due date is inferred.
int ageBand(DateTime issued, DateTime asOf) {
  DateTime date(DateTime t) => DateTime.utc(t.year, t.month, t.day);
  final days = date(asOf.toLocal()).difference(date(issued.toLocal())).inDays;
  return days <= 30
      ? 0
      : days <= 60
      ? 1
      : days <= 90
      ? 2
      : 3;
}

class StatementEntry {
  final DbRow row;
  final int receivable, payable;
  StatementEntry(this.row, this.receivable, this.payable);

  String get reference => row['id'] as String;
  String get shortId => reference.split('-').first;
  String get kind => row['kind'] as String;
  String get label =>
      row['original'] != null
          ? '$kind reversal'
          : row['replacement'] != null
          ? '$kind (reversed)'
          : kind;
  String get note => row['note'] as String;
  int get total => (row['total'] as int) * (row['original'] == null ? 1 : -1);
  int get open => row['outstanding'] as int;
  DateTime get issued => DateTime.parse(row['created'] as String).toLocal();
  String get date => issued.toIso8601String().split('T').first;

  bool matches(String query) => '$reference $label $note $date'
      .toLowerCase()
      .contains(query.trim().toLowerCase());
}

class PartyStatement {
  final String name, phone, role, currency, business;
  final DateTime asOf;
  final List<StatementEntry> entries;
  final List<int> collect, pay;
  int get receivable => entries.isEmpty ? 0 : entries.first.receivable;
  int get payable => entries.isEmpty ? 0 : entries.first.payable;

  PartyStatement._(
    this.name,
    this.phone,
    this.role,
    this.currency,
    this.business,
    this.asOf,
    this.entries,
    this.collect,
    this.pay,
  );

  static Future<PartyStatement> load(
    Store store,
    String business,
    String party,
  ) => store.db.transaction((tx) async {
    final profiles = await tx.rawQuery(
      '''
          SELECT p.name, p.role, p.phone, b.name AS company, b.currency
          FROM party p JOIN business b ON b.id=p.business
          WHERE p.business=? AND p.id=?
        ''',
      [business, party],
    );
    if (profiles.isEmpty) throw StateError('Party not found.');
    final profile = profiles.single;
    final rows = await tx.rawQuery(
      '''
          SELECT d.*, r.original, o.replacement,
            CASE WHEN d.kind IN ('sale','purchase')
              AND r.original IS NULL AND o.replacement IS NULL
              THEN d.total-d.paid-COALESCE((SELECT SUM(amount) FROM allocation
                WHERE invoice=d.id),0) ELSE 0 END AS outstanding,
            SUM(CASE WHEN j.account='Receivables' THEN j.debit-j.credit ELSE 0 END) AS ar,
            SUM(CASE WHEN j.account='Payables' THEN j.credit-j.debit ELSE 0 END) AS ap
          FROM document d JOIN journal j ON j.document=d.id
          LEFT JOIN reversal r ON r.replacement=d.id
          LEFT JOIN reversal o ON o.original=d.id
          WHERE d.business=? AND d.party=?
          GROUP BY d.id ORDER BY d.created,d.rowid
        ''',
      [business, party],
    );
    final now = DateTime.now();
    final entries = <StatementEntry>[];
    final collect = List.filled(4, 0);
    final pay = List.filled(4, 0);
    var dueIn = 0;
    var dueOut = 0;
    for (final row in rows) {
      dueIn += row['ar'] as int;
      dueOut += row['ap'] as int;
      final entry = StatementEntry(row, dueIn, dueOut);
      entries.add(entry);
      if (entry.open > 0) {
        final bands = entry.kind == 'sale' ? collect : pay;
        bands[ageBand(entry.issued, now)] += entry.open;
      }
    }
    return PartyStatement._(
      profile['name'] as String,
      profile['phone'] as String,
      profile['role'] as String,
      profile['currency'] as String,
      profile['company'] as String,
      now,
      entries.reversed.toList(),
      collect,
      pay,
    );
  });
}
