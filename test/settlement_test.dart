import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/domain/money.dart';

void main(){
  sqfliteFfiInit();
  test('explicit and FIFO payment allocations reconcile and roll back invalid requests',()async{
    final s=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    try{
      await s.createBusiness('Shop','PKR');final b=(await s.businesses()).single['id'] as String;
      await s.addProduct(b,'Item','I',100,0);final p=(await s.products(b)).single['id'] as String;
      await s.addParty(b,'Customer','','customer');final party=(await s.parties(b)).single['id'] as String;
      await s.postInvoice(business:b,document:'stock',sale:false,lines:[InvoiceLine(p,10,50)],paid:500);
      await s.postInvoice(business:b,document:'first',sale:true,party:party,lines:[InvoiceLine(p,2,100)],paid:0);
      await s.postInvoice(business:b,document:'second',sale:true,party:party,lines:[InvoiceLine(p,3,100)],paid:0);
      await s.postMoney(business:b,document:'pay1',kind:'receipt',party:party,amount:150,note:'',allocations:{'second':150});
      expect((await s.outstanding(b,party,true)).map((r)=>r['outstanding']).toList(),[200,150]);
      await expectLater(s.postMoney(business:b,document:'bad',kind:'receipt',party:party,amount:200,note:'',allocations:{'second':200}),throwsStateError);
      expect((await s.documents(b)).any((d)=>d['id']=='bad'),isFalse);
      await s.postMoney(business:b,document:'pay2',kind:'receipt',party:party,amount:250,note:'');
      expect((await s.outstanding(b,party,true)).single['outstanding'],100);
      expect((await s.balances(b))['Receivables'],100);
      expect((await s.allocations(b,'pay2')).length,2);
    }finally{await s.db.close();}
  });
}
