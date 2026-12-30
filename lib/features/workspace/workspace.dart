import '../operations/company_view.dart';
import '../inventory/catalog_entry.dart';
import '../operations/operations_page.dart';
import '../pos/pos_page.dart';
import '../quotations/quotation_book.dart';
import '../quotations/quotation_page.dart';
import 'workbench.dart';
import '../accounting/account_page.dart';
import '../accounting/ledger.dart';
import 'package:bizentra/data/local_database.dart';
import '../trading/history.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/shared/presentation.dart';
import 'package:bizentra/shared/entry_form.dart';
import 'package:bizentra/features/backup/backup_page.dart';
import 'package:bizentra/features/payments/settlement_page.dart';
import 'package:bizentra/features/trading/invoice_page.dart';
import 'package:bizentra/features/inventory/inventory_page.dart';
import 'package:bizentra/features/parties/party_page.dart';
import 'package:bizentra/features/reports/reports_page.dart';

class Workspace extends StatefulWidget {
  final Store store;
  final VoidCallback toggleTheme, lock;
  const Workspace({
    super.key,
    required this.store,
    required this.toggleTheme,
    required this.lock,
  });
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  Store get store => widget.store;
  List<DbRow> businesses = [], products = [], parties = [], documents = [];
  Map<String, int> balances = {};
  DbRow? business;
  int tab = 0;
  bool loading = true;
  String search = '';
  String get bid => value(business!, 'id');
  String cash(int n) => value(business!, 'currency') + ' ' + money(n);
  int balance(String a) => balances[a] ?? 0;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  int revision = 0;
  Future<void> refresh({String? select}) async {
    final request = ++revision;
    try {
      final bs = await store.businesses();
      final current = select ?? business?['id'];
      final chosen =
          bs.where((b) => b['id'] == current).firstOrNull ?? bs.firstOrNull;
      final p =
          chosen == null
              ? <DbRow>[]
              : await store.products(value(chosen, 'id'));
      final people =
          chosen == null ? <DbRow>[] : await store.parties(value(chosen, 'id'));
      final docs =
          chosen == null
              ? <DbRow>[]
              : await store.documents(value(chosen, 'id'), limit: 6);
      final totals =
          chosen == null
              ? <String, int>{}
              : await store.balances(value(chosen, 'id'));
      if (!mounted || request != revision) return;
      setState(() {
        businesses = bs;
        business = chosen;
        products = p;
        parties = people;
        documents = docs;
        balances = totals;
        loading = false;
      });
    } catch (e) {
      if (mounted && request == revision) {
        setState(() {
          loading = false;
          business = null;
          businesses = [];
          products = [];
          parties = [];
          documents = [];
          balances = {};
        });
        showError(context, e);
      }
    }
  }

