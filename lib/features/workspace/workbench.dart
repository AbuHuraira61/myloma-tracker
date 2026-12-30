import 'package:flutter/material.dart';

enum Task {
  checkout('Point of sale', Icons.point_of_sale, 'Scan items and take cash'),
  invoice(
    'New invoice',
    Icons.receipt_long_outlined,
    'Cash, credit or partial payment',
  ),
  quotes(
    'Quotations',
    Icons.request_quote_outlined,
    'Review offers and convert to sales',
  ),
  product(
    'Add product',
    Icons.add_box_outlined,
    'Stocked goods with a selling price',
  ),
  service(
    'Add service',
    Icons.design_services_outlined,
    'Bill time or work without inventory',
  ),
  purchase(
    'Purchase',
    Icons.shopping_cart_outlined,
    'Receive goods from suppliers',
  ),
  receive('Receive money', Icons.south_west, 'Collect customer balances'),
  pay('Pay supplier', Icons.north_east, 'Settle purchase invoices'),
  expense('Expense', Icons.wallet_outlined, 'Record a cash expense'),
  customer('Add contact', Icons.person_add_alt, 'Customer or supplier'),
  counts(
    'Stock counts',
    Icons.fact_check_outlined,
    'Opening quantities and adjustments',
  ),
  companies(
    'All businesses',
    Icons.domain_outlined,
    'Compare sales, profit and balances by currency',
  ),
  control(
    'Operations',
    Icons.dashboard_outlined,
    'Sales, stock and outstanding invoices',
  ),
  reports(
    'Analyze results',
    Icons.query_stats,
    'Compare dates and export reports',
  ),
  history('Transactions', Icons.history, 'Search payments and documents'),
  contacts('Contacts', Icons.people_outline, 'Statements and balances'),
  stock('Catalog', Icons.category_outlined, 'Products and services');

  final String title, description;
  final IconData icon;
  const Task(this.title, this.icon, this.description);
}

const layouts = <String, List<Task>>{
  'Retail': [
    Task.checkout,
    Task.invoice,
    Task.purchase,
    Task.product,
    Task.counts,
    Task.expense,
  ],
  'Wholesale': [
    Task.invoice,
    Task.purchase,
    Task.receive,
    Task.pay,
    Task.quotes,
    Task.counts,
  ],
  'Services': [
    Task.invoice,
    Task.service,
    Task.quotes,
    Task.customer,
    Task.receive,
    Task.expense,
  ],
  'Management': [
    Task.control,
    Task.companies,
    Task.reports,
    Task.contacts,
    Task.history,
    Task.pay,
  ],
};
const explanations = {
  'Retail': 'Fast checkout and stock counts',
  'Wholesale': 'Bulk sales, purchasing and balances',
  'Services': 'Bill work by job, session or hour',
  'Management': 'Review operations, cash and reports',
};

class Workbench extends StatelessWidget {
  final String mode;
  final List<Task> tasks;
  final void Function(Task) run;
  final VoidCallback configure;
  final Widget overview, recent;
  final List<Widget> metrics;
  const Workbench({
    super.key,
    required this.mode,
    required this.tasks,
    required this.run,
    required this.configure,
    required this.overview,
    required this.recent,
    required this.metrics,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 940;
    final scaled = MediaQuery.textScalerOf(context).scale(14);
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: EdgeInsets.zero,
                ),
                onPressed: configure,
                icon: const Icon(Icons.tune, size: 18),
                label: Text(mode + ' layout', overflow: TextOverflow.ellipsis),
              ),
            ),
            TextButton.icon(
              onPressed: () => launch(context),
              icon: const Icon(Icons.apps, size: 18),
              label: const Text('All tools'),
            ),
          ],
        ),
        Material(
          color: colors.primary,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => run(tasks.first),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              child: Row(
                children: [
                  Icon(tasks.first.icon, color: colors.onPrimary, size: 28),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tasks.first.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          tasks.first.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.arrow_forward, color: colors.onPrimary, size: 19),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (c, b) {
            final cols =
                b.maxWidth >= 510
                    ? 3
                    : b.maxWidth < 280 || scaled > 19
                    ? 1
                    : 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final task in [
                  ...tasks.skip(1),
                  if (!tasks.contains(Task.control))
                    Task.control
                  else if (!tasks.contains(Task.checkout))
                    Task.checkout
                  else
                    Task.history,
                ])
                  SizedBox(
                    width: (b.maxWidth - (cols - 1) * 8) / cols,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        side: BorderSide(color: colors.outlineVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => run(task),
                      icon: Icon(task.icon, size: 18),
                      label: Text(
                        task.title,
                        style: theme.textTheme.labelMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        overview,
        const SizedBox(height: 6),
        LayoutBuilder(
          builder:
              (c, b) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in metrics)
                    SizedBox(
                      width: scaled > 20 ? b.maxWidth : (b.maxWidth - 8) / 2,
                      child: m,
                    ),
                ],
              ),
        ),
      ],
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: controls),
              const SizedBox(width: 22),
              Expanded(flex: 5, child: summary),
            ],
          )
        else ...[
          controls,
          summary,
        ],
        recent,
      ],
    );
  }

  Future<void> launch(BuildContext context) async {
    final task = await showModalBottomSheet<Task>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const ToolList(),
    );
    if (task != null && context.mounted) run(task);
  }
}

class ToolList extends StatefulWidget {
  const ToolList({super.key});
  @override
  State<ToolList> createState() => _ToolListState();
}

class _ToolListState extends State<ToolList> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final visible =
        Task.values
            .where(
              (t) => (t.title + ' ' + t.description).toLowerCase().contains(
                query.trim().toLowerCase(),
              ),
            )
            .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Find a task',
                ),
                onChanged: (v) => setState(() => query = v),
                onSubmitted: (_) {
                  if (visible.length == 1)
                    Navigator.pop(context, visible.first);
                },
              ),
            ),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No matching tools'),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: visible.length,
                itemBuilder: (context, i) {
                  final t = visible[i];
                  return ListTile(
                    leading: Icon(t.icon),
                    title: Text(t.title),
                    subtitle: Text(t.description),
                    onTap: () => Navigator.pop(context, t),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
