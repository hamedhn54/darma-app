import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late int bankId;
  late int expenseId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = DarmaDatabase.forTesting(
      databasePath:
          'credit_purchase_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    final raw = await db.database;
    final bankGroup = Sqflite.firstIntValue(await raw.rawQuery(
        "SELECT id FROM accounts WHERE name='حساب بانکی' AND type='asset'"));
    bankId = await db.createAccount(
      name: 'بانک خرید اعتباری',
      type: 'asset',
      parentId: bankGroup!,
      accountKind: 'bank',
      bankName: 'بانک آزمایش',
      openingBalance: 1000000,
    );
    expenseId = Sqflite.firstIntValue(await raw.rawQuery(
        "SELECT id FROM accounts WHERE name='سوپرمارکت' AND type='expense'"))!;
  });

  tearDown(() async => db.close());

  test(
      'credit purchase recognizes expense immediately and creates platform liability and installments',
      () async {
    final platformId = await db.createCreditPlatform(name: 'تارا');
    final purchaseId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید آزمایشی',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 3,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 10),
      firstDueDate: DateTime(2026, 2, 10),
    );
    final purchases = await db.getCreditPurchases();
    expect(purchases.single['id'], purchaseId);
    expect(purchases.single['remaining_amount'], 100000);
    expect(purchases.single['paid_amount'], 0);
    final installments = await db.getCreditPurchaseInstallments();
    expect(installments, hasLength(3));
    expect(
        installments.map((e) => e['amount']).toList(), [33333, 33333, 33334]);
    final platforms = await db.getCreditPlatforms();
    expect(platforms.single['name'], 'تارا');
    expect(platforms.single['remaining_amount'], 100000);
    final raw = await db.database;
    final document = await raw.rawQuery('''
      SELECT t.id, SUM(e.debit) AS debits, SUM(e.credit) AS credits
      FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id
      WHERE t.transaction_type='credit_purchase' GROUP BY t.id
    ''');
    expect(document, hasLength(1));
    expect(document.single['debits'], 100000);
    expect(document.single['credits'], 100000);
    final report = await db.getFinancialReport(
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 1, 11),
    );
    expect(report['expense'], 100000);
    final bank =
        (await db.getAccountSummaries()).singleWhere((a) => a['id'] == bankId);
    expect(bank['balance'], 1000000);
  });

  test(
      'custom installment amounts and dates are saved exactly and must sum to purchase amount',
      () async {
    final platformId = await db.createCreditPlatform(name: 'اعتبار آزمایشی');
    final plan = [
      {'amount': 20000, 'due_date': DateTime(2026, 3, 5)},
      {'amount': 30000, 'due_date': DateTime(2026, 4, 20)},
      {'amount': 50000, 'due_date': DateTime(2026, 6, 1)},
    ];
    final purchaseId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'اقساط سفارشی',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 3,
      period: 'monthly',
      purchasedAt: DateTime(2026, 2, 1),
      firstDueDate: DateTime(2026, 3, 5),
      installmentPlan: plan,
    );
    final rows = await db.getCreditPurchaseInstallments(purchaseId: purchaseId);
    expect(rows.map((e) => e['amount']).toList(), [20000, 30000, 50000]);
    expect(rows.map((e) => e['due_date'].toString().substring(0, 10)).toList(),
        ['2026-03-05', '2026-04-20', '2026-06-01']);
    await expectLater(
      db.createCreditPurchase(
        platformId: platformId,
        title: 'مجموع اشتباه',
        purchaseAmount: 100000,
        categoryAccountId: expenseId,
        installmentCount: 3,
        period: 'monthly',
        purchasedAt: DateTime(2026, 2, 1),
        firstDueDate: DateTime(2026, 3, 5),
        installmentPlan: [
          {'amount': 20000, 'due_date': DateTime(2026, 3, 5)},
          {'amount': 30000, 'due_date': DateTime(2026, 4, 5)},
          {'amount': 40000, 'due_date': DateTime(2026, 5, 5)},
        ],
      ),
      throwsArgumentError,
    );
  });

  test(
      'one payment can settle multiple installments and partial payments preserve balances',
      () async {
    final platformId = await db.createCreditPlatform(name: 'دیجی‌پی');
    final purchaseId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید چند قسطی',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 3,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    await db.payCreditPurchase(
      purchaseId: purchaseId,
      amount: 70000,
      financialAccountId: bankId,
      feeAmount: 500,
      paidAt: DateTime(2026, 2, 2),
    );
    var installments = await db.getCreditPurchaseInstallments();
    expect(installments.where((e) => e['status'] == 'paid'), hasLength(2));
    expect(installments.where((e) => e['status'] == 'partial'), hasLength(1));
    var purchases = await db.getCreditPurchases();
    expect(purchases.single['remaining_amount'], 30000);
    expect(purchases.single['status'], 'partial');
    final paymentHistory = await db.getCreditPurchasePayments(purchaseId);
    expect(paymentHistory, hasLength(1));
    expect(paymentHistory.single['amount'], 70000);
    expect(paymentHistory.single['fee_amount'], 500);
    await db.payCreditPurchase(
      purchaseId: purchaseId,
      amount: 30000,
      financialAccountId: bankId,
      paidAt: DateTime(2026, 3, 2),
    );
    purchases = await db.getCreditPurchases();
    expect(purchases.single['remaining_amount'], 0);
    expect(purchases.single['status'], 'settled');
    installments = await db.getCreditPurchaseInstallments();
    expect(installments.every((e) => e['status'] == 'paid'), isTrue);
    final bank =
        (await db.getAccountSummaries()).singleWhere((a) => a['id'] == bankId);
    expect(bank['balance'], 899500);
    final raw = await db.database;
    final docs = await raw.rawQuery('''
      SELECT t.id, SUM(e.debit) AS debits, SUM(e.credit) AS credits
      FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id
      WHERE t.transaction_type IN ('credit_purchase','credit_purchase_payment')
      GROUP BY t.id
    ''');
    expect(docs, hasLength(3));
    for (final doc in docs) {
      expect(doc['debits'], doc['credits']);
    }
  });

  test(
      'batch payment settles selected installments across purchases from one account atomically',
      () async {
    final platformId = await db.createCreditPlatform(name: 'پرداخت گروهی');
    final firstPurchase = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید گروهی اول',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    final secondPurchase = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید گروهی دوم',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 2),
      firstDueDate: DateTime(2026, 2, 2),
    );

    await db.payCreditPurchase(
      purchaseId: firstPurchase,
      amount: 10000,
      financialAccountId: bankId,
      paidAt: DateTime(2026, 2, 3),
    );
    final installments = await db.getCreditPurchaseInstallments();
    final firstSelected = installments.singleWhere(
      (row) =>
          row['purchase_id'] == firstPurchase && row['installment_no'] == 1,
    );
    final secondSelected = installments.singleWhere(
      (row) =>
          row['purchase_id'] == secondPurchase && row['installment_no'] == 1,
    );

    final paymentDocuments = await db.payCreditPurchaseInstallments(
      installmentIds: [
        firstSelected['id'] as int,
        secondSelected['id'] as int,
      ],
      financialAccountId: bankId,
      paidAt: DateTime(2026, 2, 4),
    );
    expect(paymentDocuments, 2);

    final refreshed = await db.getCreditPurchaseInstallments();
    expect(
      refreshed
          .where((row) =>
              (row['purchase_id'] == firstPurchase ||
                  row['purchase_id'] == secondPurchase) &&
              row['installment_no'] == 1)
          .every((row) => row['status'] == 'paid'),
      isTrue,
    );
    expect(
      refreshed
          .where((row) =>
              (row['purchase_id'] == firstPurchase ||
                  row['purchase_id'] == secondPurchase) &&
              row['installment_no'] == 2)
          .every((row) => row['status'] == 'pending'),
      isTrue,
    );

    final purchases = await db.getCreditPurchases();
    final first = purchases.singleWhere((row) => row['id'] == firstPurchase);
    final second = purchases.singleWhere((row) => row['id'] == secondPurchase);
    expect(first['paid_amount'], 50000);
    expect(first['remaining_amount'], 50000);
    expect(first['status'], 'partial');
    expect(second['paid_amount'], 50000);
    expect(second['remaining_amount'], 50000);
    expect(second['status'], 'partial');

    final bank = (await db.getAccountSummaries())
        .singleWhere((row) => row['id'] == bankId);
    expect(bank['balance'], 900000);

    final raw = await db.database;
    final docs = await raw.rawQuery(
      "SELECT id FROM journal_transactions WHERE transaction_type='credit_purchase_payment'",
    );
    expect(docs, hasLength(3));
    for (final document in docs) {
      final totals = await raw.rawQuery(
        'SELECT SUM(debit) AS debit, SUM(credit) AS credit FROM journal_entries WHERE transaction_id=?',
        [document['id']],
      );
      expect(totals.single['debit'], totals.single['credit']);
    }
  });

  test(
      'batch installment payment rejects installments from different platforms atomically',
      () async {
    final firstPlatform = await db.createCreditPlatform(name: 'تارا');
    final secondPlatform = await db.createCreditPlatform(name: 'اسنپ‌پی');
    final firstPurchase = await db.createCreditPurchase(
      platformId: firstPlatform,
      title: 'خرید تارا',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    final secondPurchase = await db.createCreditPurchase(
      platformId: secondPlatform,
      title: 'خرید اسنپ‌پی',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 2),
      firstDueDate: DateTime(2026, 2, 2),
    );
    final installments = await db.getCreditPurchaseInstallments();
    final firstInstallment = installments.singleWhere(
      (row) =>
          row['purchase_id'] == firstPurchase && row['installment_no'] == 1,
    );
    final secondInstallment = installments.singleWhere(
      (row) =>
          row['purchase_id'] == secondPurchase && row['installment_no'] == 1,
    );

    await expectLater(
      db.payCreditPurchaseInstallments(
        installmentIds: [
          firstInstallment['id'] as int,
          secondInstallment['id'] as int,
        ],
        financialAccountId: bankId,
        paidAt: DateTime(2026, 2, 3),
      ),
      throwsStateError,
    );

    final refreshed = await db.getCreditPurchaseInstallments();
    expect(
      refreshed
          .where((row) =>
              row['purchase_id'] == firstPurchase ||
              row['purchase_id'] == secondPurchase)
          .every((row) => row['paid_amount'] == 0),
      isTrue,
    );
    final purchases = await db.getCreditPurchases();
    expect(purchases.every((row) => row['paid_amount'] == 0), isTrue);
    final bank = (await db.getAccountSummaries())
        .singleWhere((row) => row['id'] == bankId);
    expect(bank['balance'], 1000000);
    final raw = await db.database;
    final docs = await raw.rawQuery(
      "SELECT id FROM journal_transactions WHERE transaction_type='credit_purchase_payment'",
    );
    expect(docs, isEmpty);
  });

  test(
      'purchase edit and delete are blocked after a payment; unpaid purchase can be removed',
      () async {
    final platformId = await db.createCreditPlatform(name: 'اسنپ‌پی');
    final purchaseId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید بدون پرداخت',
      purchaseAmount: 50000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    await db.updateCreditPurchase(
      purchaseId: purchaseId,
      platformId: platformId,
      title: 'خرید ویرایش‌شده',
      purchaseAmount: 60000,
      categoryAccountId: expenseId,
      installmentCount: 3,
      period: 'weekly',
      purchasedAt: DateTime(2026, 1, 2),
      firstDueDate: DateTime(2026, 2, 2),
    );
    expect((await db.getCreditPurchaseInstallments()), hasLength(3));
    await db.deleteCreditPurchase(purchaseId);
    expect(await db.getCreditPurchases(), isEmpty);

    final secondId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید پرداخت‌شده',
      purchaseAmount: 40000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    await db.payCreditPurchase(
      purchaseId: secondId,
      amount: 10000,
      financialAccountId: bankId,
    );
    await expectLater(db.deleteCreditPurchase(secondId), throwsStateError);
    await expectLater(
      db.updateCreditPurchase(
        purchaseId: secondId,
        platformId: platformId,
        title: 'ویرایش غیرمجاز',
        purchaseAmount: 50000,
        categoryAccountId: expenseId,
        installmentCount: 2,
        period: 'monthly',
        purchasedAt: DateTime(2026, 1, 1),
        firstDueDate: DateTime(2026, 2, 1),
      ),
      throwsStateError,
    );
  });
  test(
      'deleting a credit payment restores installment allocations and cash balance',
      () async {
    final platformId = await db.createCreditPlatform(name: 'اعتبار قابل برگشت');
    final purchaseId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید برای آزمون حذف پرداخت',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 3,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    final firstPayment = await db.payCreditPurchase(
      purchaseId: purchaseId,
      amount: 70000,
      financialAccountId: bankId,
      feeAmount: 500,
    );
    await db.payCreditPurchase(
      purchaseId: purchaseId,
      amount: 30000,
      financialAccountId: bankId,
    );
    expect((await db.getCreditPurchases()).single['remaining_amount'], 0);

    await db.deleteCreditPurchasePayment(firstPayment);
    final purchase = (await db.getCreditPurchases()).single;
    expect(purchase['remaining_amount'], 70000);
    expect(purchase['paid_amount'], 30000);
    expect(purchase['status'], 'partial');
    expect(await db.getCreditPurchasePayments(purchaseId), hasLength(1));
    final installments =
        await db.getCreditPurchaseInstallments(purchaseId: purchaseId);
    expect(installments.where((row) => row['status'] == 'paid'), isEmpty);
    expect(
        installments.where((row) => row['status'] == 'partial'), hasLength(1));
    final bank =
        (await db.getAccountSummaries()).singleWhere((a) => a['id'] == bankId);
    expect(bank['balance'], 970000);
  });

  test('platform credit limit decreases with purchases, is restored by payments, and can be increased', () async {
    final platformId = await db.createCreditPlatform(
      name: 'سقف اعتبار آزمایشی',
      initialCreditLimit: 150000,
    );
    final purchaseId = await db.createCreditPurchase(
      platformId: platformId,
      title: 'خرید در محدوده اعتبار',
      purchaseAmount: 100000,
      categoryAccountId: expenseId,
      installmentCount: 2,
      period: 'monthly',
      purchasedAt: DateTime(2026, 1, 1),
      firstDueDate: DateTime(2026, 2, 1),
    );
    var platform = (await db.getCreditPlatforms()).single;
    expect(platform['credit_limit'], 150000);
    expect(platform['remaining_amount'], 100000);
    expect(platform['available_credit'], 50000);

    await expectLater(
      db.createCreditPurchase(
        platformId: platformId,
        title: 'خرید بیشتر از اعتبار',
        purchaseAmount: 60000,
        categoryAccountId: expenseId,
        installmentCount: 2,
        period: 'monthly',
        purchasedAt: DateTime(2026, 1, 2),
        firstDueDate: DateTime(2026, 2, 2),
      ),
      throwsA(isA<StateError>()),
    );

    await db.payCreditPurchase(
      purchaseId: purchaseId,
      amount: 50000,
      financialAccountId: bankId,
      paidAt: DateTime(2026, 2, 2),
    );
    platform = (await db.getCreditPlatforms()).single;
    expect(platform['remaining_amount'], 50000);
    expect(platform['available_credit'], 100000);

    await db.updateCreditPlatform(
      platformId: platformId,
      name: 'سقف اعتبار آزمایشی',
      isActive: true,
      creditLimit: 200000,
    );
    platform = (await db.getCreditPlatforms()).single;
    expect(platform['credit_limit'], 200000);
    expect(platform['available_credit'], 150000);
  });

}
