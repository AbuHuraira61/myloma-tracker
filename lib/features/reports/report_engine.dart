import '../../data/store.dart';

enum Grouping { day, month, party }

enum Measure {
  sales('Net sales'),
  purchases('Net purchases'),
  cost('Cost of sales'),
  expenses('Expenses'),
  profit('Operating profit'),
  output('Output tax'),
  input('Input tax'),
  tax('Net tax'),
  cash('Cash movement'),
  inventory('Inventory movement'),
  receivable('Receivables change'),
  payable('Payables change');

  const Measure(this.label);
  final String label;
}

String reportDate(DateTime value) => value.toIso8601String().substring(0, 10);

String decimalAmount(BigInt amount) {
  final digits = amount.abs().toString().padLeft(3, '0');
  final split = digits.length - 2;
  return '${amount.isNegative ? '-' : ''}${digits.substring(0, split)}.${digits.substring(split)}';
}

class Posting {
  final String id, kind, party, name, note;
  final DateTime localDate;
  final Map<Measure, BigInt> amounts;
  Posting(
    this.id,
    this.kind,
    this.party,
    this.name,
    this.note,
    this.localDate,
    this.amounts,
  );

  bool matches(String query) => [
    name,
    kind,
    note,
    id,
  ].any((s) => s.toLowerCase().contains(query.trim().toLowerCase()));
}

class ReportGroup {
  final String label;
  final List<Posting> rows = [];
  final Map<Measure, BigInt> totals = {};
  ReportGroup(this.label);

  void add(Posting posting) {
    rows.add(posting);
    posting.amounts.forEach((key, value) {
      totals[key] = (totals[key] ?? BigInt.zero) + value;
    });
  }

  BigInt amount(Measure measure) => totals[measure] ?? BigInt.zero;
}

List<ReportGroup> aggregate(Iterable<Posting> rows, Grouping by) {
  final groups = <String, ReportGroup>{};
  for (final row in rows) {
    final day = reportDate(row.localDate);
    final key = switch (by) {
      Grouping.day => day,
      Grouping.month => day.substring(0, 7),
      Grouping.party => row.party,
    };
    groups
        .putIfAbsent(
          key,
          () => ReportGroup(
            by == Grouping.party
                ? row.party.isEmpty
                    ? 'No party'
                    : '${row.name} · ${row.party.substring(0, row.party.length < 8 ? row.party.length : 8)}'
                : key,
          ),
        )
        .add(row);
  }
  return groups.values.toList();
}

// Journal signs already encode reversals. Booking date is the device-local
// calendar day. Both boundaries use local midnight to handle DST transitions.
Future<List<Posting>> readPostings(
  Store store,
  String business,
  DateTime from,
  DateTime through,
) async {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(through.year, through.month, through.day + 1);
  if (!end.isAfter(start)) throw ArgumentError('Invalid date range');
  final rows = await store.db.rawQuery(
    '''
    SELECT d.id,d.created,CASE WHEN d.kind='expense' AND EXISTS(SELECT 1 FROM movement m WHERE m.document=d.id) THEN 'Stock count' ELSE d.kind END AS kind,d.party,d.note,p.name,r.original,
      j.account,j.debit,j.credit
    FROM document d JOIN journal j ON j.document=d.id
    LEFT JOIN party p ON p.id=d.party AND p.business=d.business
    LEFT JOIN reversal r ON r.replacement=d.id
    WHERE d.business=? AND d.created>=? AND d.created<?
    ORDER BY d.created DESC,d.id
  ''',
    [business, start.toUtc().toIso8601String(), end.toUtc().toIso8601String()],
  );
  final postings = <Posting>[];
  for (final row in rows) {
    final id = row['id'] as String;
    if (postings.isEmpty || postings.last.id != id) {
      postings.add(
        Posting(
          id,
          '${row['kind']}${row['original'] == null ? '' : ' reversal'}',
          row['party'] as String? ?? '',
          row['name'] as String? ?? 'No party',
          row['note'] as String,
          DateTime.parse(row['created'] as String).toLocal(),
          {},
        ),
      );
    }
    final amounts = postings.last.amounts;
    final value =
        BigInt.from(row['debit'] as int) - BigInt.from(row['credit'] as int);
    void add(Measure metric, BigInt delta) {
      amounts[metric] = (amounts[metric] ?? BigInt.zero) + delta;
    }

    switch (row['account']) {
      case 'Sales':
        add(Measure.sales, -value);
        add(Measure.profit, -value);
      case 'Inventory':
        add(Measure.inventory, value);
        if (row['kind'] == 'purchase') add(Measure.purchases, value);
      case 'Cost of sales':
        add(Measure.cost, value);
        add(Measure.profit, -value);
      case 'Expenses':
        add(Measure.expenses, value);
        add(Measure.profit, -value);
      case 'Output tax':
        add(Measure.output, -value);
        add(Measure.tax, -value);
      case 'Input tax':
        add(Measure.input, value);
        add(Measure.tax, -value);
      case 'Cash':
        add(Measure.cash, value);
      case 'Receivables':
        add(Measure.receivable, value);
      case 'Payables':
        add(Measure.payable, -value);
    }
  }
  return postings;
}

String csvCell(String value) {
  final safe =
      RegExp(r'^[\s\x00-\x1f]*[=+@-]').hasMatch(value) ? "'$value" : value;
  return '"${safe.replaceAll('"', '""')}"';
}

String reportCsv(
  List<ReportGroup> groups,
  List<Measure> columns,
  String currency,
) {
  return [
    [
      'Group',
      'Documents',
      for (final m in columns) '${m.label} ($currency)',
    ].map(csvCell).join(','),
    for (final group in groups)
      [
        csvCell(group.label),
        group.rows.length.toString(),
        for (final m in columns) decimalAmount(group.amount(m)),
      ].join(','),
  ].join('\r\n');
}
