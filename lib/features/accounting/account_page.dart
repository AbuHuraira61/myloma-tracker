import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../domain/money.dart';
import '../../shared/presentation.dart';
import 'ledger.dart';

class AccountPage extends StatefulWidget {
  final Ledger ledger;
  final String account, currency;
  final int balance;
  const AccountPage(
    this.ledger,
    this.account,
    this.currency,
    this.balance, {
    super.key,
  });
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final entries = <DbRow>[];
  final balances = <int>[];
  late int previous = widget.balance;
  bool loading = false, more = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() => loading = true);
    try {
      final page = await widget.ledger.account(
        widget.account,
        offset: entries.length,
      );
      if (!mounted) return;
      for (final row in page.take(50)) {
        balances.add(previous);
        previous -= number(row, 'debit') - number(row, 'credit');
        entries.add(row);
      }
      more = page.length > 50;
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String display(int n) =>
      widget.currency +
      ' ' +
      money(n.abs()) +
      (n < 0
          ? ' Cr'
          : n > 0
          ? ' Dr'
          : '');
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.account)),
    body: ListView.builder(
      itemCount: entries.length + 2,
      itemBuilder: (context, i) {
        if (i == 0)
          return ListTile(
            title: const Text('Current balance'),
            subtitle: Text(display(widget.balance)),
          );
        if (i > entries.length) {
          if (loading) return const LinearProgressIndicator();
          if (more)
            return TextButton(
              onPressed: load,
              child: const Text('Load older entries'),
            );
          return ListTile(
            title: const Text('Opening balance'),
            subtitle: Text(display(previous)),
          );
        }
        final row = entries[i - 1];
        final label =
            kindName(value(row, 'kind')) +
            (row['reversal_of'] == null ? '' : ' reversal');
        return ExpansionTile(
          title: Text(label),
          subtitle: Text(
            value(row, 'created').split('T').first +
                ' · ' +
                display(number(row, 'debit') - number(row, 'credit')),
          ),
          children: [
            ListTile(
              title: Text('Balance after entry · ' + display(balances[i - 1])),
              subtitle: SelectableText(
                [
                  value(row, 'party'),
                  value(row, 'note'),
                  value(row, 'id'),
                ].where((s) => s.isNotEmpty).join('\n'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
