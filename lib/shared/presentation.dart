import 'package:flutter/material.dart';
import 'package:bizentra/data/store.dart';

String value(DbRow row, String key) => row[key]?.toString() ?? '';
int number(DbRow row, String key) => row[key] as int? ?? 0;
String kindName(String kind) => switch (kind) {
  'sale' => 'Sale',
  'purchase' => 'Purchase',
  'expense' => 'Expense',
  'receipt' => 'Customer receipt',
  'payment' => 'Supplier payment',
  _ => kind,
};
void showError(BuildContext context, Object error) {
  final message =
      error is StateError
          ? error.message.toString()
          : error is FormatException
          ? error.message
          : 'Could not save or load the record. Check the inputs and retry.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
