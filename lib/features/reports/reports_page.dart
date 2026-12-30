import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../data/store.dart';
import 'report_engine.dart';

class ReportsPage extends StatefulWidget {
  final Store store;
  final String businessId;
  const ReportsPage(this.store, this.businessId, {super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late DateTimeRange range;
  late Future<List<Posting>> data;
  String currency = '', business = '', query = '';
  Grouping by = Grouping.day;
  Measure metric = Measure.profit;
  bool ranked = false;
  final columns = <Measure>{Measure.sales, Measure.expenses, Measure.profit};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    range = DateTimeRange(
      start: DateTime(now.year, now.month),
      end: DateUtils.dateOnly(now),
    );
    data = load();
  }

  Future<List<Posting>> load() async {
    final info = (await widget.store.businesses()).singleWhere(
      (b) => b['id'] == widget.businessId,
    );
    currency = info['currency'] as String;
    business = info['name'] as String;
    return readPostings(
      widget.store,
      widget.businessId,
      range.start,
      range.end,
    );
  }

  String get period => '${reportDate(range.start)} – ${reportDate(range.end)}';

  Future<void> dates() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDateRange: range,
    );
    if (selected == null || !mounted) return;
    setState(() {
      range = selected;
      data = load();
    });
  }

  Future<void> export(bool csv, List<ReportGroup> groups) async {
    final fields = columns.toList();
    try {
      if (csv) {
        final bytes = Uint8List.fromList(
          utf8.encode(reportCsv(groups, fields, currency)),
        );
        await FilePicker.platform.saveFile(
          fileName:
              'bizentra-${reportDate(range.start)}-${reportDate(range.end)}.csv',
          type: FileType.custom,
          allowedExtensions: ['csv'],
          bytes: bytes,
        );
      } else {
        final title = '$business ($currency)  $period';
        final subtitle =
            'Local postings by ${by.name}${query.isEmpty ? '' : ' filtered by $query'}';
        await Printing.layoutPdf(
          onLayout: (format) async {
            final pdf = pw.Document();
            pdf.addPage(
              pw.MultiPage(
                pageFormat: format.landscape,
                maxPages: 500,
                header: (_) => pw.Text('$title\n$subtitle'),
                build:
                    (_) => [
                      pw.TableHelper.fromTextArray(
                        headers: [
                          'Group',
                          'Docs',
                          for (final m in fields) m.label,
                        ],
                        data: [
                          for (final g in groups)
                            [
                              g.label,
                              g.rows.length.toString(),
                              for (final m in fields)
                                decimalAmount(g.amount(m)),
                            ],
                        ],
                      ),
                    ],
              ),
            );
            return pdf.save();
          },
        );
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not export. Check storage or select a smaller range.',
            ),
          ),
        );
    }
  }

  void drill(ReportGroup group) {
    final field = metric;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder:
          (context) => Column(
            children: [
              ListTile(
                title: Text(group.label),
                subtitle: Text('${field.label} · $currency'),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: group.rows.length,
                  itemBuilder: (_, i) {
                    final row = group.rows[i];
                    return ExpansionTile(
                      title: Text('${row.kind} · ${row.name}'),
                      subtitle: Text(reportDate(row.localDate)),
                      trailing: Text(
                        decimalAmount(row.amounts[field] ?? BigInt.zero),
                      ),
                      children: [
                        ListTile(
                          title: SelectableText(row.id),
                          subtitle: Text(row.note),
                        ),
                        for (final item in row.amounts.entries)
                          ListTile(
                            dense: true,
                            title: Text(item.key.label),
                            trailing: Text(decimalAmount(item.value)),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
    );
  }

  Widget results(List<Posting> all) {
    final filtered = all.where((r) => r.matches(query));
    final total = ReportGroup('Total');
    filtered.forEach(total.add);
    final groups = aggregate(total.rows, by);
    if (ranked) {
      groups.sort((a, b) => b.amount(metric).compareTo(a.amount(metric)));
    } else if (by == Grouping.party) {
      groups.sort((a, b) => a.label.compareTo(b.label));
    }
    final peak = groups.fold<BigInt>(BigInt.one, (max, g) {
      final value = g.amount(metric).abs();
      return value > max ? value : max;
    });
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: groups.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$business · Local postings only · Device dates',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              TextButton.icon(
                onPressed: dates,
                icon: const Icon(Icons.date_range),
                label: Text(period),
              ),
              TextFormField(
                initialValue: query,
                onChanged: (value) => setState(() => query = value),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Party, kind, note or ID',
                ),
              ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<Grouping>(
                    value: by,
                    items: [
                      for (final g in Grouping.values)
                        DropdownMenuItem(value: g, child: Text('By ${g.name}')),
                    ],
                    onChanged: (g) => setState(() => by = g!),
                  ),
                  DropdownButton<Measure>(
                    value: metric,
                    items: [
                      for (final m in Measure.values)
                        DropdownMenuItem(value: m, child: Text(m.label)),
                    ],
                    onChanged:
                        (m) => setState(() {
                          metric = m!;
                          if (!columns.contains(metric) && columns.length == 4)
                            columns.remove(columns.first);
                          columns.add(metric);
                        }),
                  ),
                  IconButton(
                    isSelected: ranked,
                    tooltip: 'Highest amount first',
                    onPressed: () => setState(() => ranked = !ranked),
                    icon: const Icon(Icons.sort),
                  ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Columns and export'),
                subtitle: const Text(
                  'Up to four columns. Exports are unencrypted.',
                ),
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final m in Measure.values)
                        FilterChip(
                          label: Text(m.label),
                          selected: columns.contains(m),
                          onSelected:
                              m == metric ||
                                      (!columns.contains(m) &&
                                          columns.length == 4)
                                  ? null
                                  : (on) => setState(() {
                                    if (on) {
                                      columns.add(m);
                                    } else {
                                      columns.remove(m);
                                    }
                                  }),
                        ),
                    ],
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed:
                            groups.isEmpty
                                ? null
                                : () => export(true, [...groups, total]),
                        child: const Text('Save CSV'),
                      ),
                      TextButton(
                        onPressed:
                            groups.isEmpty
                                ? null
                                : () => export(false, [...groups, total]),
                        child: const Text('Print / PDF'),
                      ),
                    ],
                  ),
                ],
              ),
              if (groups.isEmpty)
                const Text('No posted documents match these filters.')
              else
                Card(child: summary(total)),
            ],
          );
        }
        final g = groups[i - 1];
        return InkWell(
          onTap: () => drill(g),
          child: Column(
            children: [
              summary(g),
              LinearProgressIndicator(
                value: g.amount(metric).abs() / peak,
                color:
                    g.amount(metric).isNegative
                        ? Theme.of(context).colorScheme.error
                        : null,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget summary(ReportGroup g) => Padding(
    padding: const EdgeInsets.all(10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${g.label} · ${g.rows.length} docs',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Text(
          '$currency ${decimalAmount(g.amount(metric))}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Wrap(
          spacing: 12,
          children: [
            for (final m in columns.where((m) => m != metric))
              Text(
                '${m.label} ${decimalAmount(g.amount(m))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Business performance'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
          onPressed: () => setState(() => data = load()),
        ),
      ],
    ),
    body: FutureBuilder<List<Posting>>(
      future: data,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError)
          return const Center(
            child: Text('Could not read postings. Refresh to try again.'),
          );
        return results(snapshot.requireData);
      },
    ),
  );
}
