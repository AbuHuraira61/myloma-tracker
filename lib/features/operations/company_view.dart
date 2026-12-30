import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../domain/money.dart';
import '../../shared/presentation.dart';

/// One local owner. No implicit exchange rate or intercompany elimination.
Future<List<DbRow>> companySummary(Store store) => store.db.rawQuery("""
SELECT b.id,b.name,b.currency,
 COALESCE(SUM(CASE WHEN j.account='Sales' THEN j.credit-j.debit ELSE 0 END),0) sales,
 COALESCE(SUM(CASE WHEN j.account='Cash' THEN j.debit-j.credit ELSE 0 END),0) cash,
 COALESCE(SUM(CASE WHEN j.account='Receivables' THEN j.debit-j.credit ELSE 0 END),0) collect,
 COALESCE(SUM(CASE WHEN j.account='Payables' THEN j.credit-j.debit ELSE 0 END),0) pay,
 COALESCE(SUM(CASE WHEN j.account IN ('Sales','Expenses','Cost of sales') THEN j.credit-j.debit ELSE 0 END),0) profit
FROM business b LEFT JOIN document d ON d.business=b.id LEFT JOIN journal j ON j.document=d.id
GROUP BY b.id ORDER BY b.currency,b.name COLLATE NOCASE
""");

class CompanyView extends StatefulWidget {
  final Store store;
  const CompanyView(this.store, {super.key});
  @override
  State<CompanyView> createState() => _CompanyViewState();
}

class _CompanyViewState extends State<CompanyView> {
  late final rows = companySummary(widget.store);
  String metric = 'sales', query = '';
  static const labels = {
    'sales': 'Sales',
    'profit': 'Net profit',
    'cash': 'Cash',
    'collect': 'Receivables',
    'pay': 'Payables',
  };
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('All businesses')),
    body: FutureBuilder<List<DbRow>>(
      future: rows,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return const Center(child: Text('Could not load business balances.'));
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        final groups = <String, List<DbRow>>{};
        for (final r in snapshot.data!) {
          if (value(
            r,
            'name',
          ).toLowerCase().contains(query.trim().toLowerCase()))
            (groups[value(r, 'currency')] ??= []).add(r);
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              onChanged: (v) => setState(() => query = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Find a business',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                for (final e in labels.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: e.key == metric,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => metric = e.key),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'All time · On this device. Tap a business to open it.',
              ),
            ),
            if (groups.isEmpty) const Text('No matching businesses.'),
            for (final g in groups.entries) ...[
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
                child: ListTile(
                  title: Text(g.key + ' · ' + labels[metric]!),
                  subtitle: Text(
                    money(
                      g.value.fold<int>(0, (sum, r) => sum + number(r, metric)),
                    ),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              for (final r in g.value)
                ListTile(
                  title: Text(value(r, 'name')),
                  subtitle: Text(g.key + ' ' + money(number(r, metric))),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(context, r['id']),
                ),
            ],
            const Text(
              'Totals include only matching businesses. Transfers between businesses are not eliminated.',
            ),
          ],
        );
      },
    ),
  );
}
