import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'store.dart';

/// Versioned authenticated backup envelope. Never writes plaintext to disk.
class BackupCodec {
  static const maxBytes = 32 * 1024 * 1024;
  static const _magic = 'bizentra-backup-v1';
  static final _cipher = AesGcm.with256bits();
  static final _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  );
  static List<int> _random(int n) {
    final r = Random.secure();
    return List.generate(n, (_) => r.nextInt(256));
  }

  static Future<Uint8List> seal(
    Map<String, Object?> snapshot,
    String password,
  ) async {
    if (password.runes.length < 12 || password.runes.length > 256)
      throw const FormatException(
        'Use a backup password of 12–256 characters.',
      );
    final clear = utf8.encode(jsonEncode(snapshot));
    if (clear.length > maxBytes - 4096)
      throw StateError('Backup exceeds the supported size.');
    final salt = _random(16);
    final key = await _kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final box = await _cipher.encrypt(
      clear,
      secretKey: key,
      nonce: _cipher.newNonce(),
      aad: utf8.encode(_magic),
    );
    final envelope = {
      'format': _magic,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'mac': base64Encode(box.mac.bytes),
      'data': base64Encode(box.cipherText),
    };
    final result = Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
    if (result.length > maxBytes)
      throw StateError('Backup exceeds the supported size.');
    return result;
  }

  static Future<Map<String, dynamic>> open(
    Uint8List bytes,
    String password,
  ) async {
    if (bytes.length > maxBytes ||
        password.runes.length < 12 ||
        password.runes.length > 256)
      throw const FormatException('Unsupported backup or password.');
    try {
      final envelope = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (envelope['format'] != _magic)
        throw const FormatException('Unsupported backup format.');
      final salt = base64Decode(envelope['salt'] as String);
      final nonce = base64Decode(envelope['nonce'] as String);
      final mac = base64Decode(envelope['mac'] as String);
      if (salt.length != 16 || nonce.length != 12 || mac.length != 16)
        throw const FormatException('Invalid envelope.');
      final key = await _kdf.deriveKeyFromPassword(
        password: password,
        nonce: salt,
      );
      final clear = await _cipher.decrypt(
        SecretBox(
          base64Decode(envelope['data'] as String),
          nonce: nonce,
          mac: Mac(mac),
        ),
        secretKey: key,
        aad: utf8.encode(_magic),
      );
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(clear)) as Map);
    } catch (_) {
      throw const FormatException(
        'Wrong password, damaged file or unsupported backup.',
      );
    }
  }
}

class BackupService {
  final Store store;
  BackupService(this.store);
  static const tables = [
    'business',
    'product',
    'party',
    'document',
    'line',
    'movement',
    'journal',
    'audit',
    'draft',
    'reversal',
    'outbox',
    'allocation',
    'service',
    'workspace',
  ];
  Future<Map<String, Object?>> snapshot() => store.db.transaction((tx) async {
    final data = <String, Object?>{};
    for (final table in tables) {
      final rows = await tx.query(table, limit: 100001);
      if (rows.length > 100000)
        throw StateError('This database exceeds the supported backup size.');
      data[table] = rows;
    }
    return {'schema': 4, 'created': Store.now(), 'tables': data};
  });

