import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';

class BudgetsPage extends StatefulWidget {
  const BudgetsPage({super.key});
  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends State<BudgetsPage> {
  DateTime month = DateTime.now();
  String type = 'expense';
  bool loading = true;
  List<Map<String,Object?>> accounts = [], budgets = [];
  int? selectedId;
  final amount = TextEditingController();
  final money = NumberFormat('#,###', 'en_US');

  String get key {
    final j = Jalali.fromDateTime(month);
    return j.year.toString().padLeft(4,'0') + '-' + j.month.toString().padLeft(2,'0');
  }
  String get monthLabel {
    final j = Jalali.fromDateTime(month);
    const names = ['فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور','مهر','آبان','آذر','دی','بهمن','اسفند'];
    return names[j.month-1] + ' ' + j.year.toString();
  }

  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() { amount.dispose(); super.dispose(); }

  Future<void> load() async {
    setState(() => loading = true);
    final a = await DarmaDatabase.instance.getBudgetAccounts(type);
    final b = (await DarmaDatabase.instance.getMonthlyBudgets(key)).where((x) => x['account_type'] == type).toList();
    if (!mounted) return;
    setState(() {
      accounts = a; budgets = b;
      if (selectedId == null || !a.any((x) => x['id'] == selectedId)) selectedId = a.isEmpty ? null : a.first['id'] as int;
      if (amount.text.isEmpty && selectedId != null) {
        final existing = b.where((x) => x['account_id'] == selectedId).toList();
        if (existing.isNotEmpty) amount.text = existing.first['amount'].toString();
      }
      loading = false;
    });
  }

  int parse(String value) => int.tryParse(value.replaceAll(',', '').replaceAll('٬','').trim()) ?? 0;
  void message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  Future<void> save() async {
    if (selectedId == null || parse(amount.text) <= 0) { message('سرفصل و مبلغ معتبر را انتخاب کنید'); return; }
    try {
      await DarmaDatabase.instance.saveMonthlyBudget(monthKey:key, accountId:selectedId!, amount:parse(amount.text));
      amount.clear(); await load();
    } catch (e) { message(e.toString()); }
  }

  void shiftMonth(int delta) {
    final j = Jalali.fromDateTime(month);
    var y = j.year, m = j.month + delta;
    while (m < 1) { m += 12; y--; }
    while (m > 12) { m -= 12; y++; }
    amount.clear();
    setState(() => month = Jalali(y,m,1).toDateTime());
    load();
  }

  Future<void> deleteBudget(Map<String,Object?> row) async {
    final ok = await showDialog<bool>(context:context, builder:(c)=>AlertDialog(
      title:const Text('حذف بودجه'),
      content:Text('بودجه «' + (row['account_name'] as String) + '» حذف شود؟ سابقه تغییر حفظ می‌شود.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))]));
    if (ok == true) { await DarmaDatabase.instance.deleteMonthlyBudget(row['id'] as int); await load(); }
  }

  Future<void> transfer() async {
    if (budgets.isEmpty || accounts.length < 2) { message('ابتدا برای یک سرفصل بودجه تعریف کنید'); return; }
    final amountController = TextEditingController();
    var from = budgets.first['account_id'] as int;
    int? to = accounts.firstWhere((a)=>a['id'] != from)['id'] as int;
    final ok = await showDialog<bool>(context:context, builder:(c)=>StatefulBuilder(builder:(c,setDialog)=>AlertDialog(
      title:const Text('انتقال بودجه'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<int>(value:from,isExpanded:true,decoration:const InputDecoration(labelText:'از سرفصل'),
          items:budgets.map((b)=>DropdownMenuItem(value:b['account_id'] as int,child:Text(b['account_name'] as String))).toList(),
          onChanged:(v){if(v!=null)setDialog(()=>from=v);}),
        const SizedBox(height:10),
        DropdownButtonFormField<int>(value:to,isExpanded:true,decoration:const InputDecoration(labelText:'به سرفصل'),
          items:accounts.where((a)=>a['id']!=from).map((a)=>DropdownMenuItem(value:a['id'] as int,child:Text(a['name'] as String))).toList(),
          onChanged:(v)=>setDialog(()=>to=v)),
        const SizedBox(height:10),
        TextField(controller:amountController,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'مبلغ به ریال')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('انتقال'))])));
    if(ok==true && to!=null) {
      try { await DarmaDatabase.instance.transferMonthlyBudget(monthKey:key,fromAccountId:from,toAccountId:to!,amount:parse(amountController.text)); await load(); }
      catch(e) { message(e.toString()); }
    }
    amountController.dispose();
  }

  Future<void> history() async {
    final rows = await DarmaDatabase.instance.getBudgetHistory(key);
    if (!mounted) return;
    showModalBottomSheet(context:context,isScrollControlled:true,builder:(c)=>SafeArea(child:SizedBox(height:430,
      child:Column(children:[
        const Padding(padding:EdgeInsets.all(16),child:Text('تاریخچه تغییرات بودجه',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900))),
        Expanded(child:rows.isEmpty?const Center(child:Text('سابقه‌ای ثبت نشده است')):ListView.builder(itemCount:rows.length,
          itemBuilder:(c,i){final r=rows[i]; const labels={'create':'ثبت بودجه','update':'اصلاح بودجه','delete':'حذف بودجه','transfer_in':'دریافت انتقال','transfer_out':'انتقال به سرفصل دیگر'};
            return ListTile(title:Text(r['account_name'] as String? ?? 'سرفصل'),subtitle:Text(labels[r['action'] as String] ?? ''),
              trailing:Text(money.format(r['amount'])+' ریال'));})),
      ]))));
  }

  String level(Map<String,Object?> a) => (a['level']==0?'کل':a['level']==1?'معین':'تفصیلی');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalBudget = budgets.fold<int>(0,(s,b)=>s+(b['amount'] as int));
    final totalActual = budgets.fold<int>(0,(s,b)=>s+((b['actual'] as num?)?.toInt() ?? 0));
    final ratio = totalBudget==0?0.0:totalActual/totalBudget;
    final remaining = totalBudget-totalActual;
    return Scaffold(
      appBar:AppBar(title:const Text('بودجه‌بندی ماهانه',style:TextStyle(fontWeight:FontWeight.w900)),
        actions:[IconButton(onPressed:history,tooltip:'تاریخچه',icon:const Icon(Icons.history))]),
      body:RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Row(children:[
          IconButton(onPressed:()=>shiftMonth(-1),icon:const Icon(Icons.chevron_right)),
          Expanded(child:Center(child:Text(monthLabel,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17)))),
          IconButton(onPressed:()=>shiftMonth(1),icon:const Icon(Icons.chevron_left)),
        ])),
        const SizedBox(height:10),
        SegmentedButton<String>(segments:const [ButtonSegment(value:'expense',label:Text('هزینه')),ButtonSegment(value:'income',label:Text('هدف درآمد'))],
          selected:{type},onSelectionChanged:(v){amount.clear();setState(()=>type=v.first);selectedId=null;load();}),
        const SizedBox(height:10),
        Card(child:Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('خلاصه عملکرد ماه',style:TextStyle(fontWeight:FontWeight.w900)),
          const SizedBox(height:12),
          Row(children:[
            Expanded(child:Text('بودجه مصوب\n'+money.format(totalBudget)+' ریال',style:const TextStyle(height:1.8))),
            Expanded(child:Text((type=='expense'?'عملکرد واقعی\n':'درآمد واقعی\n')+money.format(totalActual)+' ریال',style:const TextStyle(height:1.8))),
          ]),
          LinearProgressIndicator(value:ratio.clamp(0.0,1.0).toDouble(),minHeight:7,color:ratio>1?scheme.error:scheme.primary),
          const SizedBox(height:7),
          Text((remaining>=0?'مانده: ':'انحراف: ')+money.format(remaining.abs())+' ریال  •  '+(ratio*100).round().toString()+'٪',
            style:TextStyle(fontWeight:FontWeight.w800,color:remaining<0?scheme.error:scheme.onSurface)),
        ]))),
        const SizedBox(height:16),
        Text(type=='expense'?'ثبت بودجه هزینه':'ثبت هدف درآمد',style:const TextStyle(fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        DropdownButtonFormField<int>(value:selectedId,isExpanded:true,decoration:const InputDecoration(labelText:'سرفصل',border:OutlineInputBorder()),
          items:accounts.map((a)=>DropdownMenuItem<int>(value:a['id'] as int,child:Text((a['name'] as String)+' • '+level(a),overflow:TextOverflow.ellipsis))).toList(),
          onChanged:(v){
            setState(()=>selectedId=v);
            final existing = budgets.where((b)=>b['account_id']==v).toList();
            amount.text = existing.isEmpty ? '' : existing.first['amount'].toString();
          }),
        const SizedBox(height:8),
        Row(children:[
          Expanded(child:TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'مبلغ به ریال',border:OutlineInputBorder()))),
          const SizedBox(width:8),
          FilledButton(onPressed:save,child:Text(budgets.any((b)=>b['account_id']==selectedId)?'اصلاح':'ذخیره')),
        ]),
        Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:transfer,icon:const Icon(Icons.swap_horiz),label:const Text('انتقال بودجه'))),
        const SizedBox(height:8),
        Row(children:[const Expanded(child:Text('بودجه‌های این ماه',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15))),
          Text(budgets.length.toString()+' سرفصل',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:11))]),
        if(loading) const Padding(padding:EdgeInsets.all(24),child:Center(child:CircularProgressIndicator()))
        else if(budgets.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(22),child:Center(child:Text('برای این ماه بودجه‌ای ثبت نشده است'))))
        else ...budgets.map((b){
          final limit=b['amount'] as int, actual=(b['actual'] as num?)?.toInt()??0;
          final left=limit-actual, percent=limit==0?0.0:actual/limit;
          return Card(margin:const EdgeInsets.only(top:8),child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
            Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(b['account_name'] as String,style:const TextStyle(fontWeight:FontWeight.w900)),
              Text(level(b),style:TextStyle(fontSize:10,color:scheme.onSurfaceVariant)),
            ])),IconButton(onPressed:()=>deleteBudget(b),icon:Icon(Icons.delete_outline,color:scheme.error))]),
            Row(children:[
              Expanded(child:Text('مصوب: '+money.format(limit))),
              Expanded(child:Text('عملکرد: '+money.format(actual))),
              Expanded(child:Text((left>=0?'مانده: ':'اضافه: ')+money.format(left.abs()),style:TextStyle(color:left<0?scheme.error:scheme.onSurface))),
            ]),
            const SizedBox(height:8),
            LinearProgressIndicator(value:percent.clamp(0.0,1.0),color:percent>1?scheme.error:scheme.primary),
            Align(alignment:Alignment.centerLeft,child:Text((percent*100).round().toString()+'٪',style:const TextStyle(fontSize:10))),
          ])));
        }),
        const SizedBox(height:12),
        Text('عبور از سقف بودجه فقط هشدار است و مانع ثبت تراکنش نمی‌شود.',style:TextStyle(fontSize:11,color:scheme.onSurfaceVariant)),
      ]))),
    );
  }
}
