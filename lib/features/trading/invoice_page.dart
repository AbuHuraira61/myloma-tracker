import '../inventory/catalog_entry.dart';
import '../quotations/quotation_book.dart';
import 'held_orders.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/shared/presentation.dart';
import 'package:bizentra/shared/entry_form.dart';
import 'package:bizentra/features/trading/product_picker.dart';

class CartRow {
  final DbRow product;
  final TextEditingController qty = TextEditingController(text: '1');
  final TextEditingController price;
  CartRow(this.product, bool sale)
    : price = TextEditingController(
        text: sale ? money(number(product, 'price')) : '',
      );
  InvoiceLine get line => InvoiceLine(
    value(product, 'id'),
    int.tryParse(qty.text) ?? 0,
    parseMoney(price.text),
  );
  void dispose() {
    qty.dispose();
    price.dispose();
  }
}

class InvoicePage extends StatefulWidget {
  final Store store;
  final String business, currency;
  final bool sale;
  const InvoicePage({
    super.key,
    required this.store,
    required this.business,
    required this.currency,
    required this.sale,
  });
  @override
  State<InvoicePage> createState() => _InvoicePageState();
}

class _InvoicePageState extends State<InvoicePage> with WidgetsBindingObserver {
  List<DbRow> products = [], parties = [];
  final cart = <CartRow>[];
  final scanner = TextEditingController();
  final paid = TextEditingController();
  final note = TextEditingController();
  String docId = Store.id();
  final discount = TextEditingController(text: '0');
  final tax = TextEditingController(text: '0');
  bool restored = false, finished = false, dirty = false;
  Timer? draftTimer;
  Future<void> draftWrites = Future.value();
  String draftStatus = '';
  String? party;
  bool loading = true, saving = false, fullPayment = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<void> load() async {
    try {
      final p = await widget.store.products(widget.business);
      final a = await widget.store.parties(widget.business);
      final draft =
          restored
              ? null
              : await widget.store.loadDraft(widget.business, widget.sale);
      if (mounted)
        setState(() {
          products =
              widget.sale ? p : p.where((row) => row['service'] != 1).toList();
          parties =
              a
                  .where(
                    (r) =>
                        r['role'] == 'both' ||
                        r['role'] == (widget.sale ? 'customer' : 'supplier'),
                  )
                  .toList();
          loading = false;
          if (!restored) {
            restored = true;
            if (draft != null) {
              docId = draft['id'] as String;
              party = draft['party'] as String?;
              if (!parties.any((p) => p['id'] == party)) party = null;
              paid.text = draft['paid'] as String;
              note.text = draft['note'] as String;
              discount.text = draft['discount'] as String? ?? '0';
              tax.text = draft['tax'] as String? ?? '0';
              fullPayment = draft['fullPayment'] as bool;
              for (final item in draft['items'] as List) {
                final product =
                    products
                        .where((p) => p['id'] == item['product'])
                        .firstOrNull;
                if (product != null) {
                  final row = CartRow(product, widget.sale);
                  row.qty.text = item['qty'] as String;
                  row.price.text = item['price'] as String;
                  cart.add(row);
                }
              }
            }
          }
        });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        showError(context, e);
      }
    }
  }

  InvoiceTotals? get totals {
    try {
      return InvoiceTotals(
        cart.fold<int>(0, (a, r) => a + r.line.total),
        parseMoney(discount.text),
        parseMoney(tax.text),
      );
    } catch (_) {
      return null;
    }
  }

  int? get total => totals?.total;
  Map<String, Object?> snapshot() => {
    'id': docId,
    'party': party,
    'paid': paid.text,
    'note': note.text,
    'discount': discount.text,
    'tax': tax.text,
    'fullPayment': fullPayment,
    'items':
        cart
            .map(
              (r) => {
                'product': value(r.product, 'id'),
                'qty': r.qty.text,
                'price': r.price.text,
              },
            )
            .toList(),
  };
  Future<void> enqueueDraft(Map<String, Object?> payload) {
    final next = draftWrites.then(
      (_) => widget.store.saveDraft(widget.business, widget.sale, payload),
    );
    draftWrites = next.then<void>(
      (_) {
        if (mounted && !finished && !dirty)
          setState(() => draftStatus = 'Draft saved locally');
      },
      onError: (Object e, StackTrace stack) {
        if (mounted && !finished)
          setState(() {
            dirty = true;
            draftStatus = 'Draft not saved — retry';
          });
      },
    );
    return next;
  }

  void changed() {
    if (!mounted || !restored || finished || saving) return;
    setState(() {
      dirty = true;
      draftStatus = 'Saving draft…';
    });
    draftTimer?.cancel();
    draftTimer = Timer(const Duration(milliseconds: 350), flushDraft);
  }

  void flushDraft() {
    draftTimer?.cancel();
    if (!dirty || finished || saving) return;
    dirty = false;
    unawaited(enqueueDraft(snapshot()).catchError((Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden)
      flushDraft();
  }

  Future<void> hold({bool quote = false}) async {
    if (saving || loading) return;
    if (cart.isEmpty) {
      showError(context, StateError('Add items before holding an order.'));
      return;
    }
    String name = '';
    final label = await showDialog<String>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: Text(quote ? 'Save quotation' : 'Hold order'),
            content: TextField(
              autofocus: true,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Name or reference'),
              onChanged: (v) => name = v,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, name),
                child: Text(quote ? 'Save' : 'Hold'),
              ),
            ],
          ),
    );
    if (!mounted || label == null) return;
    setState(() => saving = true);
    draftTimer?.cancel();
    try {
      final data = snapshot();
      await draftWrites;
      if (quote) {
        await QuotationBook(widget.store, widget.business).issue(data, label);
      } else
        await HeldOrders(
          widget.store,
          widget.business,
        ).hold(widget.sale, data, label);
      finished = true;
      dirty = false;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => saving = false);
        changed();
      }
    }
  }

  Future<void> saveDraft() async {
    if (saving) return;
    setState(() => saving = true);
    draftTimer?.cancel();
    try {
      dirty = false;
      await enqueueDraft(snapshot());
      finished = true;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() {
          saving = false;
          dirty = true;
        });
      }
    }
  }

  Future<void> discard() async {
    if (saving) return;
    setState(() => saving = true);
    draftTimer?.cancel();
    try {
      await draftWrites;
      await widget.store.discardDraft(widget.business, widget.sale);
      finished = true;
      dirty = false;
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => saving = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    draftTimer?.cancel();
    if (dirty && !finished && !saving)
      unawaited(enqueueDraft(snapshot()).catchError((Object _) {}));
    for (final r in cart) {
      r.dispose();
    }
    scanner.dispose();
    paid.dispose();
    note.dispose();
    discount.dispose();
    tax.dispose();
    super.dispose();
  }

  void scan(String code) {
    final p = products.where((row) => row['sku'] == code.trim()).firstOrNull;
    if (p == null) {
      showError(context, StateError('No product with this SKU.'));
      return;
    }
    final existing =
        cart
            .where(
              (row) =>
                  row.product['id'] == p['id'] &&
                  row.price.text == money(number(p, 'price')),
            )
            .firstOrNull;
    if (existing == null) {
      if (cart.length >= 100) {
        showError(context, StateError('Maximum 100 lines.'));
        return;
      }
      cart.add(CartRow(p, true));
    } else {
      final qty = int.tryParse(existing.qty.text);
      if (qty == null || qty < 1 || qty >= 100000) {
        showError(context, StateError('Check the existing quantity.'));
        return;
      }
      existing.qty.text = (qty + 1).toString();
    }
    changed();
  }

  Future<void> pickProduct() async {
    final product = await showModalBottomSheet<DbRow>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => ProductPicker(products: products, currency: widget.currency),
    );
    if (product != null && mounted) {
      setState(() => cart.add(CartRow(product, widget.sale)));
      changed();
    }
  }

  Future<void> addProduct({bool service = false}) async {
    final before = products.map((p) => p['id']).toSet();
    if (!await catalogEntry(
          context,
          widget.store,
          widget.business,
          service: service,
        ) ||
        !mounted)
      return;
    await load();
    if (!mounted) return;
    final added = products.where((p) => !before.contains(p['id'])).toList();
    if (added.length == 1 && cart.length < 100) {
      cart.add(CartRow(added.single, widget.sale));
      changed();
    }
  }

  Future<void> addParty() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder:
            (_) => EntryForm(
              title: 'New party',
              fields: const [Field('Name'), Field('Phone', optional: true)],
              save:
                  (v) => widget.store.addParty(
                    widget.business,
                    v[0],
                    v[1],
                    widget.sale ? 'customer' : 'supplier',
                  ),
            ),
      ),
    );
    if (ok == true) await load();
  }

  Future<void> submit() async {
    if (saving) return;
    setState(() => saving = true);
    draftTimer?.cancel();
    try {
      await draftWrites;
      final lines = cart.map((r) => r.line).toList();
      await widget.store.postInvoice(
        business: widget.business,
        document: docId,
        sale: widget.sale,
        party: party,
        lines: lines,
        paid: fullPayment ? (total ?? 0) : parseMoney(paid.text),
        note: note.text,
        discount: parseMoney(discount.text),
        taxBasisPoints: parseMoney(tax.text),
      );
      finished = true;
      dirty = false;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => saving = false);
        changed();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.sale ? 'New sale' : 'New purchase'),
      actions: [
        PopupMenuButton<String>(
          enabled: !loading && !saving,
          onSelected: (s) {
            if (s == 'quote') hold(quote: true);
            if (s == 'hold') hold();
            if (s == 'draft') saveDraft();
            if (s == 'discard') discard();
          },
          itemBuilder:
              (_) => [
                if (widget.sale)
                  const PopupMenuItem(
                    value: 'quote',
                    child: Text('Save quotation'),
                  ),
                PopupMenuItem(value: 'hold', child: Text('Hold order')),
                PopupMenuItem(value: 'draft', child: Text('Save draft')),
                PopupMenuItem(value: 'discard', child: Text('Discard draft')),
              ],
        ),
      ],
    ),
    body:
        loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: party,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Party'),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Cash / no party'),
                          ),
                          ...parties.map(
                            (p) => DropdownMenuItem(
                              value: value(p, 'id'),
                              child: Text(
                                value(p, 'name'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged:
                            saving
                                ? null
                                : (s) {
                                  setState(() => party = s);
                                  changed();
                                },
                      ),
                    ),
                    IconButton(
                      tooltip: 'New party',
                      onPressed: saving ? null : addParty,
                      icon: const Icon(Icons.person_add_alt),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: saving ? null : pickProduct,
                        icon: const Icon(Icons.search),
                        label: Text(
                          widget.sale
                              ? 'Product or service'
                              : 'Find product / SKU',
                        ),
                      ),
                    ),
                    if (widget.sale)
                      IconButton(
                        tooltip: 'New service',
                        icon: const Icon(Icons.design_services_outlined),
                        onPressed:
                            saving ? null : () => addProduct(service: true),
                      ),
                    IconButton(
                      tooltip: 'New product',
                      onPressed: saving ? null : addProduct,
                      icon: const Icon(Icons.add_box_outlined),
                    ),
                  ],
                ),
                if (widget.sale)
                  TextField(
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Scan or enter exact SKU',
                      prefixIcon: Icon(Icons.qr_code_scanner),
                    ),
                    controller: scanner,
                    textInputAction: TextInputAction.done,
                    onEditingComplete: () {
                      final code = scanner.text;
                      scanner.clear();
                      if (code.trim().isNotEmpty) scan(code);
                    },
                  ),
                if (draftStatus.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      draftStatus,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                const SizedBox(height: 8),
                for (final r in cart)
                  Card(
                    key: ObjectKey(r),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  value(r.product, 'name'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove item',
                                onPressed:
                                    saving
                                        ? null
                                        : () {
                                          setState(() {
                                            cart.remove(r);
                                            r.dispose();
                                          });
                                          changed();
                                        },
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: r.qty,
                                  enabled: !saving,
                                  decoration: const InputDecoration(
                                    labelText: 'Qty',
                                  ),
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => changed(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: r.price,
                                  enabled: !saving,
                                  decoration: const InputDecoration(
                                    labelText: 'Unit price',
                                  ),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  onChanged: (_) => changed(),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ExpansionTile(
                  title: const Text('Discount and tax'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: discount,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Invoice discount',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => changed(),
                      ),
                    ),
                    TextField(
                      controller: tax,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Tax % (exclusive)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => changed(),
                    ),
                    if (totals != null)
                      ListTile(
                        dense: true,
                        title: const Text('Tax amount'),
                        trailing: Text(money(totals!.tax)),
                      ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Paid in full'),
                  value: fullPayment,
                  onChanged:
                      saving
                          ? null
                          : (v) {
                            setState(() => fullPayment = v);
                            changed();
                          },
                ),
                if (!fullPayment)
                  TextField(
                    controller: paid,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Amount paid (0 for credit)',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => changed(),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  enabled: !saving,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                  onChanged: (_) => changed(),
                ),
              ],
            ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Total: ' +
                    widget.currency +
                    ' ' +
                    (total == null ? '—' : money(total!)),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton(
              onPressed: saving || cart.isEmpty ? null : submit,
              child: Text(saving ? 'Saving…' : 'Post'),
            ),
          ],
        ),
      ),
    ),
  );
}
