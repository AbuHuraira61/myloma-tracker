import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';
import 'package:bizentra/features/pos/cart.dart';
import 'package:bizentra/features/pos/pos_page.dart';

const tea = {'id': 't', 'name': 'Tea', 'sku': 'T01', 'price': 175, 'stock': 2};
const fee = {
  'id': 'f',
  'name': 'Delivery',
  'sku': 'D01',
  'price': 250,
  'stock': 0,
  'service': 1,
};

class CounterStore implements Store {
  int calls = 0;
  @override
  Future<List<DbRow>> products(String business) async => [tea, fee];
  @override
  Future<void> postInvoice({
    required String business,
    required String document,
    required bool sale,
    String? party,
    required List<InvoiceLine> lines,
    required int paid,
    String note = '',
    int discount = 0,
    int taxBasisPoints = 0,
    bool clearDraft = true,
  }) async {
    calls++;
    expect(clearDraft, isFalse);
    expect(business, 'b');
    expect(sale, isTrue);
    expect(lines.single.quantity, 2);
    expect(paid, 350);
    expect(note, contains('Change 1.50'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('stock cannot be oversold but services require no stock', () {
    final cart = CounterCart();
    cart.setUnits(tea, 2);
    expect(() => cart.setUnits(tea, 3), throwsStateError);
    cart.setUnits(fee, 4);
    expect(cart.total, 1350);
    cart.setUnits(tea, 0);
    expect(cart.units, 4);
  });
  testWidgets(
    'phone checkout handles exact SKU repeats, short payment and change',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = CounterStore();
      await t.pumpWidget(MaterialApp(home: POSPage(store, 'b', 'PKR')));
      await t.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await t.enterText(find.byType(TextField), 'T01');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Review cart · 2 · PKR 3.50'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '3');
      await t.pump();
      expect(find.text('Short by PKR 0.50'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextField), '5');
      await t.pumpAndSettle();
      expect(find.text('Change · PKR 1.50'), findsOneWidget);
      await t.tap(find.text('Confirm cash · PKR 3.50'));
      await t.pumpAndSettle();
      expect(store.calls, 1);
      expect(find.text('Sale complete'), findsOneWidget);
      await t.tap(find.text('Next sale'));
      await t.pumpAndSettle();
      expect(find.text('Cart is empty'), findsOneWidget);
    },
  );
  testWidgets('tablet catalog and editable cart share one screen', (t) async {
    await t.pumpWidget(MaterialApp(home: POSPage(CounterStore(), 'b', 'PKR')));
    await t.pumpAndSettle();
    await t.tap(find.text('Delivery'));
    await t.pumpAndSettle();
    expect(find.text('Confirm cash · PKR 2.50'), findsOneWidget);
    await t.tap(find.byTooltip('Increase'));
    await t.pumpAndSettle();
    expect(find.text('Confirm cash · PKR 5.00'), findsOneWidget);
  });
}
