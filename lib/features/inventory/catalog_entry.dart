import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../domain/money.dart';
import '../../shared/entry_form.dart';
import 'adjustments.dart';

Future<bool> catalogEntry(
  BuildContext context,
  Store store,
  String business, {
  bool service = false,
}) async {
  final saved = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder:
          (_) => EntryForm(
            title: service ? 'Add service' : 'Add product',
            fields:
                service
                    ? const [
                      Field('Service name'),
                      Field('Rate per job, hour or session', numeric: true),
                    ]
                    : const [
                      Field('Product name'),
                      Field('Selling price', numeric: true),
                      Field('SKU or barcode (auto if blank)', optional: true),
                      Field('Opening units', numeric: true, initial: '0'),
                      Field(
                        'Cost per opening unit',
                        numeric: true,
                        initial: '0',
                      ),
                      Field('Low-stock threshold', numeric: true, initial: '0'),
                    ],
            save:
                (v) =>
                    service
                        ? store.addService(business, v[0], parseMoney(v[1]))
                        : StockLedger(store, business).createProduct(
                          name: v[0],
                          price: parseMoney(v[1]),
                          sku: v[2],
                          count: int.tryParse(v[3]) ?? -1,
                          cost: parseMoney(v[4]),
                          reorder: int.tryParse(v[5]) ?? -1,
                        ),
          ),
    ),
  );
  return saved == true;
}
