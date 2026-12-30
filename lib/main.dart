import 'dart:async';
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'data/store.dart';
import 'ui/backup_page.dart';
import 'ui/settlement_page.dart';
import 'data/local_database.dart';
import 'ui/unlock_page.dart';
import 'domain/money.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Bizentra());
}

class Bizentra extends StatefulWidget {
  const Bizentra({super.key});
  @override
  State<Bizentra> createState()=>_BizentraState();
}
class _BizentraState extends State<Bizentra> with WidgetsBindingObserver {
  Store? session;
  bool dark=false,locking=false;
  int epoch=0;
  DateTime? backgrounded;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);session?.db.close();super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.paused||state==AppLifecycleState.hidden){backgrounded??=DateTime.now();}
    if(state==AppLifecycleState.resumed){
      if(backgrounded!=null&&DateTime.now().difference(backgrounded!)>=const Duration(minutes:5)){lock();}
      backgrounded=null;
    }
  }
  Future<void> lock()async{
    final active=session;if(active==null||locking)return;
    setState((){locking=true;session=null;epoch++;});
    try{await active.db.close();}finally{if(mounted)setState(()=>locking=false);}
  }
  @override Widget build(BuildContext context)=>MaterialApp(
    key:ValueKey(epoch),
    title:'Bizentra',debugShowCheckedModeBanner:false,
    theme:ThemeData(colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xff12675e)),
      useMaterial3:true, visualDensity:VisualDensity.compact,
      inputDecorationTheme:const InputDecorationTheme(border:OutlineInputBorder(),isDense:true)),
    darkTheme:ThemeData(colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xff12675e),brightness:Brightness.dark),
      useMaterial3:true,visualDensity:VisualDensity.compact,
      inputDecorationTheme:const InputDecorationTheme(border:OutlineInputBorder(),isDense:true)),
    themeMode:dark?ThemeMode.dark:ThemeMode.light,
    home:locking?const Scaffold(body:Center(child:CircularProgressIndicator())):
      session==null?UnlockPage(onUnlocked:(store){
        if(mounted)setState(()=>session=store);else store.db.close();
      }):Workspace(store:session!,toggleTheme:()=>setState(()=>dark=!dark),lock:lock));
}

String value(DbRow row,String key)=>row[key]?.toString()??'';
int number(DbRow row,String key)=>row[key] as int? ?? 0;
String kindName(String kind)=>switch(kind){
  'sale'=>'Sale','purchase'=>'Purchase','expense'=>'Expense','receipt'=>'Customer receipt','payment'=>'Supplier payment',_=>kind,
};
void showError(BuildContext context,Object error) {
  final message=error is StateError?error.message.toString():error is FormatException?error.message:
    'Could not save or load the record. Check the inputs and retry.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
}

