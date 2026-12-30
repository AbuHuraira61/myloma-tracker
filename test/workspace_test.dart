import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/main.dart';
import 'package:bizentra/data/store.dart';

class Fixture implements Store {
  Map<String, Object?>? saved;
  @override
  Future<List<DbRow>> businesses() async => [
    {'id': 'b', 'name': 'Counter', 'currency': 'PKR'},
  ];
  @override
  Future<List<DbRow>> products(String business) async => [
    {
      'id': 'a',
      'name': 'Tea',
      'sku': 'TEA',
      'price': 175,
      'stock': 4,
      'stock_value': 400,
      'reorder': 1,
    },
  ];
  @override
  Future<List<DbRow>> parties(String business) async => [];
  @override
  Future<List<DbRow>> documents(
    String business, {
    int limit = 100,
    int offset = 0,
    String search = '',
    bool unpaid = false,
  }) async => [];
  @override
  Future<Map<String, int>> balances(String business, {String? party}) async =>
      {};
  @override
  Future<Map<String, dynamic>?> loadDraft(String business, bool sale) async =>
      null;
  @override
  Future<void> saveDraft(
    String business,
    bool sale,
    Map<String, Object?> payload,
  ) async {
    saved = payload;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('compact workspace can navigate to stock, trading and reports', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Workspace(store: Fixture(), lock: () {}, toggleTheme: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Business overview'), findsOneWidget);
    for (final pair in [
      ('Stock', 'Count and adjust stock'),
      ('Trading', 'Held orders'),
      ('Reports', 'Reports by date'),
    ]) {
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is NavigationDestination && w.label == pair.$1,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(pair.$2), findsOneWidget);
    }
  });
  testWidgets('exact SKU entry merges repeated scans and saves quantity', (
    tester,
  ) async {
    final store = Fixture();
    await tester.pumpWidget(
      MaterialApp(
        home: InvoicePage(
          store: store,
          business: 'b',
          currency: 'PKR',
          sale: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      final field = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == 'Scan or enter exact SKU',
      );
      await tester.enterText(field, 'TEA');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 450));
    }
    expect(find.text('Total: PKR 3.50'), findsOneWidget);
    expect((store.saved!['items'] as List).single['qty'], '2');
  });
}
