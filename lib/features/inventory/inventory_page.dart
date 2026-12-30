import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../domain/money.dart';
import 'adjustments.dart';

class InventoryPage extends StatefulWidget {
  final Store store;
  final String businessId;
  const InventoryPage(this.store, this.businessId, {super.key});
  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  late final ledger = StockLedger(widget.store, widget.businessId);
  late Future<List<DbRow>> products = ledger.products();
  String query = '';
  bool low = false;

  Future<void> open(DbRow row) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _CountPage(ledger, row)),
    );
    if (!mounted) return;
    setState(() => products = ledger.products());
    if (saved == true) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Stock count posted')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Stock counts')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Product or SKU',
            ),
            onChanged: (s) => setState(() => query = s.trim().toLowerCase()),
          ),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('At or below reorder level'),
          value: low,
          onChanged: (v) => setState(() => low = v),
        ),
        Expanded(
          child: FutureBuilder<List<DbRow>>(
            future: products,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed:
                        () => setState(() => products = ledger.products()),
                    child: const Text('Could not load inventory. Retry'),
                  ),
                );
              }
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              final rows =
                  snapshot.data!
                      .where(
                        (p) =>
                            (!low ||
                                (p['stock'] as int) <= (p['reorder'] as int)) &&
                            "${p['name']} ${p['sku']}".toLowerCase().contains(
                              query,
                            ),
                      )
                      .toList();
              if (rows.isEmpty) {
                return Center(
                  child: Text(
                    snapshot.data!.isEmpty
                        ? 'Add a product before counting stock.'
                        : 'No matching products.',
                  ),
                );
              }
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final p = rows[i];
                  return ListTile(
                    title: Text(p['name'] as String),
                    subtitle: Text("${p['sku']} · Reorder at ${p['reorder']}"),
                    trailing: Text("${p['stock']} units"),
                    onTap: () => open(p),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _CountPage extends StatefulWidget {
  final StockLedger ledger;
  final DbRow row;
  const _CountPage(this.ledger, this.row);
  @override
  State<_CountPage> createState() => _CountPageState();
}

class _CountPageState extends State<_CountPage> {
  DbRow get row => widget.row;
  late final history = widget.ledger.history(row['id'] as String);
  late bool opening = row['entries'] == 0;
  final document = Store.id();
  String quantity = '', cost = '', reason = '';
  String? error;
  bool busy = false;
  int get counted => int.tryParse(quantity.trim(), radix: 10) ?? -1;
  bool get gain => counted > (row['stock'] as int);
  int get unitCost => gain ? parseMoney(cost) : 0;

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.ledger.reconcile(
        row,
        counted: counted,
        unitCost: unitCost,
        opening: opening,
        reason: reason,
        document: document,
      );
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (e) {
      error = e.message;
    } on StateError catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not post this count. Refresh inventory and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String preview =
        gain
            ? 'Enter the cost of each additional unit.'
            : 'Reductions use the weighted average cost.';
    if (counted >= 0 && (!gain || cost.isNotEmpty)) {
      try {
        final change = StockChange.fromCount(row, counted, unitCost, opening);
        preview =
            'Change ${change.quantity} units · Value ${money(change.value)}\n'
            'Offset account · ${change.entries.last.account}';
      } on StateError catch (e) {
        preview = e.message;
      } on FormatException catch (e) {
        preview = e.message;
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(row['name'] as String)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            "${row['sku']} · ${row['stock']} units · Value ${money(row['stock_value'] as int)}",
          ),
          if (row['entries'] == 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Opening stock'),
              value: opening,
              onChanged: busy ? null : (v) => setState(() => opening = v),
            ),
          TextField(
            enabled: !busy,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Total units counted'),
            onChanged: (v) => setState(() => quantity = v),
          ),
          if (gain)
            TextField(
              key: const ValueKey('cost'),
              enabled: !busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Cost per added unit',
              ),
              controller: costController,
              onChanged: (v) => setState(() => cost = v),
            ),
          TextField(
            key: const ValueKey('reason'),
            enabled: !busy,
            decoration: const InputDecoration(labelText: 'Reason for count'),
            onChanged: (v) => reason = v,
          ),
          const SizedBox(height: 12),
          Text(preview),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          FilledButton(
            onPressed: busy ? null : save,
            child: const Text('Post stock count'),
          ),
          const Divider(),
          Text(
            'Recent movements',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          FutureBuilder<List<DbRow>>(
            future: history,
            builder: (_, snapshot) {
              if (snapshot.hasError)
                return const Text('Could not load movements.');
              if (!snapshot.hasData) return const LinearProgressIndicator();
              if (snapshot.data!.isEmpty)
                return const Text('No movements yet.');
              return Column(
                children: [
                  for (final m in snapshot.data!)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        "${m['action'] == 'stock_count' ? 'Stock count' : m['kind']} · ${m['quantity']} units · ${money(m['value'] as int)}",
                      ),
                      subtitle: Text("${m['created']}  ${m['note']}"),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  final costController = TextEditingController();
  @override
  void dispose() {
    costController.dispose();
    super.dispose();
  }
}