class Workspace extends StatefulWidget {
  final Store store;
  final VoidCallback toggleTheme,lock;
  const Workspace({super.key,required this.store,required this.toggleTheme,required this.lock});
  @override
  State<Workspace> createState()=>_WorkspaceState();
}
class _WorkspaceState extends State<Workspace> {
  Store get store=>widget.store;
  List<DbRow> businesses=[],products=[],parties=[],documents=[];
  Map<String,int> balances={};
  DbRow? business;
  int tab=0;
  bool loading=true;
  String search='';
  String get bid=>value(business!,'id');
  String cash(int n)=>value(business!,'currency')+' '+money(n);
  int balance(String a)=>balances[a]??0;
  @override
  void initState(){super.initState();refresh();}
  Future<void> refresh() async {
    try {
      final bs=await store.businesses();
      final current=business?['id'];
      final chosen=bs.where((b)=>b['id']==current).firstOrNull??bs.firstOrNull;
      final p=chosen==null?<DbRow>[]:await store.products(value(chosen,'id'));
      final people=chosen==null?<DbRow>[]:await store.parties(value(chosen,'id'));
      final docs=chosen==null?<DbRow>[]:await store.documents(value(chosen,'id'));
      final totals=chosen==null?<String,int>{}:await store.balances(value(chosen,'id'));
      if(!mounted)return;
      setState((){businesses=bs;business=chosen;products=p;parties=people;documents=docs;balances=totals;loading=false;});
    } catch(e) {
      if(mounted){setState(()=>loading=false);showError(context,e);}
    }
  }
  Future<void> removeLegacy() async {
    try{
      if(!await LocalDatabase.hasLegacy()){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No legacy plaintext database exists.')));return;
      }
      if(!mounted)return;
      final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
        title:const Text('Remove old plaintext database?'),
        content:const Text('The encrypted copy is open. Verify your records and export a backup first. Removing the old database is permanent and does not remove the encrypted copy.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Remove old copy'))]));
      if(ok==true){await LocalDatabase.removeLegacy();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Old database removed.')));}
    }catch(e){if(mounted)showError(context,e);}
  }
  Future<void> backups() async {
    final changed=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>BackupPage(store:store)));
    if(changed==true)await refresh();
  }
  Future<void> businessForm()=>form('Create business',[
    const Field('Business name'),const Field('Currency',choices:['PKR','USD','EUR','GBP','INR','AED']),
  ],(v)=>store.createBusiness(v[0],v[1]));
  Future<void> productForm()=>form('New product',[
    const Field('Product name'),const Field('SKU'),const Field('Selling price',numeric:true,initial:'0'),
    const Field('Low-stock threshold',numeric:true,initial:'0'),
  ],(v)=>store.addProduct(bid,v[0],v[1],parseMoney(v[2]),int.tryParse(v[3])??-1));
  Future<void> editProduct(DbRow p)=>form('Edit product',[
    Field('Product name',initial:value(p,'name')),Field('SKU',initial:value(p,'sku')),
    Field('Selling price',numeric:true,initial:money(number(p,'price'))),
    Field('Low-stock threshold',numeric:true,initial:value(p,'reorder')),
  ],(v)=>store.updateProduct(bid,value(p,'id'),v[0],v[1],parseMoney(v[2]),int.tryParse(v[3])??-1));
  Future<void> editParty(DbRow p)=>form('Edit party',[
    Field('Name',initial:value(p,'name')),Field('Phone',optional:true,initial:value(p,'phone')),
  ],(v)=>store.updateParty(bid,value(p,'id'),v[0],v[1]));
  Future<void> partyForm()=>form('New party',[
    const Field('Name'),const Field('Phone',optional:true),
    const Field('Role',choices:['customer','supplier','both']),
  ],(v)=>store.addParty(bid,v[0],v[1],v[2]));
  Future<void> form(String title,List<Field> fields,Future<void> Function(List<String>) save) async {
    final done=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>EntryForm(title:title,fields:fields,save:save)));
    if(done==true)await refresh();
  }
  Future<void> invoice(bool sale) async {
    final done=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>InvoicePage(store:store,business:bid,
      currency:value(business!,'currency'),sale:sale)));
    if(done==true)await refresh();
  }
  Future<void> record(String kind) async {
    if(kind!='expense'){
      final result=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>SettlementPage(store:store,business:bid,currency:value(business!,'currency'),receipt:kind=='receipt')));
      if(result==true)await refresh();
      return;
    }
    final eligible=parties.where((p)=>p['role']=='both'||p['role']==(kind=='receipt'?'customer':'supplier')).toList();
    if(kind!='expense'&&eligible.isEmpty){showError(context,StateError('Add an appropriate party first.'));return;}
    final fields=[if(kind!='expense') Field('Party',choices:eligible.map((p)=>value(p,'name')+' · '+value(p,'id')).toList()),
      const Field('Amount',numeric:true),const Field('Note',optional:true)];
    await form(kindName(kind),fields,(v)=>store.postMoney(business:bid,document:Store.id(),kind:kind,
      amount:parseMoney(v[kind=='expense'?0:1]),party:kind=='expense'?null:v[0].split(' · ').last,note:v.last));
  }
  bool matches(DbRow r,List<String> fields)=>fields.any((k)=>value(r,k).toLowerCase().contains(search.toLowerCase()));
  Widget empty(String label)=>Padding(padding:const EdgeInsets.all(24),child:Center(child:Text(label)));
  Widget heading(String label, {Widget? trailing})=>Padding(padding:const EdgeInsets.only(top:12,bottom:4),
    child:Row(children:[Expanded(child:Text(label,style:Theme.of(context).textTheme.titleMedium)),if(trailing!=null)trailing]));
  Widget action(IconData icon,String label,VoidCallback onTap)=>InkWell(onTap:onTap,borderRadius:BorderRadius.circular(8),
    child:Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(mainAxisSize:MainAxisSize.min,children:[
      Icon(icon,size:23,color:Theme.of(context).colorScheme.primary),const SizedBox(height:4),
      Text(label,textAlign:TextAlign.center,style:Theme.of(context).textTheme.labelSmall)])));
  Widget metric(String label,int n)=>Container(padding:const EdgeInsets.all(10),
    decoration:BoxDecoration(border:Border.all(color:Theme.of(context).colorScheme.outlineVariant),borderRadius:BorderRadius.circular(8)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
      Text(label,style:Theme.of(context).textTheme.labelMedium),const SizedBox(height:3),
      FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(cash(n),style:const TextStyle(fontWeight:FontWeight.w700,fontSize:16)))]));
  Widget home()=>ListView(padding:const EdgeInsets.all(12),children:[
    Row(children:[const Icon(Icons.circle,size:10,color:Colors.teal),const SizedBox(width:6),const Text('Local device · sync not available')]),
    heading('Business overview'),
    GridView.count(crossAxisCount:2,childAspectRatio:2.65,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:6,mainAxisSpacing:6,children:[
      metric('Sales',-balance('Sales')),metric('Cash',balance('Cash')),metric('Receivables',balance('Receivables')),metric('Payables',-balance('Payables'))]),
    heading('Quick actions'),
    GridView.count(crossAxisCount:4,childAspectRatio:1.18,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),children:[
      action(Icons.point_of_sale,'Sale',()=>invoice(true)),action(Icons.shopping_bag_outlined,'Purchase',()=>invoice(false)),
      action(Icons.inventory_2_outlined,'Product',productForm),action(Icons.person_add_alt,'Party',partyForm),
      action(Icons.call_received,'Receive',()=>record('receipt')),action(Icons.call_made,'Pay',()=>record('payment')),
      action(Icons.receipt_long,'Expense',()=>record('expense')),action(Icons.analytics_outlined,'Reports',()=>setState(()=>tab=4))]),
    heading('Recent transactions',trailing:TextButton(onPressed:()=>setState(()=>tab=1),child:const Text('All'))),
    if(documents.isEmpty)empty('No transactions yet.'),
    ...documents.take(6).map(documentTile),
  ]);
  Widget documentTile(DbRow d)=>ListTile(dense:true,contentPadding:EdgeInsets.zero,
    leading:CircleAvatar(radius:18,child:Icon(d['kind']=='sale'?Icons.arrow_downward:Icons.receipt_long,size:18)),
    title:Text(documentName(d)+' · '+(d['party_name']?.toString()??'Cash')),
    subtitle:Text(value(d,'created').split('T').first+(number(d,'outstanding')>0?' · Due '+cash(number(d,'outstanding')):'')),
    trailing:Text(cash(number(d,'total'))),onTap:()=>documentDetail(d));
  String documentName(DbRow d)=>kindName(value(d,'kind'))+(d['reversal_of']!=null?' reversal':d['reversed_by']!=null?' (reversed)':'');
  Future<void> reverseDocument(DbRow d) async {
    final done=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>EntryForm(title:'Reverse '+documentName(d),
      fields:const [Field('Reason for reversal')],save:(v)=>store.reverseCash(business:bid,original:value(d,'id'),replacement:Store.id(),reason:v[0]))));
    if(done==true)await refresh();
  }
  Future<void> documentDetail(DbRow d) async {
    try {
      final lines=await store.documentLines(value(d,'id'));
      final allocations=await store.allocations(bid,value(d,'id'));
      if(!mounted)return;
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>Scaffold(
        appBar:AppBar(title:Text(documentName(d)),actions:[IconButton(tooltip:'Print or share PDF',icon:const Icon(Icons.print),onPressed:()async{
          try {
            final pdf=pw.Document();
            pdf.addPage(pw.MultiPage(build:(_)=>[
              pw.Text(value(business!,'name'),style:pw.TextStyle(fontSize:20,fontWeight:pw.FontWeight.bold)),
              pw.Text(documentName(d)+' · '+value(d,'id')),
              pw.Text(value(d,'created')),pw.Text('Party: '+(d['party_name']?.toString()??'Cash')),
              pw.SizedBox(height:12),...lines.map((l)=>pw.Text(value(l,'name')+' × '+value(l,'quantity')+'  '+cash(number(l,'price')*number(l,'quantity')))),
              pw.Divider(),pw.Text('Discount: '+cash(number(d,'discount'))),pw.Text('Tax: '+cash(number(d,'tax'))),pw.Text('Total: '+cash(number(d,'total'))),pw.Text('Paid at posting: '+cash(number(d,'paid'))),pw.Text(value(d,'note')),
            ]));
            await Printing.layoutPdf(onLayout:(_) => pdf.save());
          }catch(e){if(mounted)showError(context,e);}
        })]),
        body:ListView(padding:const EdgeInsets.all(16),children:[
          Text(value(d,'id')),Text(value(d,'created')),Text(d['party_name']?.toString()??'Cash'),
          ...lines.map((l)=>ListTile(title:Text(value(l,'name')),subtitle:Text(value(l,'quantity')+' × '+cash(number(l,'price'))),
            trailing:Text(cash(number(l,'quantity')*number(l,'price'))))),
          const Divider(),Text('Discount: '+cash(number(d,'discount'))),Text('Tax: '+cash(number(d,'tax'))),Text('Total: '+cash(number(d,'total'))),Text('Paid at posting: '+cash(number(d,'paid'))),Text(value(d,'note')),
          if(['sale','purchase'].contains(d['kind'])&&d['reversal_of']==null) Text('Outstanding: '+cash(number(d,'outstanding'))),
          if(allocations.isNotEmpty)const Padding(padding:EdgeInsets.only(top:12),child:Text('Payment allocations',style:TextStyle(fontWeight:FontWeight.bold))),
          for(final a in allocations)ListTile(dense:true,title:Text(a['invoice']==d['id']?'Payment '+value(a,'payment').substring(0,8):'Invoice '+value(a,'invoice').substring(0,8)),subtitle:Text(value(a,'payment_date').split('T').first),trailing:Text(cash(number(a,'amount')))),
          if(d['reversal_of']!=null) Text('Reverses '+value(d,'reversal_of')),
          if(d['reversed_by']!=null) Text('Reversed by '+value(d,'reversed_by')),
          if(d['reversal_of']==null&&d['reversed_by']==null&&['sale','expense'].contains(d['kind'])&&d['paid']==d['total'])
            OutlinedButton(onPressed:(){Navigator.pop(context);reverseDocument(d);},child:const Text('Reverse transaction')),
        ]))));
    }catch(e){if(mounted)showError(context,e);}
  }
  Widget searchField(String label)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),
    child:TextField(key:ValueKey(tab),decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:label),
      onChanged:(s)=>setState(()=>search=s)));
  Widget listPage()=>ListView(padding:const EdgeInsets.all(12),children:[
    if(tab==1)...[
      Row(children:[Expanded(child:FilledButton.icon(onPressed:()=>invoice(true),icon:const Icon(Icons.add),label:const Text('Sale'))),
        const SizedBox(width:8),Expanded(child:OutlinedButton.icon(onPressed:()=>invoice(false),icon:const Icon(Icons.add),label:const Text('Purchase')))]),
      searchField('Search recent transactions'),if(documents.isEmpty)empty('No transactions yet.'),
      ...documents.where((d)=>matches(d,['kind','party_name','note'])).map(documentTile),
    ],
    if(tab==2)...[
      FilledButton.icon(onPressed:productForm,icon:const Icon(Icons.add),label:const Text('New product')),
      searchField('Search name or SKU'),if(products.isEmpty)empty('Add your first product.'),
      ...products.where((p)=>matches(p,['name','sku'])).map((p)=>ListTile(dense:true,title:Text(value(p,'name')),onTap:()=>editProduct(p),subtitle:Text(value(p,'sku')+' · '+cash(number(p,'price'))),
        trailing:Column(mainAxisSize:MainAxisSize.min,children:[Text('Stock '+value(p,'stock')),if(number(p,'stock')<=number(p,'reorder'))const Text('Low stock',style:TextStyle(color:Colors.orange))]))),
    ],
    if(tab==3)...[
      FilledButton.icon(onPressed:partyForm,icon:const Icon(Icons.add),label:const Text('New party')),
      searchField('Search name or phone'),if(parties.isEmpty)empty('Add customers or suppliers.'),
      ...parties.where((p)=>matches(p,['name','phone'])).map((p)=>ListTile(dense:true,title:Text(value(p,'name')),subtitle:Text(value(p,'role')+' · '+value(p,'phone')),trailing:IconButton(tooltip:'Edit party',icon:const Icon(Icons.edit_outlined),onPressed:()=>editParty(p)),
        onTap:()async{try{final b=await store.balances(bid,party:value(p,'id'));if(!mounted)return;
          await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(value(p,'name')),
            content:Text('Receivable: '+cash(b['Receivables']??0)+'\nPayable: '+cash(-(b['Payables']??0))),
            actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Close'))]));}catch(e){if(mounted)showError(context,e);}})),
    ],
  ]);
  Widget reports()=>ListView(padding:const EdgeInsets.all(12),children:[
    heading('Profit and loss · all time'),
    for(final a in ['Sales','Cost of sales','Expenses']) ListTile(dense:true,title:Text(a),trailing:Text(cash(a=='Sales'?-balance(a):balance(a)))),
    metric('Net profit',-balance('Sales')-balance('Cost of sales')-balance('Expenses')),
    heading('Trial balance · all time'),
    for(final a in balances.keys) ListTile(dense:true,title:Text(a),subtitle:Text(balance(a)<0?'Credit':'Debit'),trailing:Text(cash(balance(a).abs()))),
    ListTile(title:const Text('Net debit less credit'),trailing:Text(cash(balances.values.fold<int>(0,(a,b)=>a+b)))),
    heading('Stock valuation'),for(final p in products) ListTile(dense:true,title:Text(value(p,'name')),trailing:Text(cash(number(p,'stock_value')))),
  ]);
  @override
  Widget build(BuildContext context){
    if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(business==null)return Scaffold(appBar:AppBar(title:const Text('Bizentra')),body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Icon(Icons.storefront,size:48),const SizedBox(height:12),Text('Your business, offline.',style:Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:8),const Text('Create a local business to manage sales, purchases, stock and accounts.',textAlign:TextAlign.center),
      const SizedBox(height:16),FilledButton(onPressed:businessForm,child:const Text('Create business')),TextButton(onPressed:backups,child:const Text('Restore backup')),TextButton(onPressed:widget.lock,child:const Text('Lock app')),TextButton(onPressed:refresh,child:const Text('Reload'))]))));
    final destinations=[const NavigationDestination(icon:Icon(Icons.home_outlined),label:'Home'),const NavigationDestination(icon:Icon(Icons.receipt_long),label:'Trading'),
      const NavigationDestination(icon:Icon(Icons.inventory_2_outlined),label:'Stock'),const NavigationDestination(icon:Icon(Icons.people_outline),label:'Parties'),
      const NavigationDestination(icon:Icon(Icons.analytics_outlined),label:'Reports')];
    return Scaffold(appBar:AppBar(title:DropdownButtonHideUnderline(child:DropdownButton<String>(value:bid,isExpanded:true,
      items:businesses.map((b)=>DropdownMenuItem(value:value(b,'id'),child:Text(value(b,'name'),overflow:TextOverflow.ellipsis))).toList(),
      onChanged:(id){if(id!=null){setState((){business=businesses.firstWhere((b)=>b['id']==id);loading=true;search='';});refresh();}})),
      actions:[PopupMenuButton<String>(onSelected:(s){if(s=='business')businessForm();if(s=='theme')widget.toggleTheme();if(s=='reload')refresh();if(s=='backup')backups();if(s=='lock')widget.lock();if(s=='legacy')removeLegacy();},
        itemBuilder:(_)=>const [PopupMenuItem(value:'business',child:Text('New business')),PopupMenuItem(value:'theme',child:Text('Toggle theme')),PopupMenuItem(value:'backup',child:Text('Backup and restore')),PopupMenuItem(value:'legacy',child:Text('Remove old plaintext copy')),PopupMenuItem(value:'lock',child:Text('Lock app')),PopupMenuItem(value:'reload',child:Text('Reload'))])]),
      body:LayoutBuilder(builder:(context,c){final content=tab==0?home():tab==4?reports():listPage();
        if(c.maxWidth<700)return content;
        return Row(children:[NavigationRail(selectedIndex:tab,onDestinationSelected:(i)=>setState((){tab=i;search='';}),
          labelType:NavigationRailLabelType.all,destinations:destinations.map((d)=>NavigationRailDestination(icon:d.icon,label:Text(d.label))).toList()),
          const VerticalDivider(width:1),Expanded(child:content)]);
      }),
      bottomNavigationBar:MediaQuery.sizeOf(context).width>=700?null:NavigationBar(height:64,selectedIndex:tab,destinations:destinations,
        onDestinationSelected:(i)=>setState((){tab=i;search='';})));
  }
}

