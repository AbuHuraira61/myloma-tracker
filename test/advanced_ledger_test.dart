import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';

void main(){
  sqfliteFfiInit();
  late Store store;
  late String b,p;
  setUp(()async{
    store=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    await store.createBusiness('Test','PKR');
    b=(await store.businesses()).single['id'] as String;
    await store.addProduct(b,'Item','A',500,1);
    p=(await store.products(b)).single['id'] as String;
    await store.postInvoice(business:b,document:'purchase',sale:false,lines:[InvoiceLine(p,10,200)],paid:2000);
  });
  tearDown(()async=>store.db.close());
  test('discount, tax, exact rounding and balanced reversal',()async{
    expect(InvoiceTotals(101,0,5000).tax,51);
    expect(()=>InvoiceTotals(100,100,0),throwsStateError);
    await store.postInvoice(business:b,document:'sale',sale:true,lines:[InvoiceLine(p,2,500)],paid:990,discount:100,taxBasisPoints:1000);
    var ledger=await store.balances(b);
    expect(ledger['Sales'],-900);expect(ledger['Output tax'],-90);
    expect(ledger.values.fold<int>(0,(a,b)=>a+b),0);
    expect((await store.products(b)).single['stock'],8);
    await store.reverseCash(business:b,original:'sale',replacement:'reverse',reason:'Returned');
    expect((await store.products(b)).single['stock'],10);
    ledger=await store.balances(b);
    expect(ledger['Sales'],0);expect(ledger['Output tax'],0);expect(ledger['Cost of sales'],0);
    expect(ledger.values.fold<int>(0,(a,b)=>a+b),0);
    await expectLater(store.reverseCash(business:b,original:'sale',replacement:'again',reason:'Duplicate'),throwsStateError);
    expect((await store.db.query('outbox')).length,3);
  });
  test('draft persistence and successful post clear',()async{
    await store.saveDraft(b,true,{'id':'draft','items':[]});
    expect((await store.loadDraft(b,true))!['id'],'draft');
    await store.postInvoice(business:b,document:'draft',sale:true,lines:[InvoiceLine(p,1,500)],paid:500);
    expect(await store.loadDraft(b,true),isNull);
  });
  test('ledger cannot be updated directly',()async{
    await expectLater(store.db.update('journal',{'debit':100}),throwsA(anything));
  });
  test('version one database migrates and backfills outbox',()async{
    final file=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,options:OpenDatabaseOptions(version:1,singleInstance:false,onCreate:(d,_) async{for(final statement in Store.schema){await d.execute(statement);}}));
    await file.insert('business',{'id':'b','name':'Old','currency':'PKR'});
    await file.insert('document',{'id':'d','business':'b','kind':'expense','total':100,'paid':100,'note':'','created':'2026-01-01'});
    await file.transaction((tx)=>Store.migrateV2(tx));
    expect((await file.query('document')).single['tax'],0);
    expect((await file.query('outbox')).single['document'],'d');
    await file.close();
  });
}
