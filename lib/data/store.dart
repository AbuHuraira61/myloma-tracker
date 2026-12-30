import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../domain/money.dart';

typedef DbRow = Map<String, Object?>;

class Store {
  final Database db;
  Store(this.db);
  static const _uuid = Uuid();
  static String id() => _uuid.v4();
  static String now() => DateTime.now().toUtc().toIso8601String();

  static Future<Store> open({String? path, DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final database = await f.openDatabase(
      path ?? p.join(await f.getDatabasesPath(), 'bizentra.sqlite'),
      options: OpenDatabaseOptions(
        version: 4,
        singleInstance: path != inMemoryDatabasePath,
        onConfigure: (d) async {
          await d.execute('PRAGMA foreign_keys=ON');
        },
        onCreate: (d, _) async {
          for (final statement in schema) {
            await d.execute(statement);
          }
          await migrateV2(d);
          await migrateV3(d);
          await migrateV4(d);
        },
        onUpgrade: (d, old, _) async {
          if (old < 2) await migrateV2(d);
          if (old < 3) await migrateV3(d);
          if (old < 4) await migrateV4(d);
        },
      ),
    );
    return Store(database);
  }

  /// The mobile application uses this encrypted native database path.
  /// Store.open(factory: ...) is reserved for FFI tests and legacy migrations.
  static Future<Store> openProtected(String path, String? password) async {
    final database = await openDatabase(
      path,
      password: password,
      version: 4,
      singleInstance: false,
      onConfigure: (d) async {
        await d.execute('PRAGMA foreign_keys=ON');
      },
      onCreate: (d, _) async {
        for (final statement in schema) {
          await d.execute(statement);
        }
        await migrateV2(d);
        await migrateV3(d);
        await migrateV4(d);
      },
      onUpgrade: (d, old, _) async {
        if (old < 2) await migrateV2(d);
        if (old < 3) await migrateV3(d);
        if (old < 4) await migrateV4(d);
      },
    );
    try {
      if (password != null) {
        final version = await database.rawQuery('PRAGMA cipher_version');
        if (version.isEmpty || version.first.values.first.toString().isEmpty)
          throw StateError('SQLCipher is not available.');
      }
      await database.rawQuery('SELECT name FROM sqlite_master LIMIT 1');
      return Store(database);
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  static Future<void> migrateV4(DatabaseExecutor d) async {
    await d.execute(
      'CREATE TABLE service(product TEXT PRIMARY KEY NOT NULL REFERENCES product(id))',
    );
    await d.execute(
      "CREATE TABLE workspace(business TEXT PRIMARY KEY NOT NULL REFERENCES business(id), mode TEXT NOT NULL CHECK(mode IN ('Retail','Wholesale','Services','Management')))",
    );
    await d.execute('CREATE INDEX movement_document ON movement(document)');
    await d.execute('CREATE INDEX audit_document ON audit(document)');
  }

  static const schema = [
    'CREATE TABLE business(id TEXT PRIMARY KEY, name TEXT NOT NULL, currency TEXT NOT NULL)',
    'CREATE TABLE product(id TEXT PRIMARY KEY, business TEXT NOT NULL REFERENCES business(id), name TEXT NOT NULL, sku TEXT NOT NULL, price INTEGER NOT NULL CHECK(price>=0), reorder INTEGER NOT NULL CHECK(reorder>=0), UNIQUE(business,sku), UNIQUE(business,id))',
    'CREATE TABLE party(id TEXT PRIMARY KEY, business TEXT NOT NULL REFERENCES business(id), name TEXT NOT NULL, phone TEXT NOT NULL, role TEXT NOT NULL CHECK(role IN (\'customer\',\'supplier\',\'both\')), UNIQUE(business,id))',
    'CREATE TABLE document(id TEXT PRIMARY KEY, business TEXT NOT NULL REFERENCES business(id), kind TEXT NOT NULL CHECK(kind IN (\'sale\',\'purchase\',\'expense\',\'receipt\',\'payment\')), party TEXT, total INTEGER NOT NULL CHECK(total>0), paid INTEGER NOT NULL CHECK(paid>=0 AND paid<=total), note TEXT NOT NULL, created TEXT NOT NULL, FOREIGN KEY(business,party) REFERENCES party(business,id))',
    'CREATE TABLE line(id TEXT PRIMARY KEY, document TEXT NOT NULL REFERENCES document(id), product TEXT NOT NULL REFERENCES product(id), name TEXT NOT NULL, quantity INTEGER NOT NULL CHECK(quantity>0), price INTEGER NOT NULL CHECK(price>0))',
    'CREATE TABLE movement(id TEXT PRIMARY KEY, document TEXT NOT NULL REFERENCES document(id), product TEXT NOT NULL REFERENCES product(id), quantity INTEGER NOT NULL CHECK(quantity<>0), value INTEGER NOT NULL)',
    'CREATE TABLE journal(id TEXT PRIMARY KEY, document TEXT NOT NULL REFERENCES document(id), account TEXT NOT NULL, debit INTEGER NOT NULL CHECK(debit>=0), credit INTEGER NOT NULL CHECK(credit>=0), CHECK((debit>0 AND credit=0) OR (credit>0 AND debit=0)))',
    'CREATE TABLE audit(id TEXT PRIMARY KEY, business TEXT NOT NULL REFERENCES business(id), document TEXT NOT NULL REFERENCES document(id), created TEXT NOT NULL, action TEXT NOT NULL)',
    'CREATE INDEX document_business_date ON document(business,created)',
    'CREATE INDEX product_business_name ON product(business,name)',
    'CREATE INDEX party_business_name ON party(business,name)',
    'CREATE INDEX movement_product ON movement(product)',
    'CREATE INDEX journal_document ON journal(document)',
    'CREATE INDEX line_document ON line(document)',
    'CREATE TRIGGER document_no_update BEFORE UPDATE ON document BEGIN SELECT RAISE(ABORT,\'Posted document is immutable\'); END',
    'CREATE TRIGGER document_no_delete BEFORE DELETE ON document BEGIN SELECT RAISE(ABORT,\'Posted document is immutable\'); END',
  ];

  static Future<void> migrateV2(DatabaseExecutor d) async {
    await d.execute(
      'ALTER TABLE document ADD COLUMN discount INTEGER NOT NULL DEFAULT 0 CHECK(discount>=0)',
    );
    await d.execute(
      'ALTER TABLE document ADD COLUMN tax INTEGER NOT NULL DEFAULT 0 CHECK(tax>=0)',
    );
    await d.execute(
      'CREATE TABLE draft(business TEXT NOT NULL REFERENCES business(id), kind TEXT NOT NULL, payload TEXT NOT NULL, updated TEXT NOT NULL, PRIMARY KEY(business,kind))',
    );
    await d.execute(
      'CREATE TABLE reversal(original TEXT PRIMARY KEY REFERENCES document(id), replacement TEXT NOT NULL UNIQUE REFERENCES document(id), reason TEXT NOT NULL)',
    );
    await d.execute(
      'CREATE TABLE outbox(id TEXT PRIMARY KEY, business TEXT NOT NULL REFERENCES business(id), document TEXT NOT NULL UNIQUE REFERENCES document(id), version INTEGER NOT NULL, created TEXT NOT NULL)',
    );
    for (final table in ['line', 'movement', 'journal', 'audit', 'reversal']) {
      for (final operation in ['UPDATE', 'DELETE']) {
        await d.execute(
          "CREATE TRIGGER immutable_${table}_${operation} BEFORE $operation ON $table BEGIN SELECT RAISE(ABORT,'Posted ledger is immutable'); END",
        );
      }
    }
    await d.execute(
      'INSERT INTO outbox(id,business,document,version,created) SELECT id,business,id,1,created FROM document',
    );
  }

  static Future<void> migrateV3(DatabaseExecutor d) async {
    await d.execute(
      'CREATE TABLE allocation(payment TEXT NOT NULL REFERENCES document(id), invoice TEXT NOT NULL REFERENCES document(id), amount INTEGER NOT NULL CHECK(amount>0), PRIMARY KEY(payment,invoice), CHECK(payment<>invoice))',
    );
    await d.execute('CREATE INDEX allocation_invoice ON allocation(invoice)');
    for (final operation in ['UPDATE', 'DELETE']) {
      await d.execute(
        "CREATE TRIGGER immutable_allocation_$operation BEFORE $operation ON allocation BEGIN SELECT RAISE(ABORT,'Posted allocation is immutable'); END",
      );
    }
    await backfillAllocations(d);
  }

  static Future<void> backfillAllocations(DatabaseExecutor d) async {
    // Preserve legacy aggregate settlements using deterministic oldest-first allocation.
    final old = await d.query(
      'document',
      where: "kind IN ('receipt','payment')",
      orderBy: 'created,rowid',
    );
    for (final payment in old) {
      await _allocate(
        d,
        payment['business'] as String,
        payment['party'] as String,
        payment['id'] as String,
        payment['kind'] == 'receipt',
        payment['total'] as int,
        null,
      );
    }
  }

  static Future<List<DbRow>> _outstanding(
    DatabaseExecutor d,
    String business,
    String party,
    bool sale,
  ) => d.rawQuery(
    'SELECT d.*, d.total-d.paid-COALESCE(SUM(a.amount),0) AS outstanding FROM document d '
    'LEFT JOIN allocation a ON a.invoice=d.id WHERE d.business=? AND d.party=? AND d.kind=? '
    'GROUP BY d.id HAVING outstanding>0 ORDER BY d.created,d.rowid',
    [business, party, sale ? 'sale' : 'purchase'],
  );
  Future<List<DbRow>> outstanding(String business, String party, bool sale) =>
      _outstanding(db, business, party, sale);

  static Future<void> _allocate(
    DatabaseExecutor d,
    String business,
    String party,
    String payment,
    bool sale,
    int amount,
    Map<String, int>? requested,
  ) async {
    final open = await _outstanding(d, business, party, sale);
    final available = {
      for (final r in open) r['id'] as String: r['outstanding'] as int,
    };
    final allocations = <String, int>{};
    if (requested != null) {
      if (requested.isEmpty ||
          requested.values.any((a) => a <= 0) ||
          requested.values.fold<int>(0, (a, b) => a + b) != amount)
        throw StateError('Allocate the full payment to outstanding invoices.');
      for (final entry in requested.entries) {
        if (entry.value > (available[entry.key] ?? 0))
          throw StateError(
            'An allocation exceeds the outstanding amount or belongs to another party.',
          );
        allocations[entry.key] = entry.value;
      }
    } else {
      var remaining = amount;
      for (final entry in available.entries) {
        if (remaining == 0) break;
        final applied = remaining < entry.value ? remaining : entry.value;
        allocations[entry.key] = applied;
        remaining -= applied;
      }
      if (remaining != 0)
        throw StateError('Amount exceeds outstanding invoices.');
    }
    for (final entry in allocations.entries) {
      await d.insert('allocation', {
        'payment': payment,
        'invoice': entry.key,
        'amount': entry.value,
      });
    }
  }

  Future<List<DbRow>> allocations(
    String business,
    String document,
  ) => db.rawQuery(
    'SELECT a.*, p.created AS payment_date, i.created AS invoice_date FROM allocation a JOIN document p ON p.id=a.payment JOIN document i ON i.id=a.invoice WHERE p.business=? AND i.business=? AND (a.payment=? OR a.invoice=?) ORDER BY p.created',
    [business, business, document, document],
  );

  Future<void> saveDraft(
    String business,
    bool sale,
    Map<String, Object?> payload,
  ) async {
    await db.insert('draft', {
      'business': business,
      'kind': sale ? 'sale' : 'purchase',
      'payload': jsonEncode(payload),
      'updated': now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, dynamic>?> loadDraft(String business, bool sale) async {
    final r = await db.query(
      'draft',
      where: 'business=? AND kind=?',
      whereArgs: [business, sale ? 'sale' : 'purchase'],
    );
    return r.isEmpty
        ? null
        : Map<String, dynamic>.from(
          jsonDecode(r.single['payload'] as String) as Map,
        );
  }

  Future<void> discardDraft(String business, bool sale) async {
    await db.delete(
      'draft',
      where: 'business=? AND kind=?',
      whereArgs: [business, sale ? 'sale' : 'purchase'],
    );
  }

  Future<void> updateProduct(
    String business,
    String product,
    String name,
    String sku,
    int price,
    int reorder,
  ) async {
    if (name.trim().isEmpty || sku.trim().isEmpty || price < 0 || reorder < 0)
      throw StateError('Invalid product details.');
    if (await db.update(
          'product',
          {
            'name': name.trim(),
            'sku': sku.trim(),
            'price': price,
            'reorder': reorder,
          },
          where: 'business=? AND id=?',
          whereArgs: [business, product],
        ) !=
        1)
      throw StateError('Product not found.');
  }

  Future<void> updateParty(
    String business,
    String party,
    String name,
    String phone,
  ) async {
    if (name.trim().isEmpty) throw StateError('Enter a party name.');
    if (await db.update(
          'party',
          {'name': name.trim(), 'phone': phone.trim()},
          where: 'business=? AND id=?',
          whereArgs: [business, party],
        ) !=
        1)
      throw StateError('Party not found.');
  }

  Future<List<DbRow>> businesses() => db.rawQuery(
    "SELECT b.*,COALESCE(w.mode,'Retail') AS mode FROM business b LEFT JOIN workspace w ON w.business=b.id ORDER BY b.name",
  );
  Future<void> setMode(String business, String mode) async {
    await db.insert('workspace', {
      'business': business,
      'mode': mode,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> createBusiness(String name, String currency) async {
    await createWorkspace(name, currency, 'Retail');
  }

  Future<String> createWorkspace(
    String name,
    String currency,
    String mode,
  ) async {
    if (name.trim().isEmpty ||
        !['PKR', 'USD', 'EUR', 'GBP', 'INR', 'AED'].contains(currency)) {
      throw StateError('Enter a business name and currency.');
    }
    final key = id();
    await db.transaction((tx) async {
      await tx.insert('business', {
        'id': key,
        'name': name.trim(),
        'currency': currency,
      });
      await tx.insert('workspace', {'business': key, 'mode': mode});
    });
    return key;
  }

  Future<void> addService(String business, String name, int price) async {
    if (name.trim().isEmpty || price <= 0 || price > 99999999999)
      throw StateError('Enter a service name and positive rate.');
    final key = id();
    await db.transaction((tx) async {
      await tx.insert('product', {
        'id': key,
        'business': business,
        'name': name.trim(),
        'sku': 'SVC-' + key.substring(0, 8).toUpperCase(),
        'price': price,
        'reorder': 0,
      });
      await tx.insert('service', {'product': key});
    });
  }

  Future<void> addProduct(
    String business,
    String name,
    String sku,
    int price,
    int reorder,
  ) async {
    if (name.trim().isEmpty || sku.trim().isEmpty || price < 0 || reorder < 0) {
      throw StateError('Enter a valid name, SKU, price and reorder level.');
    }
    await db.insert('product', {
      'id': id(),
      'business': business,
      'name': name.trim(),
      'sku': sku.trim(),
      'price': price,
      'reorder': reorder,
    });
  }

  Future<void> addParty(
    String business,
    String name,
    String phone,
    String role,
  ) async {
    if (name.trim().isEmpty ||
        !['customer', 'supplier', 'both'].contains(role)) {
      throw StateError('Enter a valid party name and role.');
    }
    await db.insert('party', {
      'id': id(),
      'business': business,
      'name': name.trim(),
      'phone': phone.trim(),
      'role': role,
    });
  }

  Future<List<DbRow>> products(String business) => db.rawQuery(
    'SELECT p.*, EXISTS(SELECT 1 FROM service s WHERE s.product=p.id) AS service, COALESCE(SUM(m.quantity),0) AS stock, COALESCE(SUM(m.value),0) AS stock_value '
    'FROM product p LEFT JOIN movement m ON m.product=p.id WHERE p.business=? GROUP BY p.id ORDER BY p.name',
    [business],
  );
  Future<List<DbRow>> parties(String business) => db.query(
    'party',
    where: 'business=?',
    whereArgs: [business],
    orderBy: 'name',
  );
  Future<List<DbRow>> documents(
    String business, {
    int limit = 100,
    int offset = 0,
    String search = '',
    bool unpaid = false,
  }) => db.rawQuery(
    '''
    SELECT * FROM (
      SELECT d.id,d.business,d.party,d.total,d.paid,d.note,d.created,d.discount,d.tax,
        CASE WHEN d.kind='expense' AND EXISTS(SELECT 1 FROM movement m WHERE m.document=d.id)
          THEN 'Stock count' ELSE d.kind END AS kind,
        p.name AS party_name,r.original AS reversal_of,o.replacement AS reversed_by,
        d.total-d.paid-COALESCE((SELECT SUM(a.amount) FROM allocation a WHERE a.invoice=d.id),0) AS outstanding
      FROM document d LEFT JOIN party p ON p.id=d.party
      LEFT JOIN reversal r ON r.replacement=d.id LEFT JOIN reversal o ON o.original=d.id
      WHERE d.business=?
    ) WHERE (?=0 OR outstanding>0)
      AND (?='' OR instr(lower(kind||' '||id||' '||COALESCE(party_name,'')||' '||note),lower(?))>0)
    ORDER BY created DESC,id DESC LIMIT ? OFFSET ?
  ''',
    [business, unpaid ? 1 : 0, search.trim(), search.trim(), limit, offset],
  );

  Future<List<DbRow>> documentLines(String document) =>
      db.query('line', where: 'document=?', whereArgs: [document]);

  Future<Map<String, int>> balances(String business, {String? party}) async {
    final rows = await db.rawQuery(
      'SELECT j.account, SUM(j.debit-j.credit) AS balance FROM journal j '
              'JOIN document d ON d.id=j.document WHERE d.business=?' +
          (party == null ? '' : ' AND d.party=?') +
          ' GROUP BY j.account',
      [business, if (party != null) party],
    );
    return {
      for (final row in rows) row['account'] as String: row['balance'] as int,
    };
  }

  Future<DbRow> _party(Transaction tx, String business, String party) async {
    final rows = await tx.query(
      'party',
      where: 'business=? AND id=?',
      whereArgs: [business, party],
    );
    if (rows.isEmpty) throw StateError('Party not found in this business.');
    return rows.single;
  }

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
    if (lines.isEmpty || lines.length > 100)
      throw StateError('Add between 1 and 100 items.');
    final subtotal = lines.fold<int>(0, (sum, line) => sum + line.total);
    final totals = InvoiceTotals(subtotal, discount, taxBasisPoints);
    final total = totals.total;

    if (paid < 0 || paid > total || (paid < total && party == null)) {
      throw StateError('Select a party for credit and enter a valid payment.');
    }
    await db.transaction((tx) async {
      if (party != null) {
        final p = await _party(tx, business, party);
        if (p['role'] != (sale ? 'customer' : 'supplier') &&
            p['role'] != 'both') {
          throw StateError('Select a party with the correct role.');
        }
      }
      await _document(
        tx,
        business,
        document,
        sale ? 'sale' : 'purchase',
        party,
        total,
        paid,
        note,
        discount: discount,
        tax: totals.tax,
      );
      var cost = 0, grossSoFar = 0;
      // Allocate the net purchase price cumulatively. Rounding differences
      // stay within one minor unit and the last line closes the exact total.
      int netShare(int gross) =>
          ((BigInt.from(gross) * BigInt.from(totals.net)) ~/
                  BigInt.from(subtotal))
              .toInt();
      for (final line in lines) {
        final products = await tx.query(
          'product',
          where: 'business=? AND id=?',
          whereArgs: [business, line.productId],
        );
        if (products.isEmpty)
          throw StateError('Product not found in this business.');
        await tx.insert('line', {
          'id': id(),
          'document': document,
          'product': line.productId,
          'name': products.single['name'],
          'quantity': line.quantity,
          'price': line.unitPrice,
        });
        if ((await tx.query(
          'service',
          where: 'product=?',
          whereArgs: [line.productId],
        )).isNotEmpty) {
          if (!sale)
            throw StateError('Record purchased services as an expense.');
          continue;
        }
        final stock =
            (await tx.rawQuery(
              'SELECT COALESCE(SUM(quantity),0) AS qty, COALESCE(SUM(value),0) AS val FROM movement WHERE product=?',
              [line.productId],
            )).single;
        final qty = stock['qty'] as int;
        final value = stock['val'] as int;
        if (sale && qty < line.quantity)
          throw StateError(
            'Insufficient stock for ' + (products.single['name'] as String),
          );
        // Weighted-average inventory cost, with residual assigned to the final unit.
        final lineCost =
            sale
                ? (line.quantity == qty
                    ? value
                    : ((BigInt.from(value) * BigInt.from(line.quantity)) ~/
                            BigInt.from(qty))
                        .toInt())
                : netShare(grossSoFar + line.total) - netShare(grossSoFar);
        grossSoFar += line.total;
        cost += lineCost;
        await tx.insert('movement', {
          'id': id(),
          'document': document,
          'product': line.productId,
          'quantity': sale ? -line.quantity : line.quantity,
          'value': sale ? -lineCost : lineCost,
        });
      }
      final credit = total - paid;
      final journal = <JournalLine>[
        if (sale) ...[
          if (paid > 0) JournalLine('Cash', paid, 0),
          if (credit > 0) JournalLine('Receivables', credit, 0),
          JournalLine('Sales', 0, totals.net),
          if (totals.tax > 0) JournalLine('Output tax', 0, totals.tax),
          if (cost > 0) JournalLine('Cost of sales', cost, 0),
          if (cost > 0) JournalLine('Inventory', 0, cost),
        ] else ...[
          JournalLine('Inventory', totals.net, 0),
          if (totals.tax > 0) JournalLine('Input tax', totals.tax, 0),
          if (paid > 0) JournalLine('Cash', 0, paid),
          if (credit > 0) JournalLine('Payables', 0, credit),
        ],
      ];
      await _journal(tx, document, journal);
      if (clearDraft)
        await tx.delete(
          'draft',
          where: 'business=? AND kind=?',
          whereArgs: [business, sale ? 'sale' : 'purchase'],
        );
    });
  }

  Future<void> postMoney({
    required String business,
    required String document,
    required String kind,
    required int amount,
    String? party,
    required String note,
    Map<String, int>? allocations,
  }) async {
    if (amount <= 0 || !['expense', 'receipt', 'payment'].contains(kind))
      throw StateError('Enter a valid amount.');
    if (kind != 'expense' && party == null) throw StateError('Select a party.');
    await db.transaction((tx) async {
      if (kind != 'expense') {
        await _party(tx, business, party!);
        final account = kind == 'receipt' ? 'Receivables' : 'Payables';
        final row =
            (await tx.rawQuery(
              'SELECT COALESCE(SUM(j.debit-j.credit),0) AS balance FROM journal j JOIN document d ON d.id=j.document WHERE d.business=? AND d.party=? AND j.account=?',
              [business, party, account],
            )).single;
        final balance = row['balance'] as int;
        if (amount > (kind == 'receipt' ? balance : -balance))
          throw StateError('Amount exceeds outstanding balance.');
      }
      await _document(
        tx,
        business,
        document,
        kind,
        party,
        amount,
        amount,
        note,
      );
      if (kind != 'expense')
        await _allocate(
          tx,
          business,
          party!,
          document,
          kind == 'receipt',
          amount,
          allocations,
        );
      await _journal(tx, document, switch (kind) {
        'expense' => [
          JournalLine('Expenses', amount, 0),
          JournalLine('Cash', 0, amount),
        ],
        'receipt' => [
          JournalLine('Cash', amount, 0),
          JournalLine('Receivables', 0, amount),
        ],
        _ => [
          JournalLine('Payables', amount, 0),
          JournalLine('Cash', 0, amount),
        ],
      });
    });
  }

  /// A full cash-sale, purchase or expense reversal preserves the original and its ledger.
  /// Credit, purchase and payment reversals are deliberately rejected pending allocation rules.
  Future<void> reverseCash({
    required String business,
    required String original,
    required String replacement,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) throw StateError('Enter a reversal reason.');
    await db.transaction((tx) async {
      final rows = await tx.query(
        'document',
        where: 'id=? AND business=?',
        whereArgs: [original, business],
      );
      if (rows.length != 1) throw StateError('Document not found.');
      final d = rows.single;
      if (d['kind'] == 'expense' &&
          (await tx.query(
            'movement',
            where: 'document=?',
            whereArgs: [original],
            limit: 1,
          )).isNotEmpty) {
        throw StateError('Correct inventory through a new count.');
      }
      if (d['kind'] == 'purchase') {
        final newer = await tx.rawQuery(
          '''
          SELECT 1 FROM movement m JOIN movement later ON later.product=m.product
          WHERE m.document=? AND later.document<>m.document AND later.rowid>m.rowid LIMIT 1
        ''',
          [original],
        );
        if (newer.isNotEmpty)
          throw StateError(
            'Later stock movements prevent this purchase reversal.',
          );
      }
      if (!['sale', 'purchase', 'expense'].contains(d['kind']) ||
          d['total'] != d['paid'])
        throw StateError(
          'Only fully paid sales, purchases and expenses can currently be reversed.',
        );
      if ((await tx.query(
        'reversal',
        where: 'original=? OR replacement=?',
        whereArgs: [original, original],
      )).isNotEmpty)
        throw StateError(
          'Document is already a reversal or has been reversed.',
        );
      await _document(
        tx,
        business,
        replacement,
        d['kind'] as String,
        d['party'] as String?,
        d['total'] as int,
        d['paid'] as int,
        reason.trim(),
        discount: d['discount'] as int,
        tax: d['tax'] as int,
      );
      for (final line in await tx.query(
        'line',
        where: 'document=?',
        whereArgs: [original],
      )) {
        await tx.insert('line', {...line, 'id': id(), 'document': replacement});
      }
      for (final movement in await tx.query(
        'movement',
        where: 'document=?',
        whereArgs: [original],
      )) {
        await tx.insert('movement', {
          ...movement,
          'id': id(),
          'document': replacement,
          'quantity': -(movement['quantity'] as int),
          'value': -(movement['value'] as int),
        });
      }
      final old = await tx.query(
        'journal',
        where: 'document=?',
        whereArgs: [original],
      );
      await _journal(
        tx,
        replacement,
        old
            .map(
              (j) => JournalLine(
                j['account'] as String,
                j['credit'] as int,
                j['debit'] as int,
              ),
            )
            .toList(),
      );
      await tx.insert('reversal', {
        'original': original,
        'replacement': replacement,
        'reason': reason.trim(),
      });
    });
  }

  Future<void> _document(
    Transaction tx,
    String business,
    String document,
    String kind,
    String? party,
    int total,
    int paid,
    String note, {
    int discount = 0,
    int tax = 0,
  }) async {
    final created = now();
    await tx.insert('document', {
      'id': document,
      'business': business,
      'kind': kind,
      'party': party,
      'total': total,
      'paid': paid,
      'note': note,
      'created': created,
      'discount': discount,
      'tax': tax,
    });
    await tx.insert('outbox', {
      'id': document,
      'business': business,
      'document': document,
      'version': 1,
      'created': created,
    });
    await tx.insert('audit', {
      'id': id(),
      'business': business,
      'document': document,
      'created': created,
      'action': 'posted',
    });
  }

  Future<void> _journal(
    Transaction tx,
    String document,
    List<JournalLine> lines,
  ) async {
    validateJournal(lines);
    for (final line in lines) {
      await tx.insert('journal', {
        'id': id(),
        'document': document,
        'account': line.account,
        'debit': line.debit,
        'credit': line.credit,
      });
    }
  }
}
