import 'dart:convert';
import '../../data/store.dart';

/// Held orders share the encrypted draft table and its backup lifecycle.
/// They never reserve stock, allocate a payment or enter the posted ledger.
class HeldOrders {
  final Store store;
  final String business;
  HeldOrders(this.store, this.business);

  Future<List<DbRow>> list() => store.db.query(
    'draft',
    where: "business=? AND kind GLOB 'held:*'",
    whereArgs: [business],
    orderBy: 'updated DESC',
  );

  Future<void> hold(bool sale, Map<String, Object?> draft, String name) async {
    final kind = sale ? 'sale' : 'purchase';
    final id = draft['id'];
    if (id is! String ||
        id.isEmpty ||
        name.trim().isEmpty ||
        (draft['items'] as List).isEmpty) {
      throw StateError('Enter a label and add at least one item.');
    }
    await store.db.transaction((tx) async {
      final current = await tx.query(
        'draft',
        where: 'business=? AND kind=?',
        whereArgs: [business, kind],
      );
      if (current.isNotEmpty &&
          jsonDecode(current.single['payload'] as String)['id'] != id) {
        throw StateError('The active draft has changed. Reopen it first.');
      }
      await tx.insert('draft', {
        'business': business,
        'kind': 'held:$kind:$id',
        'updated': Store.now(),
        'payload': jsonEncode({...draft, 'label': name.trim()}),
      });
      await tx.delete(
        'draft',
        where: 'business=? AND kind=?',
        whereArgs: [business, kind],
      );
    });
  }

  Future<bool> resume(String key) => store.db.transaction((tx) async {
    final parts = key.split(':');
    if (parts.length != 3 ||
        parts.first != 'held' ||
        !['sale', 'purchase'].contains(parts[1])) {
      throw StateError('Invalid order.');
    }
    final kind = parts[1];
    if ((await tx.query(
      'draft',
      where: 'business=? AND kind=?',
      whereArgs: [business, kind],
    )).isNotEmpty) {
      throw StateError(
        'Finish, hold or discard the current $kind draft first.',
      );
    }
    final count = await tx.update(
      'draft',
      {'kind': kind, 'updated': Store.now()},
      where: 'business=? AND kind=?',
      whereArgs: [business, key],
    );
    if (count != 1) throw StateError('This order is no longer on hold.');
    return kind == 'sale';
  });
}
