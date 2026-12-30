import '../../data/store.dart';
import '../../domain/money.dart';

class CounterCart {
  final _products = <String, DbRow>{};
  final _quantities = <String, int>{};

  int quantity(DbRow product) => _quantities[product['id']] ?? 0;
  Iterable<DbRow> get products => _products.values;
  int get units => _quantities.values.fold(0, (a, b) => a + b);
  int get total => lines.fold(0, (a, line) => a + line.total);

  List<InvoiceLine> get lines => [
    for (final p in products)
      InvoiceLine(p['id'] as String, quantity(p), p['price'] as int),
  ];

  void setUnits(DbRow product, int n) {
    final id = product['id'] as String;
    if (n <= 0) {
      _products.remove(id);
      _quantities.remove(id);
      return;
    }
    if (product['service'] != 1 && n > (product['stock'] as int))
      throw StateError('No more units in stock.');
    if (!_products.containsKey(id) && _products.length >= 100)
      throw StateError('Maximum 100 products per sale.');
    final price = product['price'] as int;
    if (price <= 0) throw StateError('Set a selling price in Stock first.');
    final next = InvoiceLine(id, n, price).total;
    if (total - quantity(product) * price + next > 99999999999) {
      throw StateError('This total is too large for cash checkout.');
    }
    _products[id] = product;
    _quantities[id] = n;
  }
}