class Field {
  final String label,initial;
  final List<String>? choices;
  final bool numeric,optional;
  const Field(this.label,{this.initial='',this.choices,this.numeric=false,this.optional=false});
}
class EntryForm extends StatefulWidget {
  final String title;
  final List<Field> fields;
  final Future<void> Function(List<String>) save;
  const EntryForm({super.key,required this.title,required this.fields,required this.save});
  @override
  State<EntryForm> createState()=>_EntryFormState();
}
class _EntryFormState extends State<EntryForm> {
  late final values=widget.fields.map((f)=>TextEditingController(text:f.choices?.first??f.initial)).toList();
  bool saving=false;
  final key=GlobalKey<FormState>();
  @override
  void dispose(){for(final c in values){c.dispose();}super.dispose();}
  Future<void> submit()async{
    if(saving||!key.currentState!.validate())return;
    setState(()=>saving=true);
    try{await widget.save(values.map((c)=>c.text).toList());if(mounted)Navigator.pop(context,true);}
    catch(e){if(mounted){showError(context,e);setState(()=>saving=false);}}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.title)),body:Form(key:key,child:ListView(padding:const EdgeInsets.all(16),children:[
    for(var i=0;i<widget.fields.length;i++) Padding(padding:const EdgeInsets.only(bottom:12),child:widget.fields[i].choices!=null?
      DropdownButtonFormField<String>(value:values[i].text,isExpanded:true,decoration:InputDecoration(labelText:widget.fields[i].label),
        items:widget.fields[i].choices!.map((s)=>DropdownMenuItem(value:s,child:Text(s.split(' · ').first,overflow:TextOverflow.ellipsis))).toList(),
        onChanged:saving?null:(s){if(s!=null)values[i].text=s;}):
      TextFormField(controller:values[i],enabled:!saving,decoration:InputDecoration(labelText:widget.fields[i].label),
        keyboardType:widget.fields[i].numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
        validator:(s)=>!widget.fields[i].optional&&(s?.trim().isEmpty??true)?'Required':null)),
    FilledButton(onPressed:saving?null:submit,child:Text(saving?'Saving…':'Save')),
  ])));
}

