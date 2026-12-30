import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/main.dart';

void main(){
  testWidgets('product picker filters by SKU and product name',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:ProductPicker(currency:'PKR',products:[
      {'id':'1','name':'Rice','sku':'ABC','price':100,'stock':5},
      {'id':'2','name':'Sugar','sku':'XYZ','price':200,'stock':7}
    ]))));
    expect(find.text('Rice'),findsOneWidget);
    expect(find.text('Sugar'),findsOneWidget);
    await tester.enterText(find.byType(TextField),'xyz');
    await tester.pump();
    expect(find.text('Rice'),findsNothing);
    expect(find.text('Sugar'),findsOneWidget);
  });
}
