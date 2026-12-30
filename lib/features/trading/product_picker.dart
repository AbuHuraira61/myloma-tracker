import 'package:flutter/material.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/shared/presentation.dart';

class ProductPicker extends StatefulWidget {
  final List<DbRow> products;
  final String currency;
  const ProductPicker({
    super.key,
    required this.products,
    required this.currency,
  });
  @override
  State<ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<ProductPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final filtered =
        widget.products
            .where(
              (p) =>
                  q.isEmpty ||
                  value(p, 'name').toLowerCase().contains(q) ||
                  value(p, 'sku').toLowerCase().contains(q),
            )
            .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .62,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => query = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Product name or SKU',
                ),
              ),
            ),
            if (filtered.isEmpty)
              const Expanded(
                child: Center(child: Text('No matching products.')),
              ),
            if (filtered.isNotEmpty)
              Expanded(
                child: ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, i) {
                    final p = filtered[i];
                    return ListTile(
                      dense: true,
                      title: Text(value(p, 'name')),
                      subtitle: Text(
                        p['service'] == 1
                            ? 'Service'
                            : value(p, 'sku') + ' · Stock ' + value(p, 'stock'),
                      ),
                      trailing: Text(
                        widget.currency + ' ' + money(number(p, 'price')),
                      ),
                      onTap: () => Navigator.pop(context, p),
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
