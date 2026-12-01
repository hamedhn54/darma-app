import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';

String _faDigits(String value) {
  const digits = '۰۱۲۳۴۵۶۷۸۹';
  return value.replaceAllMapped(RegExp(r'[0-9]'), (m) => digits[int.parse(m[0]!)]);
}

String _jalaliLabel(DateTime date) {
  final j = Jalali.fromDateTime(date);
  return '${_faDigits(j.year.toString())}/${_faDigits(j.month.toString().padLeft(2,'0'))}/${_faDigits(j.day.toString().padLeft(2,'0'))}';
}

class FinancialCalendarPage extends StatefulWidget {
  const FinancialCalendarPage({super.key});
  @override
  State<FinancialCalendarPage> createState() => _FinancialCalendarPageState();
}

class _FinancialCalendarPageState extends State<FinancialCalendarPage> {
  Jalali month = Jalali.now();
  DateTime selected = DateTime.now();
  bool loading = true;
  List<Map<String,Object?>> events = [];
  final money = NumberFormat('#,###', 'en_US');
  static const monthNames = ['فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور','مهر','آبان','آذر','دی','بهمن','اسفند'];
  static const weekdays = ['ش','ی','د','س','چ','پ','ج'];

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    setState(() => loading = true);
    final start = Jalali(month.year,month.month,1).toDateTime();
    final next = month.month == 12 ? Jalali(month.year+1,1,1).toDateTime() : Jalali(month.year,month.month+1,1).toDateTime();
    final rows = await DarmaDatabase.instance.getFinancialCalendarEvents(startDate:start,endDate:next.subtract(const Duration(days:1)));
    if (!mounted) return;
    setState(() { events = rows; loading = false; });
  }

  void shift(int delta) {
    var year = month.year;
    var monthNumber = month.month + delta;
    while (monthNumber < 1) { monthNumber += 12; year--; }
    while (monthNumber > 12) { monthNumber -= 12; year++; }
    final value = Jalali(year, monthNumber, 1);
    setState(() { month = value; selected = Jalali(value.year,value.month,1).toDateTime(); });
    load();
  }

  List<Map<String,Object?>> get selectedEvents => events.where((e) {
    final date = DateTime.tryParse(e['event_date'] as String? ?? '');
    return date != null && date.year == selected.year && date.month == selected.month && date.day == selected.day;
  }).toList();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final firstWeekday = (Jalali(month.year,month.month,1).toDateTime().weekday + 1) % 7;
    final days = month.monthLength;
    final cells = ((firstWeekday + days + 6) ~/ 7) * 7;
    return Directionality(textDirection:ui.TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:const Text('تقویم مالی')),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
          Row(children:[
            IconButton(onPressed:()=>shift(-1),icon:const Icon(Icons.chevron_right)),
            Expanded(child:Center(child:Text('${monthNames[month.month-1]} ${_faDigits(month.year.toString())}',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17)))),
            IconButton(onPressed:()=>shift(1),icon:const Icon(Icons.chevron_left)),
            TextButton(onPressed:(){final now=Jalali.now();setState((){month=now;selected=now.toDateTime();});load();},child:const Text('امروز')),
          ]),
          const SizedBox(height:8),
          Row(children:weekdays.map((d)=>Expanded(child:Center(child:Text(d,style:TextStyle(color:scheme.onSurfaceVariant,fontSize:11,fontWeight:FontWeight.w700))))).toList()),
          const SizedBox(height:8),
          GridView.builder(
            shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
            itemCount:cells,
            gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:7,mainAxisSpacing:5,crossAxisSpacing:5,childAspectRatio:1.05),
            itemBuilder:(context,index){
              final day=index-firstWeekday+1;
              if(day<1||day>days)return const SizedBox.shrink();
              final date=Jalali(month.year,month.month,day).toDateTime();
              final hasEvent=events.any((e){final d=DateTime.tryParse(e['event_date'] as String? ?? '');return d!=null&&d.year==date.year&&d.month==date.month&&d.day==date.day;});
              final active=selected.year==date.year&&selected.month==date.month&&selected.day==date.day;
              return InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>setState(()=>selected=date),child:Container(
                decoration:BoxDecoration(color:active?scheme.primary.withValues(alpha:.18):null,borderRadius:BorderRadius.circular(12),border:Border.all(color:active?scheme.primary:scheme.outline.withValues(alpha:.25))),
                child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                  Text(_faDigits(day.toString()),style:TextStyle(fontWeight:active?FontWeight.w900:FontWeight.w500,color:active?scheme.primary:null)),
                  const SizedBox(height:3),
                  if(hasEvent)Container(width:5,height:5,decoration:BoxDecoration(color:scheme.tertiary,shape:BoxShape.circle)),
                ]),
              ));
            },
          ),
        ]))),
        const SizedBox(height:12),
        Row(children:[
          Expanded(child:Text('رویدادهای ${_jalaliLabel(selected)}',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:15))),
          Text('${_faDigits(selectedEvents.length.toString())} رویداد',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:11)),
        ]),
        if(loading)const Padding(padding:EdgeInsets.all(28),child:Center(child:CircularProgressIndicator()))
        else if(selectedEvents.isEmpty)const Padding(padding:EdgeInsets.all(28),child:Center(child:Text('برای این روز رویداد مالی ثبت نشده است')))
        else ...selectedEvents.map((e){
          final type=e['event_type'] as String? ?? '';
          final direction=e['direction'] as String? ?? '';
          final isIncome=direction=='income'||direction=='receivable';
          final isDone=e['event_status']=='انجام‌شده';
          final color=isDone?scheme.tertiary:isIncome?Colors.green:scheme.error;
          final date=DateTime.tryParse(e['event_date'] as String? ?? '');
          return Card(child:ListTile(
            leading:CircleAvatar(backgroundColor:color.withValues(alpha:.12),child:Icon(type=='transaction'?Icons.receipt_long_outlined:type.contains('installment')?Icons.event_repeat_outlined:Icons.people_outline,color:color)),
            title:Text(e['title'] as String? ?? 'رویداد مالی',style:const TextStyle(fontWeight:FontWeight.w700,fontSize:12)),
            subtitle:Text('${date==null?'':_jalaliLabel(date)} • ${e['event_status'] ?? ''}',style:TextStyle(fontSize:10,color:scheme.onSurfaceVariant)),
            trailing:Text('${money.format((e['amount'] as num?)?.toInt()??0)} ریال',style:TextStyle(fontSize:10,fontWeight:FontWeight.w800,color:color)),
          ));
        }),
        const SizedBox(height:18),
        Text('رویدادهای این تقویم از تراکنش‌ها، اقساط وام، خریدهای اعتباری و سررسید اشخاص استخراج می‌شوند.',style:TextStyle(fontSize:10,color:scheme.onSurfaceVariant,height:1.7)),
      ]),
    ));
  }
}

