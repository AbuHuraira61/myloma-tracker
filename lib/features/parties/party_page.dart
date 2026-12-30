import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../data/store.dart';
import '../../domain/money.dart';
import 'party_statement.dart';

const _bands = ['0–30', '31–60', '61–90', '91+'];

class PartyPage extends StatefulWidget {
  final Store store;
  final String businessId;
  final DbRow party;
  const PartyPage(this.store, this.businessId, this.party, {super.key});

  @override
  State<PartyPage> createState() => _PartyPageState();
}

class _PartyPageState extends State<PartyPage> {
  Future<PartyStatement> _load() => PartyStatement.load(
    widget.store,
    widget.businessId,
    widget.party['id'] as String,
  );
  late Future<PartyStatement> _statement = _load();
  String _query = '';
  String _filter = 'All';

  Future<void> _print(PartyStatement s) async {
    try {
      await Printing.layoutPdf(
        name: 'Party statement.pdf',
        onLayout: (format) async {
          final doc = pw.Document();
          doc.addPage(
            pw.MultiPage(
              pageFormat: format,
              maxPages: s.entries.length + 20,
              header:
                  (_) => pw.Text(
                    '${s.business} / Party statement / ${s.currency}',
                  ),
              build:
                  (_) => [
                    pw.Header(level: 1, text: s.name),
                    pw.Text('As of ${s.asOf.toString().split(".").first}'),
                    pw.Text(
                      'To collect: ${money(s.receivable)}    To pay: ${money(s.payable)}',
                    ),
                    pw.SizedBox(height: 12),
                    pw.TableHelper.fromTextArray(
                      headers: ['Invoice age (days)', 'To collect', 'To pay'],
                      data: [
                        for (var i = 0; i < 4; i++)
                          [_bands[i], money(s.collect[i]), money(s.pay[i])],
                      ],
                    ),
                    pw.SizedBox(height: 12),
                    pw.Text('Full history with running balances'),
                    pw.TableHelper.fromTextArray(
                      cellStyle: const pw.TextStyle(fontSize: 8),
                      headerStyle: const pw.TextStyle(fontSize: 9),
                      headers: [
                        'Date',
                        'Document',
                        'Total',
                        'To collect',
                        'To pay',
                      ],
                      data: [
                        for (final e in s.entries.reversed)
                          [
                            e.date,
                            '${e.label} #${e.shortId}',
                            money(e.total),
                            money(e.receivable),
                            money(e.payable),
                          ],
                      ],
                    ),
                  ],
            ),
          );
          return doc.save();
        },
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not print this statement.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PartyStatement>(
    future: _statement,
    builder: (context, snapshot) {
      final s = snapshot.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(s?.name ?? 'Party statement'),
          actions: [
            if (s != null)
              IconButton(
                icon: const Icon(Icons.print_outlined),
                tooltip: 'Print full statement or save PDF',
                onPressed: () => _print(s),
              ),
          ],
        ),
        body:
            snapshot.hasError
                ? Center(
                  child: TextButton(
                    onPressed: () => setState(() => _statement = _load()),
                    child: const Text('Unable to load statement. Retry'),
                  ),
                )
                : s == null
                ? const Center(child: CircularProgressIndicator())
                : _history(s),
      );
    },
  );

  Widget _history(PartyStatement s) {
    final entries =
        s.entries
            .where(
              (e) =>
                  e.matches(_query) &&
                  (switch (_filter) {
                    'Open invoices' => e.open > 0,
                    'Settlements' => e.kind == 'payment' || e.kind == 'receipt',
                    _ => true,
                  }),
            )
            .toList();
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: entries.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  s.role == 'both' ? 'Customer & supplier' : s.role,
                  s.phone,
                  s.currency,
                ].where((v) => v.isNotEmpty).join(' · '),
              ),
              Card(
                child: ExpansionTile(
                  title: Text('To collect  ${money(s.receivable)}'),
                  subtitle: Text('To pay  ${money(s.payable)} · Invoice age'),
                  childrenPadding: const EdgeInsets.all(12),
                  children: [
                    Table(
                      children: [
                        const TableRow(
                          children: [
                            Text('Days'),
                            Text('Collect'),
                            Text('Pay'),
                          ],
                        ),
                        for (var i = 0; i < 4; i++)
                          TableRow(
                            children: [
                              Text(_bands[i]),
                              Text(money(s.collect[i])),
                              Text(money(s.pay[i])),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Reference, date, type or note',
                ),
                onChanged: (q) => setState(() => _query = q),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final f in ['All', 'Open invoices', 'Settlements'])
                    ChoiceChip(
                      label: Text(f),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                ],
              ),
              if (entries.isEmpty)
                Text(
                  s.entries.isEmpty
                      ? 'No transactions yet.'
                      : 'No matching transactions.',
                ),
            ],
          );
        }
        final e = entries[index - 1];
        return ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('${e.label} · ${money(e.total)}'),
          subtitle: Text(
            '${e.date} · #${e.shortId}${e.open > 0 ? " · Open ${money(e.open)}" : ""}',
          ),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(e.reference),
            if (e.note.isNotEmpty) Text(e.note),
            Text(
              'After posting · Collect ${money(e.receivable)} · Pay ${money(e.payable)}',
            ),
          ],
        );
      },
    );
  }
}
