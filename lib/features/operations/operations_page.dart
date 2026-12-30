import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../domain/money.dart';
import '../../shared/presentation.dart';
import '../accounting/ledger.dart';
import '../inventory/adjustments.dart';
import '../inventory/inventory_page.dart';
import '../parties/party_page.dart';
import '../reports/reports_page.dart';
import '../trading/invoice_page.dart';
import 'operations.dart';

class OperationsPage extends StatefulWidget {
  final Store store;
  final String business, currency;
  const OperationsPage(this.store, this.business, this.currency, {super.key});
  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  late Future<Operations> data = read();
  int selected = 0;
  String query = '';
  Store get store => widget.store;
  String get business => widget.business;
  Future<Operations> read() => Operations.read(store, business);
  String cash(int amount) => '${widget.currency} ${money(amount)}';
  void reload() => setState(() => data = read());
  String day(DbRow r) => DateTime.parse(
    value(r, 'created'),
  ).toLocal().toIso8601String().substring(0, 10);
  String short(DbRow r) => value(r, 'id').split('-').first;
  Future<void> open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) reload();
  }

  Future<void> settle(DbRow row) async {
    final receive = row['kind'] == 'sale';
    final id = Store.id();
    final due = number(row, 'outstanding');
    String input = money(due);
    final result = await showDialog<int>(
      context: context,
      builder: (dialog) {
        final key = GlobalKey<FormState>();
        return AlertDialog(
          scrollable: true,
          title: Text(receive ? 'Record cash received' : 'Record cash paid'),
          content: Form(
            key: key,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value(row, 'name')),
                Text('Invoice ${short(row)} · ${day(row)}'),
                Text('Open balance  ${cash(due)}'),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: input,
                  decoration: InputDecoration(
                    labelText: 'Amount in ${widget.currency}',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (s) => input = s,
                  validator: (s) {
                    try {
                      final n = parseMoney(s ?? '');
                      if (n > 0 && n <= due) return null;
                    } on FormatException {
                      return 'Enter a valid amount.';
                    }
                    return 'Enter an amount up to ${money(due)}.';
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (key.currentState!.validate())
                  Navigator.pop(dialog, parseMoney(input));
              },
              child: const Text('Confirm'),
            ),
          ],
        );
      },
    );
    if (!mounted || result == null) return;
    setState(() => posting = true);
    try {
      await Operations.settle(store, business, row, result, id);
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('${cash(result)} recorded')));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted)
        setState(() {
          posting = false;
          data = read();
        });
    }
  }

  bool posting = false;

  Future<void> detail(DbRow row, bool stock) async {
    try {
      final lines =
          stock
              ? await StockLedger(store, business).history(value(row, 'id'))
              : await Ledger(store, business).document(value(row, 'id'));
      if (!mounted) return;
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder:
            (c) => ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                Text(
                  stock ? value(row, 'name') : 'Journal entries',
                  style: Theme.of(c).textTheme.titleLarge,
                ),
                if (stock) ...[
                  Text(
                    "${row['stock']} on hand · Reorder at ${row['reorder']}",
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        onPressed: () => Navigator.pop(c, 'purchase'),
                        child: const Text('Open purchase'),
                      ),
                      OutlinedButton(
                        onPressed: () => Navigator.pop(c, 'count'),
                        child: const Text('Stock counts'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Recent stock movements'),
                  if (lines.isEmpty) const Text('No movements yet.'),
                ] else ...[
                  SelectableText(value(row, 'id')),
                  Text(value(row, 'note')),
                ],
                for (final line in lines)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      stock
                          ? (line['action'] == 'stock_count'
                              ? 'Stock count'
                              : kindName(value(line, 'kind')))
                          : value(line, 'account'),
                    ),
                    subtitle: stock ? Text(day(line)) : null,
                    trailing: Text(
                      stock
                          ? "${line['quantity']} units"
                          : number(line, 'debit') > 0
                          ? "Dr ${cash(number(line, 'debit'))}"
                          : "Cr ${cash(number(line, 'credit'))}",
                    ),
                  ),
              ],
            ),
      );
      if (!mounted) return;
      if (action == 'purchase')
        await open(
          InvoicePage(
            store: store,
            business: business,
            currency: widget.currency,
            sale: false,
          ),
        );
      if (action == 'count') await open(InventoryPage(store, business));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget item(DbRow row) {
    if (selected < 2)
      return ExpansionTile(
        key: ValueKey(row['id']),
        tilePadding: EdgeInsets.zero,
        title: Text(value(row, 'name')),
        subtitle: Text(
          "${day(row)} · ${short(row)}\n${cash(number(row, 'outstanding'))} open",
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (value(row, 'phone').isNotEmpty)
            SelectableText(value(row, 'phone')),
          if (value(row, 'note').isNotEmpty) Text(value(row, 'note')),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => settle(row),
                child: Text(
                  selected == 0 ? 'Record receipt' : 'Record payment',
                ),
              ),
              TextButton(
                onPressed:
                    () =>
                        open(PartyPage(store, business, {'id': row['party']})),
                child: const Text('Statement'),
              ),
            ],
          ),
        ],
      );
    final stock = selected == 2;
    final time =
        stock
            ? ''
            : TimeOfDay.fromDateTime(
              DateTime.parse(value(row, 'created')).toLocal(),
            ).format(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        stock
            ? value(row, 'name')
            : "${kindName(value(row, 'kind'))}${row['original'] == null ? '' : ' reversal'}",
      ),
      subtitle: Text(
        stock
            ? "${row['sku']} · ${row['stock']} on hand · Reorder at ${row['reorder']}"
            : [
              time,
              value(row, 'name'),
              cash(number(row, 'total')),
            ].where((v) => v.isNotEmpty).join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => detail(row, stock),
    );
  }

  Widget content(Operations snapshot) {
    final groups = [
      snapshot.collect,
      snapshot.pay,
      snapshot.reorder,
      snapshot.activity,
    ];
    final labels = ['Collect', 'Pay', 'Low stock', 'Activity'];
    final filtered =
        groups[selected]
            .where(
              (r) =>
                  query.isEmpty ||
                  [
                    'id',
                    'sku',
                    'name',
                    'phone',
                    'kind',
                    'note',
                  ].any((k) => value(r, k).toLowerCase().contains(query)),
            )
            .toList();
    final total = filtered.fold<int>(
      0,
      (n, row) => n + number(row, 'outstanding'),
    );
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      itemCount: filtered.length + 1,
      itemBuilder: (context, i) {
        if (i > 0) return item(filtered[i - 1]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => open(ReportsPage(store, business)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Today',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          const Text('Reports'),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          for (final m in [
                            ('Net sales', snapshot.netSales),
                            ('Cash change', snapshot.cashFlow),
                          ])
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(m.$1),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      cash(m.$2),
                                      style: theme.textTheme.titleLarge,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 6,
              children: [
                for (int n = 0; n < groups.length; n++)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text('${labels[n]}  ${groups[n].length}'),
                    selected: selected == n,
                    onSelected:
                        (_) => setState(() {
                          selected = n;
                          query = '';
                        }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              selected == 3
                  ? 'Today’s postings'
                  : selected == 2
                  ? 'At or below reorder level'
                  : 'Open invoices · oldest first',
              style: theme.textTheme.titleMedium,
            ),
            if (groups[selected].isNotEmpty) ...[
              const SizedBox(height: 10),
              TextField(
                key: ValueKey(selected),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText:
                      selected == 2
                          ? 'Name or SKU'
                          : 'Search by name or reference',
                ),
                onChanged:
                    (v) => setState(() => query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              if (selected < 2)
                Text(
                  'Open balance · ${cash(total)}',
                  style: theme.textTheme.labelLarge,
                ),
            ],
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  query.isNotEmpty
                      ? 'No matches.'
                      : [
                        'No open customer invoices.',
                        'No open supplier invoices.',
                        'No products at the reorder level.',
                        'No postings today.',
                      ][selected],
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Operations'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: posting ? null : reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: FutureBuilder<Operations>(
            future: data,
            builder: (context, snapshot) {
              if (posting || snapshot.connectionState != ConnectionState.done)
                return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError)
                return Center(
                  child: TextButton(
                    onPressed: reload,
                    child: const Text('Could not load operations. Retry'),
                  ),
                );
              return content(snapshot.requireData);
            },
          ),
        ),
      ),
    ),
  );
}