class FinancialGoalsPage extends StatefulWidget {
  const FinancialGoalsPage({super.key});
  @override
  State<FinancialGoalsPage> createState()=>_FinancialGoalsPageState();
}

class _FinancialGoalsPageState extends State<FinancialGoalsPage> {
  List<Map<String,Object?>> goals=[];
  List<Map<String,Object?>> accounts=[];
  bool loading=true;
  final money=NumberFormat('#,###','en_US');
  @override
  void initState(){super.initState();load();}
  Future<void> load() async {
    setState(()=>loading=true);
    final values=await Future.wait([
      DarmaDatabase.instance.getFinancialGoals(),
      DarmaDatabase.instance.getTransactionAccounts('asset'),
    ]);
    if(!mounted)return;
    setState((){goals=values[0];accounts=values[1].where((a)=>(a['child_count'] as num?)?.toInt()==0).toList();loading=false;});
  }
  void message(String value)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value)));

  Future<void> editGoal({Map<String,Object?>? goal}) async {
    final title=TextEditingController(text:goal?['title'] as String? ?? '');
    final amount=TextEditingController(text:goal==null?'':(goal['target_amount'] as num).toInt().toString());
    final progress=TextEditingController(text:goal==null?'0':(goal['manual_progress'] as num).toInt().toString());
    final note=TextEditingController(text:goal?['note'] as String? ?? '');
    DateTime? date=DateTime.tryParse(goal?['target_date'] as String? ?? '');
    int? accountId=goal?['account_id'] as int?;
    final formKey=GlobalKey<FormState>();
    final saved=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(
      title:Text(goal==null?'هدف مالی جدید':'ویرایش هدف مالی'),
      content:SizedBox(width:420,child:SingleChildScrollView(child:Form(key:formKey,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:title,decoration:const InputDecoration(labelText:'عنوان هدف'),validator:(v)=>v==null||v.trim().isEmpty?'عنوان را وارد کنید':null),
        const SizedBox(height:10),
        TextFormField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'مبلغ هدف (ریال)'),validator:(v)=>(int.tryParse((v??'').replaceAll(',',''))??0)<=0?'مبلغ معتبر وارد کنید':null),
        const SizedBox(height:10),
        DropdownButtonFormField<int?>(value:accountId,decoration:const InputDecoration(labelText:'حساب پس‌انداز (اختیاری)'),items:[const DropdownMenuItem<int?>(value:null,child:Text('بدون اتصال به حساب')),...accounts.map((a)=>DropdownMenuItem<int?>(value:a['id'] as int,child:Text(a['name'] as String)))],onChanged:(v)=>setDialog(()=>accountId=v)),
        if(accountId==null)TextFormField(controller:progress,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'پیشرفت فعلی (ریال)')),
        const SizedBox(height:10),
        OutlinedButton.icon(onPressed:()async{final picked=await showDatePicker(context:ctx,initialDate:date??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));if(picked!=null)setDialog(()=>date=picked);},icon:const Icon(Icons.event),label:Text(date==null?'تعیین مهلت هدف':_jalaliLabel(date!))),
        TextFormField(controller:note,decoration:const InputDecoration(labelText:'یادداشت (اختیاری)')),
      ])))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('انصراف')),FilledButton(onPressed:(){if(formKey.currentState!.validate())Navigator.pop(ctx,true);},child:const Text('ذخیره'))],
    )));
    if(saved==true){
      try{
        final target=int.parse(amount.text.replaceAll(',','').replaceAll('٬',''));
        final current=int.tryParse(progress.text.replaceAll(',','').replaceAll('٬',''))??0;
        if(goal==null){
          await DarmaDatabase.instance.createFinancialGoal(title:title.text,targetAmount:target,targetDate:date,accountId:accountId,manualProgress:current,note:note.text);
        }else{
          await DarmaDatabase.instance.updateFinancialGoal(goalId:goal['id'] as int,title:title.text,targetAmount:target,targetDate:date,accountId:accountId,manualProgress:current,note:note.text);
        }
        await load();
      }catch(e){message(e.toString().replaceFirst('Bad state: ',''));}
    }
    title.dispose();amount.dispose();progress.dispose();note.dispose();
  }

  Future<void> changeStatus(Map<String,Object?> goal,String status) async {
    await DarmaDatabase.instance.setFinancialGoalStatus(goal['id'] as int,status);await load();
  }

  Future<void> deleteGoal(Map<String,Object?> goal) async {
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('حذف هدف'),content:Text('هدف «${goal['title']}» حذف شود؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))]));
    if(ok==true){await DarmaDatabase.instance.deleteFinancialGoal(goal['id'] as int);await load();}
  }

  @override
  Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final active=goals.where((g)=>g['status']=='active').toList();
    final totalTarget=active.fold<int>(0,(s,g)=>s+(g['target_amount'] as num).toInt());
    final totalProgress=active.fold<int>(0,(s,g)=>s+(g['current_progress'] as num).toInt());
    return Directionality(textDirection:ui.TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:const Text('اهداف مالی'),actions:[IconButton(onPressed:()=>editGoal(),icon:const Icon(Icons.add))]),
      floatingActionButton:FloatingActionButton.extended(onPressed:()=>editGoal(),icon:const Icon(Icons.add),label:const Text('هدف جدید')),
      body:loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('نمای کلی اهداف فعال',style:TextStyle(fontWeight:FontWeight.w900)),
          const SizedBox(height:10),
          Text('پیشرفت ${money.format(totalProgress)} از ${money.format(totalTarget)} ریال',style:const TextStyle(fontWeight:FontWeight.w700,fontSize:12)),
          const SizedBox(height:8),
          LinearProgressIndicator(value:totalTarget==0?0:(totalProgress/totalTarget).clamp(0,1).toDouble(),minHeight:7),
          const SizedBox(height:6),
          Text('${active.length} هدف فعال',style:TextStyle(fontSize:10,color:scheme.onSurfaceVariant)),
        ]))),
        if(goals.isEmpty)const Padding(padding:EdgeInsets.all(32),child:Center(child:Text('هنوز هدف مالی ثبت نشده است')))
        else ...goals.map((g){
          final target=(g['target_amount'] as num).toInt();
          final current=(g['current_progress'] as num).toInt();
          final ratio=target==0?0.0:current/target;
          final status=g['status'] as String;
          final date=DateTime.tryParse(g['target_date'] as String? ?? '');
          return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[Expanded(child:Text(g['title'] as String,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:14))),PopupMenuButton<String>(onSelected:(v){if(v=='edit')editGoal(goal:g);if(v=='pause')changeStatus(g,'paused');if(v=='resume')changeStatus(g,'active');if(v=='complete')changeStatus(g,'completed');if(v=='delete')deleteGoal(g);},itemBuilder:(_)=>[
              const PopupMenuItem(value:'edit',child:Text('ویرایش')),
              if(status=='active')const PopupMenuItem(value:'pause',child:Text('توقف موقت')),
              if(status=='paused')const PopupMenuItem(value:'resume',child:Text('فعال‌سازی')),
              if(status!='completed')const PopupMenuItem(value:'complete',child:Text('تکمیل هدف')),
              const PopupMenuItem(value:'delete',child:Text('حذف')),
            ])]),
            Text('${money.format(current)} از ${money.format(target)} ریال',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:11)),
            const SizedBox(height:8),
            LinearProgressIndicator(value:ratio.clamp(0,1).toDouble(),minHeight:7,color:status=='completed'?scheme.tertiary:scheme.primary),
            const SizedBox(height:7),
            Row(children:[Expanded(child:Text('${(ratio*100).toStringAsFixed(1)}٪ تحقق • ${g['account_name'] as String? ?? 'پیشرفت دستی'}',style:const TextStyle(fontSize:10))),if(date!=null)Text('مهلت: ${_jalaliLabel(date)}',style:const TextStyle(fontSize:10))]),
            if(status!='active')Padding(padding:const EdgeInsets.only(top:6),child:Text(status=='paused'?'متوقف‌شده':'تکمیل‌شده',style:TextStyle(color:scheme.tertiary,fontSize:10,fontWeight:FontWeight.w700))),
          ])));
        }),
      ])),
    ));
  }
}
