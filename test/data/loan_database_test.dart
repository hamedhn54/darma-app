import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late int bankId;
  setUpAll(() { sqfliteFfiInit(); databaseFactory = databaseFactoryFfi; });
  setUp(() async {
    db = DarmaDatabase.forTesting(databasePath: 'loan_test_' + DateTime.now().microsecondsSinceEpoch.toString() + '.db');
    final raw = await db.database;
    final groupRows = await raw.rawQuery("SELECT id FROM accounts WHERE name='حساب بانکی' AND type='asset'");
    final group = groupRows.single['id'] as int;
    bankId = await db.createAccount(name:'بانک وام آزمایشی',type:'asset',parentId:group,accountKind:'bank',bankName:'بانک آزمایش',openingBalance:1000000);
  });
  tearDown(() async => db.close());

  test('new loan increases cash and partial installment payments update balances', () async {
    final loanId = await db.createLoan(title:'وام آزمایشی',loanKind:'current',principalAmount:100000,totalInterest:10000,installmentAmount:11000,installmentCount:10,period:'monthly',receivedAt:DateTime(2026,1,1),firstDueDate:DateTime(2026,2,1),paidInstallments:0,receivingAccountId:bankId);
    var loans=await db.getLoans();
    expect(loans.single['id'],loanId);
    expect(loans.single['remaining_amount'],110000);
    var accounts=await db.getAccountSummaries();
    expect(accounts.singleWhere((a)=>a['name']=='وام آزمایشی')['balance'],100000);
    expect(accounts.singleWhere((a)=>a['id']==bankId)['balance'],1100000);
    final installment=(await db.getLoanInstallments(loanId)).first;
    await db.payLoanInstallment(installmentId:installment['id'] as int,financialAccountId:bankId,principalAmount:5000,interestAmount:500,feeAmount:100,paidAt:DateTime(2026,2,2));
    var installments=await db.getLoanInstallments(loanId);
    expect(installments.first['status'],'partial');
    expect(installments.first['remaining_amount'],5500);
    await db.payLoanInstallment(installmentId:installment['id'] as int,financialAccountId:bankId,principalAmount:5000,interestAmount:500,feeAmount:100,paidAt:DateTime(2026,2,3));
    installments=await db.getLoanInstallments(loanId);
    expect(installments.first['status'],'paid');
    loans=await db.getLoans();
    expect(loans.single['remaining_amount'],99000);
    accounts=await db.getAccountSummaries();
    expect(accounts.singleWhere((a)=>a['id']==bankId)['balance'],1088800);
    final docs=await (await db.database).rawQuery('SELECT t.id,SUM(e.debit) AS debit_total,SUM(e.credit) AS credit_total FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id WHERE t.transaction_type IN (\'loan_received\',\'loan_installment_payment\') GROUP BY t.id');
    expect(docs,hasLength(3));
    for(final doc in docs){expect(doc['debit_total'],doc['credit_total']);}
    expect(await db.getLoanPayments(loanId),hasLength(2));
  });

  test('existing loan does not change cash and records previous installments without cash entries', () async {
    await db.createLoan(title:'وام قبلی',loanKind:'existing',principalAmount:60000,totalInterest:6000,installmentAmount:11000,installmentCount:6,period:'monthly',receivedAt:DateTime(2025,1,1),firstDueDate:DateTime(2025,2,1),paidInstallments:2,lastPaymentDate:DateTime(2025,3,1));
    final accounts=await db.getAccountSummaries();
    expect(accounts.singleWhere((a)=>a['id']==bankId)['balance'],1000000);
    final loan=(await db.getLoans()).single;
    expect(loan['remaining_amount'],44000);
    expect(loan['remaining_installments'],4);
    final installments=await db.getLoanInstallments(loan['id'] as int);
    expect(installments.where((i)=>i['status']=='paid'),hasLength(2));
    final tx=await (await db.database).query('journal_transactions',where:"transaction_type='loan_received'");
    expect(tx,isEmpty);
  });
}
