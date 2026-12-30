import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../data/store.dart';
import '../../domain/money.dart';
import '../../shared/presentation.dart';
import 'quotation_book.dart';

class QuotationPage extends StatefulWidget {
  final QuotationBook book;
  const QuotationPage(this.book, {super.key});
  @override
  State<QuotationPage> createState() => _QuotationPageState();
}

class _QuotationPageState extends State<QuotationPage> {
  late Future<List<DbRow>> records = widget.book.list();
  bool busy = false;
  Future<void> convert(String key) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.book.convert(key);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => busy = false);
      }
    }
  }

  Future<void> printQuote(List<String> lines) async {
    try {
      final pdf = pw.Document();
      pdf.addPage(
        pw.MultiPage(
          build:
              (_) => [
                pw.Header(level: 0, text: 'Quotation'),
                for (final line in lines)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 4),
                    child: pw.Text(line),
                  ),
              ],
        ),
      );
      await Printing.layoutPdf(onLayout: (_) => pdf.save());
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget quote(DbRow row) {
    final data = jsonDecode(row['payload'] as String) as Map;
    String amount(int n) => data['currency'].toString() + ' ' + money(n);
    final lines = <String>[
      data['shop'] as String,
      'Reference: ' + data['label'].toString(),
      value(row, 'updated').split('T').first +
          ' · ' +
          data['customer'].toString(),
      for (final item in data['items'] as List)
        "${item['name']} · ${item['qty']} × ${item['price']} = ${amount(item['amount'])}",
      'Subtotal: ' + amount(data['subtotal']),
      'Discount: ' + amount(parseMoney(data['discount'])),
      'Tax: ' + amount(data['taxAmount']),
      'Total: ' + amount(data['total']),
      if (data['note'] != '') data['note'] as String,
      'Quotation only. No stock reserved or payment recorded.',
    ];
    return ExpansionTile(
      title: Text(data['label'] as String),
      subtitle: Text(
        data['customer'].toString() + ' · ' + amount(data['total']),
      ),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines) Text(line),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => printQuote(lines),
              icon: const Icon(Icons.print),
              label: const Text('Print PDF'),
            ),
            if (row['invoice'] == null)
              FilledButton(
                onPressed: busy ? null : () => convert(value(row, 'kind')),
                child: const Text('Create sale draft'),
              )
            else
              Text(
                (row['reversed'] == null ? 'Invoiced · ' : 'Reversed · ') +
                    value(row, 'invoice'),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quotations')),
    body: FutureBuilder<List<DbRow>>(
      future: records,
      builder: (context, s) {
        if (s.hasError)
          return Center(
            child: TextButton(
              onPressed: () => setState(() => records = widget.book.list()),
              child: const Text('Could not load. Retry'),
            ),
          );
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        if (s.data!.isEmpty)
          return const Center(
            child: Text('Choose Save quotation from the New sale menu.'),
          );
        return ListView.builder(
          itemCount: s.data!.length,
          itemBuilder: (_, i) => quote(s.data![i]),
        );
      },
    ),
  );
}