  Future<void> removeLegacy() async {
    try {
      if (!await LocalDatabase.hasLegacy()) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No legacy plaintext database exists.'),
            ),
          );
        return;
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder:
            (c) => AlertDialog(
              title: const Text('Remove old plaintext database?'),
              content: const Text(
                'The encrypted copy is open. Verify your records and export a backup first. Removing the old database is permanent and does not remove the encrypted copy.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Remove old copy'),
                ),
              ],
            ),
      );
      if (ok == true) {
        await LocalDatabase.removeLegacy();
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Old database removed.')),
          );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> backups() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BackupPage(store: store)),
    );
    if (changed == true) await refresh();
  }

  Future<void> businessForm() async {
    String? created;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder:
            (_) => EntryForm(
              title: 'Create business',
              fields: [
                const Field('Business name'),
                const Field(
                  'Currency',
                  choices: ['PKR', 'USD', 'EUR', 'GBP', 'INR', 'AED'],
                ),
                Field('Home layout', choices: layouts.keys.toList()),
              ],
              save: (v) async {
                created = await store.createWorkspace(v[0], v[1], v[2]);
              },
            ),
      ),
    );
    if (done == true && mounted) {
      setState(() {
        tab = 0;
        loading = true;
        search = '';
      });
      await refresh(select: created);
    }
  }

  Future<void> serviceForm() async {
    if (await catalogEntry(context, store, bid, service: true) && mounted)
      await refresh();
  }

  String get mode => business?['mode'] as String? ?? 'Retail';

  Future<void> configure() async {
    final next = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder:
          (c) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(
                  title: Text('Choose your home layout'),
                  subtitle: Text(
                    'All tools stay available. This changes only this business.',
                  ),
                ),
                for (final entry in layouts.entries)
                  ListTile(
                    selected: mode == entry.key,
                    leading: Icon(entry.value.first.icon),
                    title: Text(entry.key),
                    subtitle: Text(explanations[entry.key]!),
                    trailing:
                        mode == entry.key
                            ? const Icon(Icons.check_circle)
                            : null,
                    onTap: () => Navigator.pop(c, entry.key),
                  ),
              ],
            ),
          ),
    );
    if (next == null || !mounted || next == mode) return;
    try {
      await store.setMode(bid, next);
      if (mounted) await refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> visit(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) await refresh();
  }

  Future<void> run(Task task) async {
    final currency = value(business!, 'currency');
    switch (task) {
      case Task.checkout:
        await visit(POSPage(store, bid, currency));
      case Task.companies:
        final id = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => CompanyView(store)),
        );
        if (id != null && mounted) {
          setState(() {
            tab = 0;
            loading = true;
            search = '';
          });
          await refresh(select: id);
        }
      case Task.control:
        await visit(OperationsPage(store, bid, currency));

      case Task.invoice:
        await invoice(true);
      case Task.purchase:
        await invoice(false);
      case Task.product:
        await productForm();
      case Task.service:
        await serviceForm();
      case Task.customer:
        await partyForm();
      case Task.expense:
        await record('expense');
      case Task.receive:
        await record('receipt');
      case Task.pay:
        await record('payment');
      case Task.counts:
        await visit(InventoryPage(store, bid));
      case Task.reports:
        await visit(ReportsPage(store, bid));
      case Task.quotes:
        final open = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => QuotationPage(QuotationBook(store, bid)),
          ),
        );
        if (open == true && mounted) await invoice(true);
      case Task.contacts:
      case Task.stock:
      case Task.history:
        setState(() {
          search = '';
          tab =
              task == Task.contacts
                  ? 3
                  : task == Task.stock
                  ? 2
                  : 1;
        });
    }
  }

  Future<void> productForm() async {
    if (await catalogEntry(context, store, bid) && mounted) await refresh();
  }

  Future<void> editProduct(DbRow p) => form(
    p['service'] == 1 ? 'Edit service' : 'Edit product',
    [
      Field(
        p['service'] == 1 ? 'Service name' : 'Product name',
        initial: value(p, 'name'),
      ),
      Field('SKU', initial: value(p, 'sku')),
      Field(
        p['service'] == 1 ? 'Rate' : 'Selling price',
        numeric: true,
        initial: money(number(p, 'price')),
      ),
      if (p['service'] != 1)
        Field(
          'Low-stock threshold',
          numeric: true,
          initial: value(p, 'reorder'),
        ),
    ],
    (v) => store.updateProduct(
      bid,
      value(p, 'id'),
      v[0],
      v[1],
      parseMoney(v[2]),
      p['service'] == 1 ? 0 : int.tryParse(v[3]) ?? -1,
    ),
  );
  Future<void> editParty(DbRow p) => form('Edit party', [
    Field('Name', initial: value(p, 'name')),
    Field('Phone', optional: true, initial: value(p, 'phone')),
  ], (v) => store.updateParty(bid, value(p, 'id'), v[0], v[1]));
  Future<void> partyForm() => form('New party', [
    const Field('Name'),
    const Field('Phone', optional: true),
    const Field('Role', choices: ['customer', 'supplier', 'both']),
  ], (v) => store.addParty(bid, v[0], v[1], v[2]));
  Future<void> form(
    String title,
    List<Field> fields,
    Future<void> Function(List<String>) save,
  ) async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EntryForm(title: title, fields: fields, save: save),
      ),
    );
    if (done == true) await refresh();
  }

  Future<void> invoice(bool sale) async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder:
            (_) => InvoicePage(
              store: store,
              business: bid,
              currency: value(business!, 'currency'),
              sale: sale,
            ),
      ),
    );
    if (done == true) await refresh();
  }

  Future<void> record(String kind) async {
    if (kind != 'expense') {
      final result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder:
              (_) => SettlementPage(
                store: store,
                business: bid,
                currency: value(business!, 'currency'),
                receipt: kind == 'receipt',
              ),
        ),
      );
      if (result == true) await refresh();
      return;
    }
    await form(
      'Expense',
      const [Field('Amount', numeric: true), Field('Note', optional: true)],
      (v) => store.postMoney(
        business: bid,
        document: Store.id(),
        kind: 'expense',
        amount: parseMoney(v.first),
        note: v.last,
      ),
    );
  }

  bool matches(DbRow r, List<String> fields) => fields.any(
    (k) => value(r, k).toLowerCase().contains(search.toLowerCase()),
  );
  Widget empty(String label) => Padding(
    padding: const EdgeInsets.all(24),
    child: Center(child: Text(label)),
  );
  Widget heading(String label, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (trailing != null) trailing,
      ],
    ),
  );
  Widget metric(String label, int n) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            cash(n),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
      ],
    ),
  );
  Widget home() => Workbench(
    mode: mode,
    tasks: layouts[mode]!,
    configure: configure,
    run: run,
    overview: heading('Business overview', trailing: const Text('All time')),
    metrics: [
      metric('Sales', -balance('Sales')),
      metric('Cash', balance('Cash')),
      metric('Receivables', balance('Receivables')),
      metric('Payables', -balance('Payables')),
    ],
    recent: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (products.isEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.add_circle_outline),
            title: Text(
              mode == 'Services'
                  ? 'Add your first service'
                  : 'Add your first product',
            ),
            subtitle: Text(
              mode == 'Services'
                  ? 'Set a rate to start invoicing.'
                  : 'Include opening units to sell immediately.',
            ),
            onTap: mode == 'Services' ? serviceForm : productForm,
          ),
        heading(
          'Recent transactions',
          trailing: TextButton(
            onPressed: () => run(Task.history),
            child: const Text('All'),
          ),
        ),
        if (documents.isEmpty && products.isNotEmpty)
          empty('No transactions yet.'),
        ...documents.map(documentTile),
      ],
    ),
  );
  Widget documentTile(DbRow d) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(
      radius: 18,
      child: Icon(
        d['kind'] == 'sale' ? Icons.arrow_downward : Icons.receipt_long,
        size: 18,
      ),
    ),
    title: Text(
      documentName(d) +
          ' · ' +
          (d['party_name']?.toString() ??
              (d['kind'] == 'Stock count' ? 'Inventory' : 'Cash')),
    ),
    subtitle: Text(
      value(d, 'created').split('T').first +
          (number(d, 'outstanding') > 0
              ? ' · Due ' + cash(number(d, 'outstanding'))
              : ''),
    ),
    trailing: Text(cash(number(d, 'total'))),
    onTap: () => documentDetail(d),
  );
  String documentName(DbRow d) =>
      kindName(value(d, 'kind')) +
      (d['reversal_of'] != null
          ? ' reversal'
          : d['reversed_by'] != null
          ? ' (reversed)'
          : '');
  Future<void> reverseDocument(DbRow d) async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder:
            (_) => EntryForm(
              title: 'Reverse ' + documentName(d),
              fields: const [Field('Reason for reversal')],
              save:
                  (v) => store.reverseCash(
                    business: bid,
                    original: value(d, 'id'),
                    replacement: Store.id(),
                    reason: v[0],
                  ),
            ),
      ),
    );
    if (done == true) await refresh();
  }

  Future<void> documentDetail(DbRow d) async {
    try {
      final lines = await store.documentLines(value(d, 'id'));
      final journal = await Ledger(store, bid).document(value(d, 'id'));
      final allocations = await store.allocations(bid, value(d, 'id'));
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder:
              (_) => Scaffold(
                appBar: AppBar(
                  title: Text(documentName(d)),
                  actions: [
                    IconButton(
                      tooltip: 'Print or share PDF',
                      icon: const Icon(Icons.print),
                      onPressed: () async {
                        try {
                          final pdf = pw.Document();
                          pdf.addPage(
                            pw.MultiPage(
                              build:
                                  (_) => [
                                    pw.Text(
                                      value(business!, 'name'),
                                      style: pw.TextStyle(
                                        fontSize: 20,
                                        fontWeight: pw.FontWeight.bold,
                                      ),
                                    ),
                                    pw.Text(
                                      documentName(d) + ' · ' + value(d, 'id'),
                                    ),
                                    pw.Text(value(d, 'created')),
                                    pw.Text(
                                      'Party: ' +
                                          (d['party_name']?.toString() ??
                                              (d['kind'] == 'Stock count'
                                                  ? 'Inventory'
                                                  : 'Cash')),
                                    ),
                                    pw.SizedBox(height: 12),
                                    ...lines.map(
                                      (l) => pw.Text(
                                        value(l, 'name') +
                                            ' × ' +
                                            value(l, 'quantity') +
                                            '  ' +
                                            cash(
                                              number(l, 'price') *
                                                  number(l, 'quantity'),
                                            ),
                                      ),
                                    ),
                                    pw.Divider(),
                                    pw.Text(
                                      'Discount: ' +
                                          cash(number(d, 'discount')),
                                    ),
                                    pw.Text('Tax: ' + cash(number(d, 'tax'))),
                                    pw.Text(
                                      'Total: ' + cash(number(d, 'total')),
                                    ),
                                    if (d['kind'] != 'Stock count')
                                      pw.Text(
                                        'Paid at posting: ' +
                                            cash(number(d, 'paid')),
                                      ),
                                    pw.Text(value(d, 'note')),
                                  ],
                            ),
                          );
                          await Printing.layoutPdf(onLayout: (_) => pdf.save());
                        } catch (e) {
                          if (mounted) showError(context, e);
                        }
                      },
                    ),
                  ],
                ),
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(value(d, 'id')),
                    Text(value(d, 'created')),
                    Text(
                      d['party_name']?.toString() ??
                          (d['kind'] == 'Stock count' ? 'Inventory' : 'Cash'),
                    ),
                    ...lines.map(
                      (l) => ListTile(
                        title: Text(value(l, 'name')),
                        subtitle: Text(
                          value(l, 'quantity') +
                              ' × ' +
                              cash(number(l, 'price')),
                        ),
                        trailing: Text(
                          cash(number(l, 'quantity') * number(l, 'price')),
                        ),
                      ),
                    ),
                    const Divider(),
                    Text('Discount: ' + cash(number(d, 'discount'))),
                    Text('Tax: ' + cash(number(d, 'tax'))),
                    Text('Total: ' + cash(number(d, 'total'))),
                    if (d['kind'] != 'Stock count')
                      Text('Paid at posting: ' + cash(number(d, 'paid'))),
                    Text(value(d, 'note')),
                    if (['sale', 'purchase'].contains(d['kind']) &&
                        d['reversal_of'] == null)
                      Text('Outstanding: ' + cash(number(d, 'outstanding'))),
                    if (journal.isNotEmpty)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Journal entries'),
                        subtitle: Text(
                          value(journal.first, 'action') +
                              ' · ' +
                              value(journal.first, 'created'),
                        ),
                        children: [
                          for (final line in journal)
                            ListTile(
                              dense: true,
                              title: Text(value(line, 'account')),
                              trailing: Text(
                                number(line, 'debit') > 0
                                    ? 'Dr ' + cash(number(line, 'debit'))
                                    : 'Cr ' + cash(number(line, 'credit')),
                              ),
                            ),
                        ],
                      ),
                    if (allocations.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Payment allocations',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    for (final a in allocations)
                      ListTile(
                        dense: true,
                        title: Text(
                          a['invoice'] == d['id']
                              ? 'Payment ' + value(a, 'payment').substring(0, 8)
                              : 'Invoice ' +
                                  value(a, 'invoice').substring(0, 8),
                        ),
                        subtitle: Text(
                          value(a, 'payment_date').split('T').first,
                        ),
                        trailing: Text(cash(number(a, 'amount'))),
                      ),
                    if (d['reversal_of'] != null)
                      Text('Reverses ' + value(d, 'reversal_of')),
                    if (d['reversed_by'] != null)
                      Text('Reversed by ' + value(d, 'reversed_by')),
                    if (d['reversal_of'] == null &&
                        d['reversed_by'] == null &&
                        ['sale', 'purchase', 'expense'].contains(d['kind']) &&
                        d['paid'] == d['total'])
                      OutlinedButton(
                        onPressed: () {
                          Navigator.pop(context);
                          reverseDocument(d);
                        },
                        child: const Text('Reverse transaction'),
                      ),
                  ],
                ),
              ),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget searchField(String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: TextField(
      key: ValueKey(tab),
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: label,
      ),
      onChanged: (s) => setState(() => search = s),
    ),
  );
  Widget listPage() => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      if (tab == 2) ...[
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: productForm,
                icon: const Icon(Icons.add),
                label: const Text('Product'),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: serviceForm,
                icon: const Icon(Icons.add),
                label: const Text('Service'),
              ),
            ),
          ],
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Count and adjust stock'),
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => InventoryPage(store, bid)),
            );
            if (mounted) await refresh();
          },
        ),
        searchField('Search name or SKU'),
        if (products.isEmpty) empty('Add your first product.'),
        ...products
            .where((p) => matches(p, ['name', 'sku']))
            .map(
              (p) => ListTile(
                dense: true,
                title: Text(value(p, 'name')),
                onTap: () => editProduct(p),
                subtitle: Text(
                  value(p, 'sku') + ' · ' + cash(number(p, 'price')),
                ),
                trailing:
                    p['service'] == 1
                        ? const Text('Service')
                        : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Stock ' + value(p, 'stock')),
                            if (number(p, 'stock') <= number(p, 'reorder'))
                              const Text(
                                'Low stock',
                                style: TextStyle(color: Colors.orange),
                              ),
                          ],
                        ),
              ),
            ),
      ],
      if (tab == 3) ...[
        FilledButton.icon(
          onPressed: partyForm,
          icon: const Icon(Icons.add),
          label: const Text('New party'),
        ),
        searchField('Search name or phone'),
        if (parties.isEmpty) empty('Add customers or suppliers.'),
        ...parties
            .where((p) => matches(p, ['name', 'phone']))
            .map(
              (p) => ListTile(
                dense: true,
                title: Text(value(p, 'name')),
                subtitle: Text(value(p, 'role') + ' · ' + value(p, 'phone')),
                trailing: IconButton(
                  tooltip: 'Edit party',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => editParty(p),
                ),
                onTap:
                    () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PartyPage(store, bid, p),
                      ),
                    ),
              ),
            ),
      ],
    ],
  );
  Widget reports() => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      ListTile(
        leading: const Icon(Icons.date_range),
        title: const Text('Reports by date'),
        trailing: const Icon(Icons.chevron_right),
        onTap:
            () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => ReportsPage(store, bid)),
            ),
      ),
      heading('Profit and loss · all time'),
      for (final a in ['Sales', 'Cost of sales', 'Expenses'])
        ListTile(
          dense: true,
          title: Text(a),
          trailing: Text(cash(a == 'Sales' ? -balance(a) : balance(a))),
        ),
      metric(
        'Net profit',
        -balance('Sales') - balance('Cost of sales') - balance('Expenses'),
      ),
      heading('Trial balance · all time'),
      for (final a in balances.keys)
        ListTile(
          dense: true,
          title: Text(a),
          onTap:
              () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder:
                      (_) => AccountPage(
                        Ledger(store, bid),
                        a,
                        value(business!, 'currency'),
                        balance(a),
                      ),
                ),
              ),
          subtitle: Text(balance(a) < 0 ? 'Credit' : 'Debit'),
          trailing: Text(cash(balance(a).abs())),
        ),
      ListTile(
        title: const Text('Net debit less credit'),
        trailing: Text(cash(balances.values.fold<int>(0, (a, b) => a + b))),
      ),
      heading('Stock valuation'),
      for (final p in products.where((r) => r['service'] != 1))
        ListTile(
          dense: true,
          title: Text(value(p, 'name')),
          trailing: Text(cash(number(p, 'stock_value'))),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    if (loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (business == null)
      return Scaffold(
        appBar: AppBar(title: const Text('Bizentra')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storefront, size: 48),
                const SizedBox(height: 12),
                Text(
                  'Your business, offline.',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Create a local business to manage sales, purchases, stock and accounts.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: businessForm,
                  child: const Text('Create business'),
                ),
                TextButton(
                  onPressed: backups,
                  child: const Text('Restore backup'),
                ),
                TextButton(
                  onPressed: widget.lock,
                  child: const Text('Lock app'),
                ),
                TextButton(onPressed: refresh, child: const Text('Reload')),
              ],
            ),
          ),
        ),
      );
    final destinations = [
      const NavigationDestination(
        icon: Icon(Icons.home_outlined),
        label: 'Home',
      ),
      const NavigationDestination(
        icon: Icon(Icons.receipt_long),
        label: 'Trading',
      ),
      const NavigationDestination(
        icon: Icon(Icons.inventory_2_outlined),
        label: 'Stock',
      ),
      const NavigationDestination(
        icon: Icon(Icons.people_outline),
        label: 'Parties',
      ),
      const NavigationDestination(
        icon: Icon(Icons.analytics_outlined),
        label: 'Reports',
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: bid,
            isExpanded: true,
            items:
                businesses
                    .map(
                      (b) => DropdownMenuItem(
                        value: value(b, 'id'),
                        child: Text(
                          value(b, 'name'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
            onChanged: (id) {
              if (id != null) {
                setState(() {
                  business = businesses.firstWhere((b) => b['id'] == id);
                  loading = true;
                  tab = 0;
                  search = '';
                });
                refresh();
              }
            },
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Point of sale',
            onPressed: () => run(Task.checkout),
            icon: const Icon(Icons.point_of_sale),
          ),
          IconButton(
            tooltip: 'Operations',
            onPressed: () => run(Task.control),
            icon: const Icon(Icons.dashboard_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (s) {
              if (s == 'business') businessForm();
              if (s == 'theme') widget.toggleTheme();
              if (s == 'reload') refresh();
              if (s == 'backup') backups();
              if (s == 'lock') widget.lock();
              if (s == 'legacy') removeLegacy();
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(value: 'business', child: Text('New business')),
                  PopupMenuItem(value: 'theme', child: Text('Toggle theme')),
                  PopupMenuItem(
                    value: 'backup',
                    child: Text('Backup and restore'),
                  ),
                  PopupMenuItem(
                    value: 'legacy',
                    child: Text('Remove old plaintext copy'),
                  ),
                  PopupMenuItem(value: 'lock', child: Text('Lock app')),
                  PopupMenuItem(value: 'reload', child: Text('Reload')),
                ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final content =
              tab == 0
                  ? home()
                  : tab == 4
                  ? reports()
                  : tab == 1
                  ? History(
                    key: ValueKey((bid, revision)),
                    store: store,
                    business: bid,
                    invoice: invoice,
                    tile: documentTile,
                  )
                  : listPage();
          if (MediaQuery.sizeOf(context).width < 700) return content;
          return Row(
            children: [
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected:
                    (i) => setState(() {
                      tab = i;
                      search = '';
                    }),
                labelType: NavigationRailLabelType.all,
                destinations:
                    destinations
                        .map(
                          (d) => NavigationRailDestination(
                            icon: d.icon,
                            label: Text(d.label),
                          ),
                        )
                        .toList(),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          );
        },
      ),
      bottomNavigationBar:
          MediaQuery.sizeOf(context).width >= 700
              ? null
              : NavigationBar(
                height: 64,
                selectedIndex: tab,
                destinations: destinations,
                onDestinationSelected:
                    (i) => setState(() {
                      tab = i;
                      search = '';
                    }),
              ),
    );
  }
}
