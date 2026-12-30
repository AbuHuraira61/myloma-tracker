import '../quotations/quotation_book.dart';
import '../quotations/quotation_page.dart';
import 'dart:convert';
import 'held_orders.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../shared/presentation.dart';

class History extends StatefulWidget {
  const History({
    super.key,
    required this.store,
    required this.business,
    required this.invoice,
    required this.tile,
  });
  final Store store;
  final String business;
  final void Function(bool) invoice;
  final Widget Function(DbRow) tile;
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  final rows = <DbRow>[];
  String search = '';
  bool unpaid = false, busy = false, more = true;
  int generation = 0;
  Timer? delay;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    delay?.cancel();
    super.dispose();
  }

  Future<void> held() async {
    try {
      final orders = HeldOrders(widget.store, widget.business);
      final all = await orders.list();
      if (!mounted) return;
      final selected = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder:
            (c) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    title: Text('Held orders'),
                    subtitle: Text(
                      'Tap to resume. Stock is checked when posting.',
                    ),
                  ),
                  if (all.isEmpty)
                    const ListTile(
                      title: Text(
                        'Use Hold order from a sale or purchase menu.',
                      ),
                    ),
                  for (final row in all)
                    ListTile(
                      leading: const Icon(Icons.pause_circle_outline),
                      title: Text(
                        jsonDecode(row['payload'] as String)['label'] as String,
                      ),
                      subtitle: Text(
                        (row['kind'] as String).split(':')[1] +
                            ' · ' +
                            (row['updated'] as String).split('T').first,
                      ),
                      onTap: () => Navigator.pop(c, row['kind'] as String),
                    ),
                ],
              ),
            ),
      );
      if (selected == null || !mounted) return;
      final sale = await orders.resume(selected);
      if (mounted) widget.invoice(sale);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void reset() {
    delay?.cancel();
    generation++;
    setState(() {
      rows.clear();
      more = true;
      busy = true;
    });
    delay = Timer(const Duration(milliseconds: 230), load);
  }

  Future<void> load() async {
    final request = ++generation;
    setState(() => busy = true);
    try {
      final result = await widget.store.documents(
        widget.business,
        search: search,
        unpaid: unpaid,
        offset: rows.length,
        limit: 51,
      );
      if (mounted && request == generation)
        setState(() {
          rows.addAll(result.take(50));
          more = result.length > 50;
        });
    } catch (e) {
      if (mounted && request == generation) showError(context, e);
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.all(12),
    itemCount: rows.length + 2,
    itemBuilder: (context, i) {
      if (i == 0)
        return Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => widget.invoice(true),
                    icon: const Icon(Icons.add),
                    label: const Text('Sale'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => widget.invoice(false),
                    icon: const Icon(Icons.add),
                    label: const Text('Purchase'),
                  ),
                ),
              ],
            ),
            Wrap(
              children: [
                TextButton.icon(
                  onPressed: held,
                  icon: const Icon(Icons.pause_circle_outline),
                  label: const Text('Held orders'),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Quotations'),
                  onPressed: () async {
                    final open = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(
                        builder:
                            (_) => QuotationPage(
                              QuotationBook(widget.store, widget.business),
                            ),
                      ),
                    );
                    if (mounted && open == true) widget.invoice(true);
                  },
                ),
              ],
            ),
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Party, type, ID or note',
              ),
              onChanged: (v) {
                search = v;
                reset();
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Outstanding only'),
              value: unpaid,
              onChanged: (v) {
                unpaid = v;
                reset();
              },
            ),
          ],
        );
      if (i <= rows.length) return widget.tile(rows[i - 1]);
      if (busy) return const LinearProgressIndicator();
      if (more)
        return TextButton(onPressed: load, child: const Text('Load more'));
      return Center(
        child: Text(
          rows.isEmpty ? 'No matching transactions.' : 'End of history',
        ),
      );
    },
  );
}