class CartRow {
  final DbRow product;
  final TextEditingController qty=TextEditingController(text:'1');
  final TextEditingController price;
  CartRow(this.product,bool sale):price=TextEditingController(text:sale?money(number(product,'price')):'');
  InvoiceLine get line=>InvoiceLine(value(product,'id'),int.tryParse(qty.text)??0,parseMoney(price.text));
  void dispose(){qty.dispose();price.dispose();}
}
class InvoicePage extends StatefulWidget {
  final Store store;
  final String business,currency;
  final bool sale;
  const InvoicePage({super.key,required this.store,required this.business,required this.currency,required this.sale});
  @override
  State<InvoicePage> createState()=>_InvoicePageState();
}
class _InvoicePageState extends State<InvoicePage> with WidgetsBindingObserver {
  List<DbRow> products=[],parties=[];
  final cart=<CartRow>[];
  final paid=TextEditingController();
  final note=TextEditingController();
  String docId=Store.id();
  final discount=TextEditingController(text:'0');
  final tax=TextEditingController(text:'0');
  bool restored=false,finished=false,dirty=false;
  Timer? draftTimer;
  Future<void> draftWrites=Future.value();
  String draftStatus='';
  String? party;
  bool loading=true,saving=false,fullPayment=true;
  @override
  void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();}
  Future<void> load()async{
    try{
      final p=await widget.store.products(widget.business);final a=await widget.store.parties(widget.business);
      final draft=restored?null:await widget.store.loadDraft(widget.business,widget.sale);
      if(mounted)setState((){
        products=p;parties=a.where((r)=>r['role']=='both'||r['role']==(widget.sale?'customer':'supplier')).toList();loading=false;
        if(!restored){
          restored=true;
          if(draft!=null){
            docId=draft['id'] as String;
            party=draft['party'] as String?;
            if(!parties.any((p)=>p['id']==party))party=null;
            paid.text=draft['paid'] as String;note.text=draft['note'] as String;
            discount.text=draft['discount'] as String? ?? '0';tax.text=draft['tax'] as String? ?? '0';
            fullPayment=draft['fullPayment'] as bool;
            for(final item in draft['items'] as List){
              final product=products.where((p)=>p['id']==item['product']).firstOrNull;
              if(product!=null){final row=CartRow(product,widget.sale);row.qty.text=item['qty'] as String;row.price.text=item['price'] as String;cart.add(row);}
            }
          }
        }
      });
    }catch(e){if(mounted){setState(()=>loading=false);showError(context,e);}}
  }
  InvoiceTotals? get totals{try{return InvoiceTotals(cart.fold<int>(0,(a,r)=>a+r.line.total),widget.sale?parseMoney(discount.text):0,parseMoney(tax.text));}catch(_){return null;}}
  int? get total=>totals?.total;
  Map<String,Object?> snapshot()=>{'id':docId,'party':party,'paid':paid.text,'note':note.text,
    'discount':discount.text,'tax':tax.text,'fullPayment':fullPayment,
    'items':cart.map((r)=>{'product':value(r.product,'id'),'qty':r.qty.text,'price':r.price.text}).toList()};
  Future<void> enqueueDraft(Map<String,Object?> payload){
    final next=draftWrites.then((_)=>widget.store.saveDraft(widget.business,widget.sale,payload));
    draftWrites=next.then<void>((_){if(mounted&&!finished&&!dirty)setState(()=>draftStatus='Draft saved locally');},
      onError:(Object e,StackTrace stack){if(mounted&&!finished)setState((){dirty=true;draftStatus='Draft not saved — retry';});});
    return next;
  }
  void changed(){
    if(!mounted||!restored||finished||saving)return;
    setState((){dirty=true;draftStatus='Saving draft…';});
    draftTimer?.cancel();
    draftTimer=Timer(const Duration(milliseconds:350),flushDraft);
  }
  void flushDraft(){
    draftTimer?.cancel();
    if(!dirty||finished||saving)return;
    dirty=false;
    unawaited(enqueueDraft(snapshot()).catchError((Object _){}));
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.paused||state==AppLifecycleState.inactive||state==AppLifecycleState.hidden)flushDraft();
  }
  Future<void> saveDraft() async {
    if(saving)return;
    setState(()=>saving=true);
    draftTimer?.cancel();
    try{
      dirty=false;
      await enqueueDraft(snapshot());
      finished=true;
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){showError(context,e);setState((){saving=false;dirty=true;});}}
  }
  Future<void> discard() async {
    if(saving)return;
    setState(()=>saving=true);
    draftTimer?.cancel();
    try{
      await draftWrites;
      await widget.store.discardDraft(widget.business,widget.sale);
      finished=true;dirty=false;
      if(mounted)Navigator.pop(context);
    }catch(e){if(mounted){showError(context,e);setState(()=>saving=false);}}
  }
  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    draftTimer?.cancel();
    if(dirty&&!finished&&!saving)unawaited(enqueueDraft(snapshot()).catchError((Object _){}));
    for(final r in cart){r.dispose();}paid.dispose();note.dispose();discount.dispose();tax.dispose();super.dispose();
  }
  Future<void> pickProduct()async{
    final product=await showModalBottomSheet<DbRow>(context:context,isScrollControlled:true,useSafeArea:true,
      builder:(_)=>ProductPicker(products:products,currency:widget.currency));
    if(product!=null&&mounted){setState(()=>cart.add(CartRow(product,widget.sale)));changed();}
  }
  Future<void> addProduct()async{
    final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>EntryForm(title:'New product',
      fields:const [Field('Name'),Field('SKU'),Field('Selling price',numeric:true,initial:'0'),Field('Reorder level',numeric:true,initial:'0')],
      save:(v)=>widget.store.addProduct(widget.business,v[0],v[1],parseMoney(v[2]),int.tryParse(v[3])??-1))));
    if(ok==true)await load();
  }
  Future<void> addParty()async{
    final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>EntryForm(title:'New party',
      fields:const [Field('Name'),Field('Phone',optional:true)],save:(v)=>widget.store.addParty(widget.business,v[0],v[1],widget.sale?'customer':'supplier'))));
    if(ok==true)await load();
  }
  Future<void> submit()async{
    if(saving)return;
    setState(()=>saving=true);
    draftTimer?.cancel();
    try{await draftWrites;final lines=cart.map((r)=>r.line).toList();await widget.store.postInvoice(business:widget.business,document:docId,sale:widget.sale,party:party,
      lines:lines,paid:fullPayment?(total??0):parseMoney(paid.text),note:note.text,discount:widget.sale?parseMoney(discount.text):0,taxBasisPoints:parseMoney(tax.text));
      finished=true;dirty=false;
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){showError(context,e);setState(()=>saving=false);changed();}}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.sale?'New sale':'New purchase'),actions:[PopupMenuButton<String>(onSelected:(s){if(s=='draft')saveDraft();if(s=='discard')discard();},itemBuilder:(_)=>const [PopupMenuItem(value:'draft',child:Text('Save draft')),PopupMenuItem(value:'discard',child:Text('Discard draft'))])]),
    body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(12),children:[
      Row(children:[Expanded(child:DropdownButtonFormField<String>(value:party,isExpanded:true,decoration:const InputDecoration(labelText:'Party'),
        items:[const DropdownMenuItem<String>(value:null,child:Text('Cash / no party')), ...parties.map((p)=>DropdownMenuItem(value:value(p,'id'),child:Text(value(p,'name'),overflow:TextOverflow.ellipsis)))],
        onChanged:saving?null:(s){setState(()=>party=s);changed();})),IconButton(tooltip:'New party',onPressed:saving?null:addParty,icon:const Icon(Icons.person_add_alt))]),
      const SizedBox(height:12),
      Row(children:[Expanded(child:OutlinedButton.icon(onPressed:saving?null:pickProduct,icon:const Icon(Icons.search),label:const Text('Find product / SKU'))),
        IconButton(tooltip:'New product',onPressed:saving?null:addProduct,icon:const Icon(Icons.add_box_outlined))]),
      if(draftStatus.isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),child:Text(draftStatus,style:Theme.of(context).textTheme.labelSmall)),
      const SizedBox(height:8),
      for(final r in cart) Card(key:ObjectKey(r),child:Padding(padding:const EdgeInsets.all(8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Expanded(child:Text(value(r.product,'name'),style:const TextStyle(fontWeight:FontWeight.w600))),
          IconButton(tooltip:'Remove item',onPressed:saving?null:(){setState((){cart.remove(r);r.dispose();});changed();},icon:const Icon(Icons.close))]),
        Row(children:[Expanded(child:TextField(controller:r.qty,enabled:!saving,decoration:const InputDecoration(labelText:'Qty'),
          keyboardType:TextInputType.number,onChanged:(_)=>changed())),const SizedBox(width:8),
          Expanded(flex:2,child:TextField(controller:r.price,enabled:!saving,decoration:const InputDecoration(labelText:'Unit price'),
            keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>changed()))])]))),
      ExpansionTile(title:const Text('Discount and tax'),children:[
        if(widget.sale) Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:discount,enabled:!saving,decoration:const InputDecoration(labelText:'Invoice discount'),keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>changed())),
        TextField(controller:tax,enabled:!saving,decoration:const InputDecoration(labelText:'Tax % (exclusive)'),keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>changed()),
        if(totals!=null) ListTile(dense:true,title:const Text('Tax amount'),trailing:Text(money(totals!.tax))),
      ]),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Paid in full'),value:fullPayment,onChanged:saving?null:(v){setState(()=>fullPayment=v);changed();}),
      if(!fullPayment) TextField(controller:paid,enabled:!saving,decoration:const InputDecoration(labelText:'Amount paid (0 for credit)'),
        keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>changed()),
      const SizedBox(height:12),TextField(controller:note,enabled:!saving,decoration:const InputDecoration(labelText:'Note (optional)'),onChanged:(_)=>changed()),
    ]),
    bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
      Expanded(child:Text('Total: '+widget.currency+' '+(total==null?'—':money(total!)),style:const TextStyle(fontWeight:FontWeight.bold))),
      FilledButton(onPressed:saving||cart.isEmpty?null:submit,child:Text(saving?'Saving…':'Post'))]))));
}

