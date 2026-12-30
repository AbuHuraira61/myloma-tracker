import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';

void main(){
  sqfliteFfiInit();
  late Store store;
  late String b,p,party;
  setUp(()async{
    store=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    await store.createBusiness('Test','PKR');b=(await store.businesses()).single['id'] as String;
    await store.addProduct(b,'Rice','R1',500,1);p=(await store.products(b)).single['id'] as String;
    await store.addParty(b,'Test party','','both');party=(await store.parties(b)).single['id'] as String;
  });
  tearDown(()async=>store.db.close());
  test('purchase, sale, credit receipt, exact stock and balanced journals',()async{
    await store.postInvoice(business:b,document:'purchase',sale:false,lines:[InvoiceLine(p,10,200)],paid:2000);
    await store.postInvoice(business:b,document:'sale',sale:true,party:party,lines:[InvoiceLine(p,3,500)],paid:500);
    await store.postMoney(business:b,document:'receipt',kind:'receipt',amount:1000,party:party,note:'');
    final product=(await store.products(b)).single;
    expect(product['stock'],7);expect(product['stock_value'],1400);
    final ledger=await store.balances(b);
    expect(ledger['Receivables'],0);expect(ledger['Cost of sales'],600);
    expect(ledger.values.fold<int>(0,(a,b)=>a+b),0);
  });
  test('insufficient stock rolls back all records',()async{
    await expectLater(store.postInvoice(business:b,document:'bad',sale:true,lines:[InvoiceLine(p,1,100)],paid:100),throwsStateError);
    expect(await store.documents(b),isEmpty);expect(await store.balances(b),isEmpty);
  });
  test('duplicate document cannot double stock',()async{
    Future<void> post()=>store.postInvoice(business:b,document:'same',sale:false,lines:[InvoiceLine(p,2,100)],paid:200);
    await post();await expectLater(post(),throwsA(anything));
    expect((await store.products(b)).single['stock'],2);
  });
  test('cross-business product rejected',()async{
    await store.createBusiness('Other','USD');
    final other=(await store.businesses()).firstWhere((r)=>r['id']!=b)['id'] as String;
    await expectLater(store.postInvoice(business:other,document:'cross',sale:false,lines:[InvoiceLine(p,1,100)],paid:100),throwsStateError);
    expect(await store.documents(other),isEmpty);
  });
}
