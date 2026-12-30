import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'store.dart';
import 'backup.dart';

class LocalDatabase {
  static Future<String> _path(String name)async=>p.join(await cipher.getDatabasesPath(),name);
  static Future<String> _secure() => _path('bizentra.secure.sqlite');
  static Future<String> _legacy() => _path('bizentra.sqlite');
  static Future<bool> hasSecure()async=>File(await _secure()).exists();
  static Future<bool> hasLegacy()async=>File(await _legacy()).exists();

  /// Password is supplied by the local operator; it is never persisted by this app.
  static Future<Store> unlock(String password,{required bool setup})async{
    if(password.runes.length<12||password.runes.length>128)throw const FormatException('Use a local password of 12–128 characters.');
    final target=await _secure();
    final exists=await File(target).exists();
    if(exists&&setup)throw StateError('An encrypted database already exists. Unlock it instead.');
    if(!exists&&!setup)throw StateError('Encrypted database not found. Restore a backup or create one.');
    if(exists)return Store.openProtected(target,password);
    final temporary=target+'.new-'+Store.id();
    Store? source,destination;
    try{
      destination=await Store.openProtected(temporary,password);
      final legacy=await _legacy();
      if(await File(legacy).exists()){
        source=await Store.openProtected(legacy,null);
        await BackupService(destination).restore(Map<String,dynamic>.from(await BackupService(source).snapshot()));
        await source.db.close();source=null;
      }
      final integrity=await destination.db.rawQuery('PRAGMA integrity_check');
      if(integrity.isEmpty||integrity.first.values.first!='ok')throw StateError('The new database failed its integrity check.');
      await destination.db.close();destination=null;
      if(await File(target).exists())throw StateError('A database already exists.');
      await File(temporary).rename(target);
      return Store.openProtected(target,password);
    }catch(_){
      await source?.db.close();await destination?.db.close();
      if(await File(temporary).exists())await cipher.deleteDatabase(temporary);
      rethrow;
    }
  }
  /// Only called after the operator explicitly approves deletion of the old copy.
  static Future<void> removeLegacy()async{
    if(!await hasSecure())throw StateError('No encrypted database exists.');
    await cipher.deleteDatabase(await _legacy());
  }
}
