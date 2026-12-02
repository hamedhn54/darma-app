import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late int bankId;
  late String databasePath;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    databasePath = 'loan_test_${DateTime.now().microsecondsSinceEpoch}.db';
    db = DarmaDatabase.forTesting(databasePath: databasePath);
    final raw = await db.database;
    final groupRows = await raw.rawQuery(
        "SELECT id FROM accounts WHERE name='حساب بانکی' AND type='asset'");
    final group = groupRows.single['id'] as int;
    bankId = await db.createAccount(
        name: 'بانک وام آزمایشی',
        type: 'asset',
        parentId: group,
        accountKind: 'bank',
        bankName: 'بانک آزمایش',
        openingBalance: 1000000);
  });
  tearDown(() async => db.close());

  test(
      'new loan increases cash and partial installment payments update balances',
      () async {
    final loanId = await db.createLoan(
        title: 'وام آزمایشی',
        loanKind: 'current',
        principalAmount: 100000,
        totalInterest: 10000,
        installmentAmount: 11000,
        installmentCount: 10,
        period: 'monthly',
        receivedAt: DateTime(2026, 1, 1),
        firstDueDate: DateTime(2026, 2, 1),
        paidInstallments: 0,
        receivingAccountId: bankId);
    var loans = await db.getLoans();
    expect(loans.single['id'], loanId);
    expect(loans.single['remaining_amount'], 110000);
    var accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['name'] == 'وام آزمایشی')['balance'],
        100000);
    final raw = await db.database;
    final loanAccount = (await raw.rawQuery(
            "SELECT id, parent_id FROM accounts WHERE name='وام آزمایشی' AND type='liability'"))
        .single;
    final loanMain = (await raw.rawQuery(
            'SELECT name FROM accounts WHERE id=?', [loanAccount['parent_id']]))
        .single;
    expect(loanMain['name'], 'وام‌ها و تسهیلات');
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 1100000);
    final installment = (await db.getLoanInstallments(loanId)).first;
    await db.payLoanInstallment(
        installmentId: installment['id'] as int,
        financialAccountId: bankId,
        principalAmount: 5000,
        interestAmount: 500,
        feeAmount: 100,
        paidAt: DateTime(2026, 2, 2));
    var installments = await db.getLoanInstallments(loanId);
    expect(installments.first['status'], 'partial');
    expect(installments.first['remaining_amount'], 5500);
    final secondPaymentId = await db.payLoanInstallment(
        installmentId: installment['id'] as int,
        financialAccountId: bankId,
        principalAmount: 5000,
        interestAmount: 500,
        feeAmount: 100,
        paidAt: DateTime(2026, 2, 3));
    await db.addLoanPaymentAttachment(
        paymentId: secondPaymentId,
        fileName: 'رسید-قسط-۲.jpg',
        filePath: '/test/receipt.jpg',
        mimeType: 'image/jpeg');
    final paymentHistory = await db.getLoanPayments(loanId);
    expect(paymentHistory, hasLength(2));
    expect(paymentHistory.first['paid_at'],
        DateTime(2026, 2, 3).toIso8601String());
    expect(paymentHistory.first['fee_amount'], 100);
    expect(await db.getLoanPaymentAttachments(secondPaymentId), hasLength(1));
    installments = await db.getLoanInstallments(loanId);
    expect(installments.first['status'], 'paid');
    loans = await db.getLoans();
    expect(loans.single['remaining_amount'], 99000);
    accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 1088800);
    final docs = await (await db.database).rawQuery(
        'SELECT t.id,SUM(e.debit) AS debit_total,SUM(e.credit) AS credit_total FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id WHERE t.transaction_type IN (\'loan_received\',\'loan_installment_payment\') GROUP BY t.id');
    expect(docs, hasLength(3));
    for (final doc in docs) {
      expect(doc['debit_total'], doc['credit_total']);
    }
    expect(await db.getLoanPayments(loanId), hasLength(2));
    await expectLater(
        db.updateLoan(
          loanId: loanId,
          title: 'وام آزمایشی',
          loanKind: 'current',
          principalAmount: 120000,
          totalInterest: 10000,
          installmentAmount: 13000,
          installmentCount: 10,
          period: 'monthly',
          receivedAt: DateTime(2026, 1, 1),
          firstDueDate: DateTime(2026, 2, 1),
          paidInstallments: 0,
        ),
        throwsStateError);
  });

  test(
      'migration renames the legacy loan liability group without changing loan balances',
      () async {
    final loanId = await db.createLoan(
      title: 'وام قدیمی',
      loanKind: 'existing',
      principalAmount: 60000,
      totalInterest: 6000,
      installmentAmount: 11000,
      installmentCount: 6,
      period: 'monthly',
      receivedAt: DateTime(2025, 1, 1),
      firstDueDate: DateTime(2025, 2, 1),
      paidInstallments: 2,
      lastPaymentDate: DateTime(2025, 3, 1),
    );
    final raw = await db.database;
    final loanBefore = (await db.getLoans()).single;
    final loanAccount = (await raw.query(
      'accounts',
      columns: ['id', 'parent_id'],
      where: "name='وام قدیمی' AND type='liability'",
    ))
        .single;
    await raw.update(
      'accounts',
      {'name': 'وام دریافتی'},
      where: 'id=?',
      whereArgs: [loanAccount['parent_id']],
    );
    await raw.execute('PRAGMA user_version = 19');
    await db.close();

    db = DarmaDatabase.forTesting(databasePath: databasePath);
    final upgraded = await db.database;
    final loanAfter = (await db.getLoans()).single;
    final newParent = (await upgraded.query(
      'accounts',
      columns: ['name'],
      where: 'id=?',
      whereArgs: [loanAccount['parent_id']],
    ))
        .single;
    expect(newParent['name'], 'وام‌ها و تسهیلات');
    expect(loanAfter['id'], loanId);
    expect(loanAfter['remaining_amount'], loanBefore['remaining_amount']);
  });

  test(
      'existing loan does not change cash and records previous installments without cash entries',
      () async {
    await db.createLoan(
        title: 'وام قبلی',
        loanKind: 'existing',
        principalAmount: 60000,
        totalInterest: 6000,
        installmentAmount: 11000,
        installmentCount: 6,
        period: 'monthly',
        receivedAt: DateTime(2025, 1, 1),
        firstDueDate: DateTime(2025, 2, 1),
        paidInstallments: 2,
        lastPaymentDate: DateTime(2025, 3, 1));
    final accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 1000000);
    final loan = (await db.getLoans()).single;
    expect(loan['remaining_amount'], 44000);
    expect(loan['remaining_installments'], 4);
    final installments = await db.getLoanInstallments(loan['id'] as int);
    expect(installments.where((i) => i['status'] == 'paid'), hasLength(2));
    final tx = await (await db.database).query('journal_transactions',
        where: "transaction_type='loan_received'");
    expect(tx, isEmpty);
  });

  test(
      'an existing loan without journal history can be edited and deleted safely',
      () async {
    final loanId = await db.createLoan(
      title: 'وام آزمایشی قابل ویرایش',
      loanKind: 'existing',
      principalAmount: 60000,
      totalInterest: 6000,
      installmentAmount: 11000,
      installmentCount: 6,
      period: 'monthly',
      receivedAt: DateTime(2025, 1, 1),
      firstDueDate: DateTime(2025, 2, 1),
      paidInstallments: 2,
      lastPaymentDate: DateTime(2025, 3, 1),
    );
    var loan = (await db.getLoans()).single;
    await db.updateLoan(
      loanId: loanId,
      title: 'وام اصلاح‌شده',
      loanKind: 'existing',
      principalAmount: 72000,
      totalInterest: 6000,
      installmentAmount: 13000,
      installmentCount: 6,
      period: 'monthly',
      receivedAt: DateTime(2025, 1, 1),
      firstDueDate: DateTime(2025, 4, 1),
      paidInstallments: 2,
      lastPaymentDate: DateTime(2025, 3, 1),
    );
    loan = (await db.getLoans()).single;
    expect(loan['title'], 'وام اصلاح‌شده');
    expect(loan['remaining_amount'], 52000);
    final rows = await db.getLoanInstallments(loanId);
    expect(rows, hasLength(6));
    expect(rows.where((x) => x['status'] == 'paid'), hasLength(2));
    expect(rows.first['due_date'], DateTime(2025, 4, 1).toIso8601String());
    await db.deleteLoan(loanId);
    expect(await db.getLoans(), isEmpty);
    final accountRows = await (await db.database)
        .query('accounts', where: 'name=?', whereArgs: ['وام اصلاح‌شده']);
    expect(accountRows, isEmpty);
  });

  test(
      'an unpaid current loan can be deleted and its initial receipt is reversed',
      () async {
    final loanId = await db.createLoan(
      title: 'وام دارای سند',
      loanKind: 'current',
      principalAmount: 100000,
      totalInterest: 10000,
      installmentAmount: 11000,
      installmentCount: 10,
      period: 'monthly',
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    var accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 1100000);
    await db.deleteLoan(loanId);
    expect(await db.getLoans(), isEmpty);
    accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 1000000);
    final receipts = await (await db.database).query('journal_transactions',
        where: "transaction_type='loan_received'");
    expect(receipts, isEmpty);
    final loanAccounts = await (await db.database)
        .query('accounts', where: "name='وام دارای سند'");
    expect(loanAccounts, isEmpty);
  });

  test(
      'loan analytics aggregates principal, interest, fees and payment count by date range',
      () async {
    final loanId = await db.createLoan(
      title: 'وام تحلیلی',
      loanKind: 'current',
      principalAmount: 100000,
      totalInterest: 10000,
      installmentAmount: 11000,
      installmentCount: 10,
      period: 'monthly',
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    final installment = (await db.getLoanInstallments(loanId)).first;
    await db.payLoanInstallment(
        installmentId: installment['id'] as int,
        financialAccountId: bankId,
        principalAmount: 5000,
        interestAmount: 500,
        feeAmount: 100,
        paidAt: DateTime(2026, 2, 2));
    final report = await db.getLoanAnalytics(
        startDate: DateTime(2026, 2, 1), endDate: DateTime(2026, 2, 28));
    expect(report['principal_paid'], 5000);
    expect(report['interest_paid'], 500);
    expect(report['fees_paid'], 100);
    expect(report['payment_count'], 1);
  });

  test(
      'early payment of a future installment and atomic full settlement close the loan',
      () async {
    final loanId = await db.createLoan(
      title: 'وام تسویه زودهنگام',
      loanKind: 'current',
      principalAmount: 100000,
      totalInterest: 10000,
      installmentAmount: 11000,
      installmentCount: 10,
      period: 'monthly',
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    final installments = await db.getLoanInstallments(loanId);
    // Paying installment 3 before installments 1 and 2 is a valid early payment.
    await db.payLoanInstallment(
      installmentId: installments[2]['id'] as int,
      financialAccountId: bankId,
      principalAmount: 10000,
      interestAmount: 1000,
      paidAt: DateTime(2026, 1, 15),
    );
    var loan = (await db.getLoans()).single;
    expect(loan['remaining_amount'], 99000);
    await db.settleLoanFull(
      loanId: loanId,
      financialAccountId: bankId,
      feeAmount: 200,
      paidAt: DateTime(2026, 1, 16),
    );
    loan = (await db.getLoans()).single;
    expect(loan['status'], 'closed');
    expect(loan['remaining_amount'], 0);
    expect(loan['remaining_installments'], 0);
    final payments = await db.getLoanPayments(loanId);
    expect(payments, hasLength(10));
    expect(
        payments.fold<int>(
            0, (sum, row) => sum + (row['principal_amount'] as int)),
        100000);
    expect(
        payments.fold<int>(
            0, (sum, row) => sum + (row['interest_amount'] as int)),
        10000);
    expect(
        payments.fold<int>(0, (sum, row) => sum + (row['fee_amount'] as int)),
        200);
    final accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 989800);
    final docs = await (await db.database).rawQuery(
        "SELECT t.id, SUM(e.debit) AS debit_total, SUM(e.credit) AS credit_total "
        "FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id "
        "WHERE t.transaction_type='loan_installment_payment' GROUP BY t.id");
    expect(docs, hasLength(10));
    for (final doc in docs) {
      expect(doc['debit_total'], doc['credit_total']);
    }
    await expectLater(
      db.settleLoanFull(loanId: loanId, financialAccountId: bankId),
      throwsStateError,
    );
  });

  test(
      'manual early settlement interest discount reduces interest expense and remains balanced',
      () async {
    final loanId = await db.createLoan(
      title: 'وام با تخفیف دستی',
      loanKind: 'current',
      principalAmount: 100000,
      totalInterest: 10000,
      installmentAmount: 11000,
      installmentCount: 10,
      period: 'monthly',
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    await db.settleLoanFull(
      loanId: loanId,
      financialAccountId: bankId,
      feeAmount: 200,
      interestDiscountAmount: 5000,
      paidAt: DateTime(2026, 1, 20),
    );
    final loan = (await db.getLoans()).single;
    expect(loan['status'], 'closed');
    expect(loan['remaining_amount'], 0);
    final payments = await db.getLoanPayments(loanId);
    expect(
        payments.fold<int>(
            0, (sum, row) => sum + (row['interest_amount'] as int)),
        5000);
    expect(
        payments.fold<int>(
            0,
            (sum, row) =>
                sum + ((row['interest_discount_amount'] as int?) ?? 0)),
        5000);
    expect(
        payments.fold<int>(0, (sum, row) => sum + (row['fee_amount'] as int)),
        200);
    final accounts = await db.getAccountSummaries();
    expect(accounts.singleWhere((a) => a['id'] == bankId)['balance'], 994800);
    final docs = await (await db.database).rawQuery(
        "SELECT SUM(e.debit) AS debit_total, SUM(e.credit) AS credit_total "
        "FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id "
        "WHERE t.transaction_type='loan_installment_payment' GROUP BY t.id");
    expect(docs, hasLength(10));
    for (final doc in docs) {
      expect(doc['debit_total'], doc['credit_total']);
    }
    await expectLater(
      db.settleLoanFull(loanId: loanId, financialAccountId: bankId),
      throwsStateError,
    );
  });

  test(
      'installment plan can vary amounts while preserving total principal and interest',
      () async {
    final loanId = await db.createLoan(
      title: 'وام اقساط منعطف',
      loanKind: 'current',
      principalAmount: 100000,
      totalInterest: 10000,
      installmentAmount: 11000,
      installmentCount: 10,
      period: 'monthly',
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    final rows = await db.getLoanInstallments(loanId);
    await db.updateLoanInstallmentPlan(
      installmentId: rows.first['id'] as int,
      principalAmount: 15000,
      interestAmount: 500,
      dueDate: DateTime(2026, 2, 10),
    );
    final updated = await db.getLoanInstallments(loanId);
    expect(updated.first['principal_due'], 15000);
    expect(updated.first['interest_due'], 500);
    expect(
        updated.first['due_date'], DateTime(2026, 2, 10, 12).toIso8601String());
    expect(
        updated.fold<int>(0, (sum, row) => sum + (row['principal_due'] as int)),
        100000);
    expect(
        updated.fold<int>(0, (sum, row) => sum + (row['interest_due'] as int)),
        10000);
    expect(updated.last['principal_due'], 5000);
    expect(updated.last['interest_due'], 1500);
  });

  test(
      'deleting a loan payment restores the installment, loan status and cash balance',
      () async {
    final loanId = await db.createLoan(
      title: 'وام برای آزمون حذف پرداخت',
      loanKind: 'current',
      principalAmount: 100000,
      totalInterest: 10000,
      installmentAmount: 11000,
      installmentCount: 10,
      period: 'monthly',
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    final installment = (await db.getLoanInstallments(loanId)).first;
    final paymentId = await db.payLoanInstallment(
      installmentId: installment['id'] as int,
      financialAccountId: bankId,
      principalAmount: 5000,
      interestAmount: 500,
      feeAmount: 100,
      paidAt: DateTime(2026, 2, 2),
    );
    expect((await db.getLoans()).single['remaining_amount'], 104500);

    await db.deleteLoanPayment(paymentId);
    final loan = (await db.getLoans()).single;
    expect(loan['remaining_amount'], 110000);
    expect(loan['status'], 'active');
    expect(loan['paid_installment_count'], 0);
    expect(loan['last_payment_date'], isNull);
    final restored = (await db.getLoanInstallments(loanId)).first;
    expect(restored['status'], 'pending');
    expect(restored['paid_principal'], 0);
    expect(restored['paid_interest'], 0);
    expect(await db.getLoanPayments(loanId), isEmpty);
    expect(
        (await db.getAccountSummaries())
            .singleWhere((a) => a['id'] == bankId)['balance'],
        1100000);

    await db.deleteLoan(loanId);
    expect(await db.getLoans(), isEmpty);
    expect(
        (await db.getAccountSummaries())
            .singleWhere((a) => a['id'] == bankId)['balance'],
        1000000);
  });

  test('daily loan plans honor the configured day interval', () async {
    final loanId = await db.createLoan(
      title: 'وام روزانه آزمایشی',
      loanKind: 'current',
      principalAmount: 300,
      totalInterest: 0,
      installmentAmount: 100,
      installmentCount: 3,
      period: 'daily',
      periodInterval: 2,
      receivedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 1, 10),
      paidInstallments: 0,
      receivingAccountId: bankId,
    );
    final installments = await db.getLoanInstallments(loanId);
    expect(
        installments.map((i) => (i['due_date'] as String).substring(0, 10)), [
      '2026-01-10',
      '2026-01-12',
      '2026-01-14',
    ]);
  });
}
