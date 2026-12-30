import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/data/backup.dart';
import 'package:bizentra/domain/money.dart';

void main(){
  sqfliteFfiInit();
  test('snapshot restore preserves journal and stock; rejects overwrite',()async{
    final a=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    final b=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    try{
      await a.createBusiness('Test','PKR');
      final id=(await a.businesses()).single['id'] as String;
      await a.addProduct(id,'Rice','R',500,0);
      final p=(await a.products(id)).single['id'] as String;
      await a.postInvoice(business:id,document:'purchase',sale:false,lines:[InvoiceLine(p,5,100)],paid:500);
      final snapshot=await BackupService(a).snapshot();
      await BackupService(b).restore(Map<String,dynamic>.from(snapshot));
      expect(await b.balances(id),await a.balances(id));
      expect(await b.products(id),await a.products(id));
      await expectLater(BackupService(b).restore(Map<String,dynamic>.from(snapshot)),throwsStateError);
    }finally{await a.db.close();await b.db.close();}
  });
  test('encrypted round trip rejects altered bytes and wrong password',()async{
    const password='strong-test-passphrase';
    final encrypted=await BackupCodec.seal({'schema':2,'test':'private'},password);
    expect((await BackupCodec.open(encrypted,password))['test'],'private');
    await expectLater(BackupCodec.open(encrypted,'incorrect-password'),throwsFormatException);
    final altered=Uint8List.fromList(encrypted)..[0]=0;
    await expectLater(BackupCodec.open(altered,password),throwsFormatException);
  },timeout:const Timeout(Duration(minutes:3)));
  test('invalid backup rolls back restore',()async{
    final a=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    final b=await Store.open(path:inMemoryDatabasePath,factory:databaseFactoryFfi);
    try{
      await a.createBusiness('Test','PKR');
      final id=(await a.businesses()).single['id'] as String;
      await a.postMoney(business:id,document:'expense',kind:'expense',amount:100,note:'');
      final snapshot=Map<String,dynamic>.from(await BackupService(a).snapshot());
      final tables=Map<String,dynamic>.from(snapshot['tables'] as Map);
      tables['journal']=[];snapshot['tables']=tables;
      await expectLater(BackupService(b).restore(snapshot),throwsFormatException);
      expect(await b.businesses(),isEmpty);
    }finally{await a.db.close();await b.db.close();}
  });
}
