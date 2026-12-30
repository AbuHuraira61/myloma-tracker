import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:bizentra/data/store.dart';

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('SQLCipher protects the database and reopens only with its password',(tester)async{
    final path=p.join(await cipher.getDatabasesPath(),'test-${Store.id()}.sqlite');
    Store? active;
    const password='integration-test-password-2026';
    try{
      active=await Store.openProtected(path,password);
      await active.createBusiness('Encryption fixture','PKR');
      await active.db.close();active=null;
      final bytes=await File(path).openRead(0,16).fold<List<int>>([], (a,b)=>a..addAll(b));
      expect(bytes.length,16);
      expect(bytes, isNot(utf8.encode('SQLite format 3\u0000')));
      await expectLater(Store.openProtected(path,'incorrect-integration-password'),throwsA(anything));
      active=await Store.openProtected(path,password);
      expect((await active.businesses()).single['name'],'Encryption fixture');
    }finally{
      await active?.db.close();
      await cipher.deleteDatabase(path);
    }
  });
}