class ProductPicker extends StatefulWidget{
  final List<DbRow> products;
  final String currency;
  const ProductPicker({super.key,required this.products,required this.currency});
  @override State<ProductPicker> createState()=>_ProductPickerState();
}
class _ProductPickerState extends State<ProductPicker>{
  String query='';
  @override Widget build(BuildContext context){
    final q=query.trim().toLowerCase();
    final filtered=widget.products.where((p)=>q.isEmpty||value(p,'name').toLowerCase().contains(q)||value(p,'sku').toLowerCase().contains(q)).toList();
    return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),child:SizedBox(
      height:MediaQuery.sizeOf(context).height*.62,
      child:Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:TextField(autofocus:true,onChanged:(v)=>setState(()=>query=v),
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Product name or SKU'))),
        if(filtered.isEmpty)const Expanded(child:Center(child:Text('No matching products.'))),
        if(filtered.isNotEmpty)Expanded(child:ListView.builder(itemCount:filtered.length,itemBuilder:(context,i){
          final p=filtered[i];return ListTile(dense:true,title:Text(value(p,'name')),subtitle:Text(value(p,'sku')+' · Stock '+value(p,'stock')),
            trailing:Text(widget.currency+' '+money(number(p,'price'))),onTap:()=>Navigator.pop(context,p));
        })),
      ])));
  }
}
