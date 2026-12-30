import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/main.dart';

void main(){
  testWidgets('entry form validates required fields and saves entered values',(tester) async{
    List<String>? saved;
    await tester.pumpWidget(MaterialApp(home:EntryForm(title:'Add product',
      fields:const [Field('Name')],save:(values) async{saved=values;})));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Required'),findsOneWidget);
    expect(saved,isNull);
    await tester.enterText(find.byType(TextFormField),'Rice');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved,['Rice']);
  });
}
