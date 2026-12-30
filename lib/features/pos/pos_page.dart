import '../inventory/catalog_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../data/store.dart';
import '../../domain/money.dart';
import '../../shared/presentation.dart';
import 'cart.dart';

/// Retail counter. The regular invoice editor keeps its own independent draft.
class POSPage extends StatefulWidget {
  final Store store;
  final String business, currency;
  const POSPage(this.store, this.business, this.currency, {super.key});
  @override
  State<POSPage> createState() => _POSPageState();
}

class _POSPageState extends State<POSPage> {
  final search = TextEditingController();
  final tender = TextEditingController();
  final scanner = FocusNode();
  CounterCart cart = CounterCart();
  String ticket = Store.id();
  List<DbRow> catalog = [];
  Map<String, DbRow> bySku = {};
  bool loading = true,
      failed = false,
      checkout = false,
      busy = false,
      paid = false;
  int received = 0;
  DateTime? soldAt;
  String amount(int cents) => '${widget.currency} ${money(cents)}';
  int get cash {
    if (tender.text.trim().isEmpty) return cart.total;
    try {
      return parseMoney(tender.text);
    } on FormatException {
      return -1;
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    tender.dispose();
    scanner.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final items = await widget.store.products(widget.business);
      if (!mounted) return;
      setState(() {
        catalog = items;
        bySku = {for (final p in items) value(p, 'sku'): p};
        loading = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  void change(DbRow p, int units) {
    if (busy || paid) return;
    try {
      cart.setUnits(p, units);
      setState(() {
        tender.clear();
        if (cart.units == 0) checkout = false;
      });
    } on StateError catch (e) {
      ScaffoldMessenger.of(context).clearSnackBars();
      showError(context, e);
    }
  }

  void scan() {
    final code = search.text.trim();
    if (code.isEmpty) return;
    final p = bySku[code];
    if (p == null) {
      showError(
        context,
        StateError('No exact SKU match. Tap a result or scan again.'),
      );
      search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: search.text.length,
      );
      return;
    }
    setState(() => search.clear());
    change(p, cart.quantity(p) + 1);
  }

  Future<void> back() async {
    if (busy) return;
    if (checkout && !paid) {
      setState(() => checkout = false);
      return;
    }
    if (cart.units > 0 && !paid) {
      final discard = await showDialog<bool>(
        context: context,
        builder:
            (c) => AlertDialog(
              title: const Text('Leave checkout?'),
              content: const Text('This unsaved cart will be discarded.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Keep selling'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Discard cart'),
                ),
              ],
            ),
      );
      if (!mounted || discard != true) return;
    }
    Navigator.pop(context);
  }

  Future<void> post() async {
    if (busy || paid || cart.units == 0 || cash < cart.total) return;
    FocusScope.of(context).unfocus();
    received = cash;
    setState(() => busy = true);
    try {
      await widget.store.postInvoice(
        business: widget.business,
        document: ticket,
        sale: true,
        lines: cart.lines,
        paid: cart.total,
        clearDraft: false,
        note:
            'POS · Cash received ${money(received)} · Change ${money(received - cart.total)}',
      );
      if (mounted)
        setState(() {
          paid = true;
          soldAt = DateTime.now();
        });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> printReceipt() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final doc = pw.Document();
      final shops = await widget.store.businesses();
      if (!mounted) return;
      final shop = shops.firstWhere((s) => s['id'] == widget.business);
      doc.addPage(
        pw.MultiPage(
          build:
              (_) => [
                pw.Header(level: 0, text: value(shop, 'name')),
                pw.Text('Cash receipt $ticket'),
                pw.Text(soldAt.toString()),
                pw.Divider(),
                for (final p in cart.products)
                  pw.Text(
                    "${value(p, 'name')}  ${cart.quantity(p)} x ${money(number(p, 'price'))}   ${amount(cart.quantity(p) * number(p, 'price'))}",
                  ),
                pw.Divider(),
                pw.Text('Total  ${amount(cart.total)}'),
                pw.Text('Cash  ${amount(received)}'),
                pw.Text('Change  ${amount(received - cart.total)}'),
              ],
        ),
      );
      await Printing.layoutPdf(onLayout: (_) => doc.save());
    } catch (_) {
      if (mounted)
        showError(context, StateError('Sale saved. Could not print receipt.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void next() {
    setState(() {
      cart = CounterCart();
      paid = false;
      checkout = false;
      ticket = Store.id();
      tender.clear();
      search.clear();
      received = 0;
    });
    load();
  }

  Widget productGrid() {
    final q = search.text.trim().toLowerCase();
    final items =
        q.isEmpty
            ? catalog
            : catalog
                .where(
                  (p) =>
                      value(p, 'name').toLowerCase().contains(q) ||
                      value(p, 'sku').toLowerCase().contains(q),
                )
                .toList();
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: TextField(
            controller: search,
            focusNode: scanner,
            enabled: !busy,
            decoration: InputDecoration(
              hintText: 'Find product or scan SKU',
              prefixIcon: const Icon(Icons.search),
              suffixIcon:
                  q.isEmpty
                      ? null
                      : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () => setState(() => search.clear()),
                        icon: const Icon(Icons.close),
                      ),
            ),
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onEditingComplete: scan,
          ),
        ),
        Expanded(
          child:
              items.isEmpty
                  ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        catalog.isEmpty
                            ? 'Tap + to add a product with opening stock or a service.'
                            : 'No matching products.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                  : LayoutBuilder(
                    builder:
                        (context, c) => GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: ((c.maxWidth - 24) / 150)
                                    .round()
                                    .clamp(1, 8),
                                mainAxisExtent:
                                    60 +
                                    MediaQuery.textScalerOf(context).scale(82),
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 8,
                              ),
                          itemCount: items.length,
                          itemBuilder: (context, i) {
                            final p = items[i];
                            final n = cart.quantity(p),
                                remaining = number(p, 'stock') - n;
                            final priced = number(p, 'price') > 0;
                            final available =
                                (p['service'] == 1 || remaining > 0) && priced;
                            return Material(
                              color:
                                  n > 0
                                      ? colors.primaryContainer
                                      : colors.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color:
                                      n > 0
                                          ? colors.primary
                                          : colors.outlineVariant,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap:
                                    busy || !available
                                        ? null
                                        : () => change(p, n + 1),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              value(p, 'sku'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  Theme.of(
                                                    context,
                                                  ).textTheme.labelSmall,
                                            ),
                                          ),
                                          if (n > 0)
                                            Badge(
                                              label: Text('$n'),
                                              backgroundColor: colors.primary,
                                            )
                                          else
                                            Icon(
                                              available
                                                  ? Icons.add_circle_outline
                                                  : Icons.block,
                                              size: 18,
                                              color:
                                                  available
                                                      ? colors.primary
                                                      : colors.outline,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        value(p, 'name'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const Spacer(),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          priced
                                              ? amount(number(p, 'price'))
                                              : 'Set price in Stock',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        p['service'] == 1
                                            ? 'Service'
                                            : remaining > 0
                                            ? '$remaining available'
                                            : n > 0
                                            ? 'All in cart'
                                            : 'Out of stock',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall?.copyWith(
                                          color:
                                              available
                                                  ? colors.onSurfaceVariant
                                                  : colors.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                  ),
        ),
      ],
    );
  }

  Widget line(DbRow p) {
    final n = cart.quantity(p);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  value(p, 'name'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(amount(n * number(p, 'price'))),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$n × ${money(number(p, 'price'))}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (!paid) ...[
                IconButton(
                  tooltip: n == 1 ? 'Remove' : 'Decrease',
                  onPressed: busy ? null : () => change(p, n - 1),
                  icon: Icon(
                    n == 1 ? Icons.delete_outline : Icons.remove_circle_outline,
                  ),
                ),
                Text('$n'),
                IconButton(
                  tooltip: 'Increase',
                  onPressed:
                      busy || p['service'] != 1 && n >= number(p, 'stock')
                          ? null
                          : () => change(p, n + 1),
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget cartPanel() {
    final delta = cash - cart.total;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            children: [
              if (paid) ...[
                Icon(
                  Icons.check_circle,
                  size: 42,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 8),
                Text(
                  'Sale complete',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Center(
                  child: SelectableText(
                    ticket,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Center(child: Text(soldAt.toString().split('.').first)),
              ] else
                Text(
                  'Cart · ${cart.units}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              if (cart.units == 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Text('Tap a product to add it here.'),
                ),
              for (final item in cart.products) ...[
                line(item),
                const Divider(height: 1),
              ],
              if (cart.units > 0) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Total'),
                  trailing: Text(
                    amount(cart.total),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (paid)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Received'),
                    trailing: Text(amount(received)),
                  )
                else
                  TextField(
                    controller: tender,
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Cash received',
                      hintText: 'Exact cash',
                      prefixText: '${widget.currency} ',
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    cash < 0
                        ? 'Enter a valid cash amount'
                        : delta < 0
                        ? 'Short by ${amount(-delta)}'
                        : 'Change · ${amount(delta)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color:
                          delta < 0
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                if (paid)
                  OutlinedButton.icon(
                    onPressed: busy ? null : printReceipt,
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Print receipt'),
                  ),
              ],
            ],
          ),
        ),
        if (paid)
          bar('Next sale', busy ? null : next)
        else
          bar(
            busy ? 'Saving…' : 'Confirm cash · ${amount(cart.total)}',
            busy || cart.units == 0 || delta < 0 ? null : post,
          ),
      ],
    );
  }

  Widget bar(String label, VoidCallback? action) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
    child: SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton(
        onPressed: action,
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return PopScope(
      canPop: !busy && (paid || cart.units == 0),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f2): () {
            if (!checkout && !paid && !busy) scanner.requestFocus();
          },
        },
        child: Scaffold(
          appBar: AppBar(
            actions: [
              if (!paid && !checkout)
                PopupMenuButton<bool>(
                  tooltip: 'Add to catalog',
                  enabled: !busy && !loading,
                  icon: const Icon(Icons.add),
                  onSelected: (service) async {
                    if (await catalogEntry(
                          context,
                          widget.store,
                          widget.business,
                          service: service,
                        ) &&
                        mounted) {
                      search.clear();
                      await load();
                    }
                  },
                  itemBuilder:
                      (_) => const [
                        PopupMenuItem(value: false, child: Text('Add product')),
                        PopupMenuItem(value: true, child: Text('Add service')),
                      ],
                ),
            ],
            leading: IconButton(
              onPressed: busy ? null : back,
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Back',
            ),
            title: Text(
              paid
                  ? 'Receipt'
                  : checkout
                  ? 'Review cart'
                  : 'Point of sale',
            ),
          ),
          body: SafeArea(
            child:
                loading
                    ? const Center(child: CircularProgressIndicator())
                    : failed
                    ? Center(
                      child: TextButton(
                        onPressed: load,
                        child: const Text('Could not load stock. Retry'),
                      ),
                    )
                    : paid
                    ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: cartPanel(),
                      ),
                    )
                    : wide
                    ? Row(
                      children: [
                        Expanded(child: productGrid()),
                        const VerticalDivider(width: 1),
                        SizedBox(width: 350, child: cartPanel()),
                      ],
                    )
                    : checkout
                    ? cartPanel()
                    : Column(
                      children: [
                        Expanded(child: productGrid()),
                        bar(
                          cart.units == 0
                              ? 'Cart is empty'
                              : 'Review cart · ${cart.units} · ${amount(cart.total)}',
                          cart.units == 0
                              ? null
                              : () {
                                FocusScope.of(context).unfocus();
                                setState(() => checkout = true);
                              },
                        ),
                      ],
                    ),
          ),
        ),
      ),
    );
  }
}
