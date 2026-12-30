import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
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
      options: OpenDatabaseOptions(version: 1,
        onConfigure: (d) async { await d.execute('PRAGMA foreign_keys=ON'); },
        onCreate: (d, _) async {
          for (final statement in schema) { await d.execute(statement); }
        }),
    );
    return Store(database);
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

  Future<List<DbRow>> businesses() => db.query('business', orderBy: 'name');
  Future<void> createBusiness(String name, String currency) async {
    if (name.trim().isEmpty || !['PKR','USD','EUR','GBP','INR','AED'].contains(currency)) {
      throw StateError('Enter a business name and currency.');
    }
    await db.insert('business', {'id':id(),'name':name.trim(),'currency':currency});
  }

  Future<void> addProduct(String business, String name, String sku, int price, int reorder) async {
    if (name.trim().isEmpty || sku.trim().isEmpty || price < 0 || reorder < 0) {
      throw StateError('Enter a valid name, SKU, price and reorder level.');
    }
    await db.insert('product', {'id':id(),'business':business,'name':name.trim(),
      'sku':sku.trim(),'price':price,'reorder':reorder});
  }

  Future<void> addParty(String business, String name, String phone, String role) async {
    if (name.trim().isEmpty || !['customer','supplier','both'].contains(role)) {
      throw StateError('Enter a valid party name and role.');
    }
    await db.insert('party', {'id':id(),'business':business,'name':name.trim(),'phone':phone.trim(),'role':role});
  }

  Future<List<DbRow>> products(String business) => db.rawQuery(
    'SELECT p.*, COALESCE(SUM(m.quantity),0) AS stock, COALESCE(SUM(m.value),0) AS stock_value '
    'FROM product p LEFT JOIN movement m ON m.product=p.id WHERE p.business=? GROUP BY p.id ORDER BY p.name',
    [business]);
  Future<List<DbRow>> parties(String business) => db.query('party', where:'business=?', whereArgs:[business], orderBy:'name');
  Future<List<DbRow>> documents(String business, {int limit=100}) => db.rawQuery(
    'SELECT d.*, p.name AS party_name FROM document d LEFT JOIN party p ON p.id=d.party '
    'WHERE d.business=? ORDER BY d.created DESC LIMIT ?', [business,limit]);

  Future<List<DbRow>> documentLines(String document) => db.query('line', where:'document=?',whereArgs:[document]);

  Future<Map<String,int>> balances(String business, {String? party}) async {
    final rows = await db.rawQuery(
      'SELECT j.account, SUM(j.debit-j.credit) AS balance FROM journal j '
      'JOIN document d ON d.id=j.document WHERE d.business=?' +
      (party == null ? '' : ' AND d.party=?') + ' GROUP BY j.account',
      [business, if (party != null) party]);
    return {for(final row in rows) row['account'] as String: row['balance'] as int};
  }

  Future<DbRow> _party(Transaction tx,String business,String party) async {
    final rows=await tx.query('party',where:'business=? AND id=?',whereArgs:[business,party]);
    if(rows.isEmpty) throw StateError('Party not found in this business.');
    return rows.single;
  }

  Future<void> postInvoice({required String business, required String document,
    required bool sale, String? party, required List<InvoiceLine> lines, required int paid, String note=''}) async {
    if (lines.isEmpty || lines.length > 100) throw StateError('Add between 1 and 100 items.');
    final total = lines.fold<int>(0,(sum,line)=>sum+line.total);
    if(paid<0 || paid>total || (paid<total && party==null)) {
      throw StateError('Select a party for credit and enter a valid payment.');
    }
    await db.transaction((tx) async {
      if(party!=null) {
        final p=await _party(tx,business,party);
        if(p['role']!=(sale?'customer':'supplier') && p['role']!='both') {
          throw StateError('Select a party with the correct role.');
        }
      }
      await _document(tx,business,document,sale?'sale':'purchase',party,total,paid,note);
      var cost=0;
      for(final line in lines) {
        final products=await tx.query('product',where:'business=? AND id=?',whereArgs:[business,line.productId]);
        if(products.isEmpty) throw StateError('Product not found in this business.');
        final stock=(await tx.rawQuery('SELECT COALESCE(SUM(quantity),0) AS qty, COALESCE(SUM(value),0) AS val FROM movement WHERE product=?',[line.productId])).single;
        final qty=stock['qty'] as int;
        final value=stock['val'] as int;
        if(sale && qty<line.quantity) throw StateError('Insufficient stock for '+(products.single['name'] as String));
        // Weighted-average inventory cost, with residual assigned to the final unit.
        final lineCost=sale ? (line.quantity==qty ? value : ((BigInt.from(value)*BigInt.from(line.quantity))~/BigInt.from(qty)).toInt()) : line.total;
        cost+=lineCost;
        await tx.insert('line',{'id':id(),'document':document,'product':line.productId,
          'name':products.single['name'],'quantity':line.quantity,'price':line.unitPrice});
        await tx.insert('movement',{'id':id(),'document':document,'product':line.productId,
          'quantity':sale?-line.quantity:line.quantity,'value':sale?-lineCost:lineCost});
      }
      final credit=total-paid;
      final journal=<JournalLine>[
        if(sale) ...[
          if(paid>0) JournalLine('Cash',paid,0),
          if(credit>0) JournalLine('Receivables',credit,0),
          JournalLine('Sales',0,total),
          if(cost>0) JournalLine('Cost of sales',cost,0),
          if(cost>0) JournalLine('Inventory',0,cost),
        ] else ...[
          JournalLine('Inventory',total,0),
          if(paid>0) JournalLine('Cash',0,paid),
          if(credit>0) JournalLine('Payables',0,credit),
        ],
      ];
      await _journal(tx,document,journal);
    });
  }

  Future<void> postMoney({required String business,required String document,required String kind,
    required int amount,String? party,required String note}) async {
    if(amount<=0 || !['expense','receipt','payment'].contains(kind)) throw StateError('Enter a valid amount.');
    if(kind!='expense' && party==null) throw StateError('Select a party.');
    await db.transaction((tx) async {
      if(kind!='expense') {
        await _party(tx,business,party!);
        final account=kind=='receipt'?'Receivables':'Payables';
        final row=(await tx.rawQuery('SELECT COALESCE(SUM(j.debit-j.credit),0) AS balance FROM journal j JOIN document d ON d.id=j.document WHERE d.business=? AND d.party=? AND j.account=?',[business,party,account])).single;
        final balance=row['balance'] as int;
        if(amount>(kind=='receipt'?balance:-balance)) throw StateError('Amount exceeds outstanding balance.');
      }
      await _document(tx,business,document,kind,party,amount,amount,note);
      await _journal(tx,document, switch(kind) {
        'expense'=>[JournalLine('Expenses',amount,0),JournalLine('Cash',0,amount)],
        'receipt'=>[JournalLine('Cash',amount,0),JournalLine('Receivables',0,amount)],
        _=>[JournalLine('Payables',amount,0),JournalLine('Cash',0,amount)],
      });
    });
  }

  Future<void> _document(Transaction tx,String business,String document,String kind,String? party,int total,int paid,String note) async {
    final created=now();
    await tx.insert('document',{'id':document,'business':business,'kind':kind,'party':party,
      'total':total,'paid':paid,'note':note,'created':created});
    await tx.insert('audit',{'id':id(),'business':business,'document':document,'created':created,'action':'posted'});
  }
  Future<void> _journal(Transaction tx,String document,List<JournalLine> lines) async {
    validateJournal(lines);
    for(final line in lines) {
      await tx.insert('journal',{'id':id(),'document':document,'account':line.account,'debit':line.debit,'credit':line.credit});
    }
  }
}