  /// No merge or overwrite. All writes and checks succeed together or roll back.
  Future<void> restore(Map<String, dynamic> snapshot) async {
    if (![2, 3, 4].contains(snapshot['schema']) || snapshot['tables'] is! Map)
      throw const FormatException('Unsupported database schema.');
    final data = Map<String, dynamic>.from(snapshot['tables'] as Map);
    final legacy = snapshot['schema'] == 2;
    final inputTables =
        tables
            .where(
              (t) =>
                  (!legacy || t != 'allocation') &&
                  (snapshot['schema'] == 4 ||
                      !['service', 'workspace'].contains(t)),
            )
            .toList();
    if (data.length != inputTables.length ||
        !inputTables.every(data.containsKey))
      throw const FormatException('Incomplete backup.');
    await store.db.transaction((tx) async {
      for (final table in tables) {
        if ((await tx.rawQuery(
              'SELECT COUNT(*) AS n FROM $table',
            )).single['n'] !=
            0)
          throw StateError('Restore is only allowed on an empty installation.');
      }
      for (final table in inputTables) {
        final rows = data[table];
        if (rows is! List || rows.length > 100000)
          throw const FormatException('Invalid backup table.');
        final columns =
            (await tx.rawQuery(
              'PRAGMA table_info($table)',
            )).map((r) => r['name'] as String).toSet();
        for (final row in rows) {
          if (row is! Map) throw const FormatException('Invalid backup row.');
          final values = Map<String, Object?>.from(row);
          if (values.length != columns.length ||
              !columns.every(values.containsKey) ||
              values.values.any((v) => v != null && v is! int && v is! String))
            throw const FormatException('Invalid backup columns.');
          await tx.insert(table, values);
        }
      }
      if ((await tx.rawQuery(
        "SELECT s.product FROM service s JOIN movement m ON m.product=s.product LIMIT 1",
      )).isNotEmpty)
        throw const FormatException('Services cannot have stock movements.');
      if (legacy) await Store.backfillAllocations(tx);
      final allocationMismatch = await tx.rawQuery(
        "SELECT a.payment FROM allocation a JOIN document p ON p.id=a.payment JOIN document i ON i.id=a.invoice WHERE p.business<>i.business OR p.party IS NULL OR p.party<>i.party OR NOT ((p.kind='receipt' AND i.kind='sale') OR (p.kind='payment' AND i.kind='purchase')) LIMIT 1",
      );
      if (allocationMismatch.isNotEmpty)
        throw const FormatException('Invalid payment allocation.');
      final overallocated = await tx.rawQuery(
        'SELECT d.id FROM document d JOIN allocation a ON a.invoice=d.id GROUP BY d.id HAVING SUM(a.amount)>d.total-d.paid LIMIT 1',
      );
      final unsettled = await tx.rawQuery(
        "SELECT d.id FROM document d LEFT JOIN allocation a ON a.payment=d.id WHERE d.kind IN ('receipt','payment') GROUP BY d.id HAVING COALESCE(SUM(a.amount),0)<>d.total LIMIT 1",
      );
      if (overallocated.isNotEmpty || unsettled.isNotEmpty)
        throw const FormatException('Payment allocation totals are invalid.');
      if ((await tx.rawQuery('PRAGMA foreign_key_check')).isNotEmpty)
        throw const FormatException('Backup contains broken references.');
      final unbalanced = await tx.rawQuery(
        'SELECT d.id FROM document d LEFT JOIN journal j ON j.document=d.id GROUP BY d.id HAVING COUNT(j.id)<2 OR COALESCE(SUM(j.debit-j.credit),0)<>0 LIMIT 1',
      );
      if (unbalanced.isNotEmpty)
        throw const FormatException(
          'Backup contains unbalanced accounting entries.',
        );
      for (final table in ['line', 'movement']) {
        final bad = await tx.rawQuery(
          'SELECT t.id FROM $table t JOIN product p ON p.id=t.product JOIN document d ON d.id=t.document WHERE p.business<>d.business LIMIT 1',
        );
        if (bad.isNotEmpty)
          throw const FormatException(
            'Backup contains cross-business stock references.',
          );
      }
      final invalidStock = await tx.rawQuery(
        'SELECT product FROM movement GROUP BY product HAVING SUM(quantity)<0 OR SUM(value)<0 OR (SUM(quantity)=0 AND SUM(value)<>0) LIMIT 1',
      );
      if (invalidStock.isNotEmpty)
        throw const FormatException('Backup contains invalid stock.');
      final mismatch = await tx.rawQuery('''
        WITH stock AS (SELECT document,SUM(value) AS cost FROM movement GROUP BY document),
        ledger AS (SELECT document,SUM(debit-credit) AS cost FROM journal WHERE account='Inventory' GROUP BY document)
        SELECT d.id FROM document d LEFT JOIN stock s ON s.document=d.id LEFT JOIN ledger l ON l.document=d.id
        WHERE COALESCE(s.cost,0)<>COALESCE(l.cost,0) LIMIT 1
      ''');
      if (mismatch.isNotEmpty)
        throw const FormatException(
          'Stock values disagree with the inventory ledger.',
        );
      final missingAudit = await tx.rawQuery('''
        SELECT d.id FROM document d LEFT JOIN audit a ON a.document=d.id
        WHERE a.id IS NULL LIMIT 1
      ''');
      if (missingAudit.isNotEmpty)
        throw const FormatException('Backup is missing posting audit records.');
      final missing = await tx.rawQuery(
        'SELECT d.id FROM document d LEFT JOIN outbox o ON o.document=d.id WHERE o.id IS NULL OR o.business<>d.business LIMIT 1',
      );
      if (missing.isNotEmpty)
        throw const FormatException(
          'Backup contains incomplete posting records.',
        );
      final auditMismatch = await tx.rawQuery(
        'SELECT a.id FROM audit a JOIN document d ON d.id=a.document WHERE a.business<>d.business LIMIT 1',
      );
      if (auditMismatch.isNotEmpty)
        throw const FormatException('Backup contains invalid audit records.');
      final reversalMismatch = await tx.rawQuery(
        'SELECT r.original FROM reversal r JOIN document a ON a.id=r.original JOIN document b ON b.id=r.replacement WHERE a.business<>b.business OR a.id=b.id OR a.kind<>b.kind OR a.total<>b.total OR a.paid<>b.paid OR a.tax<>b.tax OR a.discount<>b.discount LIMIT 1',
      );
      if (reversalMismatch.isNotEmpty)
        throw const FormatException('Backup contains invalid reversals.');
    });
  }
}
