import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../domain/money.dart';

class SettlementPage extends StatefulWidget {
  final Store store;
  final String business, currency;
  final bool receipt;
  const SettlementPage({
    super.key,
    required this.store,
    required this.business,
    required this.currency,
    required this.receipt,
  });
  @override
  State<SettlementPage> createState() => _SettlementPageState();
}

class _SettlementPageState extends State<SettlementPage> {
  List<DbRow> parties = [], invoices = [];
  String? party, error;
  final amount = TextEditingController(), note = TextEditingController();
  final fields = <String, TextEditingController>{};
  final payment = Store.id();
  bool busy = true, automatic = true;
  String cash(int x) => widget.currency + ' ' + money(x);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    try {
      final p = await widget.store.parties(widget.business);
      if (mounted)
        setState(() {
          parties =
              p
                  .where(
                    (r) =>
                        r['role'] == 'both' ||
                        r['role'] == (widget.receipt ? 'customer' : 'supplier'),
                  )
                  .toList();
          busy = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          error = 'Could not load parties.';
          busy = false;
        });
    }
  }

  Future<void> select(String? id) async {
    setState(() {
      party = id;
      busy = true;
      error = null;
      invoices = [];
      for (final c in fields.values) {
        c.dispose();
      }
      fields.clear();
    });
    try {
      final rows =
          id == null
              ? <DbRow>[]
              : await widget.store.outstanding(
                widget.business,
                id,
                widget.receipt,
              );
      if (mounted)
        setState(() {
          invoices = rows;
          for (final r in rows) {
            fields[r['id'] as String] = TextEditingController(text: '0');
          }
          busy = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          error = 'Could not load outstanding invoices.';
          busy = false;
        });
    }
  }

  int get due =>
      invoices.fold<int>(0, (sum, r) => sum + (r['outstanding'] as int));
  Future<void> submit() async {
    if (busy || party == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final allocations = <String, int>{};
      if (!automatic)
        for (final e in fields.entries) {
          final n = parseMoney(e.value.text);
          if (n > 0) allocations[e.key] = n;
        }
      final total =
          automatic
              ? parseMoney(amount.text)
              : allocations.values.fold<int>(0, (a, b) => a + b);
      await widget.store.postMoney(
        business: widget.business,
        document: payment,
        kind: widget.receipt ? 'receipt' : 'payment',
        amount: total,
        party: party,
        note: note.text,
        allocations: automatic ? null : allocations,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error =
              e is StateError
                  ? e.message.toString()
                  : e is FormatException
                  ? e.message
                  : 'Payment could not be saved.';
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.receipt ? 'Receive payment' : 'Pay supplier'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        DropdownButtonFormField<String>(
          initialValue: party,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Party'),
          items:
              parties
                  .map(
                    (p) => DropdownMenuItem(
                      value: p['id'] as String,
                      child: Text(
                        p['name'] as String,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
          onChanged: busy ? null : select,
        ),
        const SizedBox(height: 8),
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Outstanding total'),
          trailing: Text(
            cash(due),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Allocate oldest invoices first'),
          value: automatic,
          onChanged: busy ? null : (v) => setState(() => automatic = v),
        ),
        if (automatic)
          TextField(
            controller: amount,
            enabled: !busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Payment amount'),
          ),
        if (!automatic)
          for (final r in invoices)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (r['created'] as String).split('T').first +
                              ' · ' +
                              (r['id'] as String).substring(
                                0,
                                (r['id'] as String).length < 8
                                    ? (r['id'] as String).length
                                    : 8,
                              ),
                        ),
                        Text('Due ' + cash(r['outstanding'] as int)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 112,
                    child: TextField(
                      controller: fields[r['id']],
                      enabled: !busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Allocate'),
                    ),
                  ),
                ],
              ),
            ),
        if (automatic)
          for (final r in invoices)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text((r['created'] as String).split('T').first),
              trailing: Text(cash(r['outstanding'] as int)),
            ),
        const SizedBox(height: 12),
        TextField(
          controller: note,
          enabled: !busy,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: busy || party == null || due == 0 ? null : submit,
          child: Text(busy ? 'Working…' : 'Post payment'),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}
