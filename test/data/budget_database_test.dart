import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late int bankId;
  late int expenseId;
  late int expenseRootId;
  late int secondExpenseId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = DarmaDatabase.forTesting(
      databasePath: 'budget_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    final raw = await db.database;
    bankId = await db.createAccount(
      name: 'بانک بودجه',
      type: 'asset',
      parentId: Sqflite.firstIntValue(await raw.rawQuery(
          "SELECT id FROM accounts WHERE name='حساب بانکی' AND type='asset'"))!,
      accountKind: 'bank',
      bankName: 'آزمایش',
      openingBalance: 500000,
    );
    expenseRootId = Sqflite.firstIntValue(await raw.rawQuery(
        "SELECT id FROM accounts WHERE type='expense' AND parent_id IS NULL"))!;
    expenseId = Sqflite.firstIntValue(await raw.rawQuery(
        "SELECT id FROM accounts WHERE name='سوپرمارکت' AND type='expense'"))!;
    secondExpenseId = Sqflite.firstIntValue(await raw.rawQuery(
        "SELECT id FROM accounts WHERE name='هزینه‌های پیش‌بینی‌نشده' AND type='expense'"))!;
  });

  tearDown(() async => db.close());

  test(
      'monthly budget reads actual expense from ledger without creating journal entries',
      () async {
    final date = Jalali(1405, 9, 10).toDateTime();
    await db.addSimpleTransaction(
      title: 'خرید آزمایشی بودجه',
      amount: 125000,
      kind: 'expense',
      categoryAccountId: expenseId,
      financialAccountId: bankId,
      transactionDate: date,
    );
    final raw = await db.database;
    final before = Sqflite.firstIntValue(
        await raw.rawQuery('SELECT COUNT(*) FROM journal_transactions'))!;
    await db.saveMonthlyBudget(
        monthKey: '1405-09', accountId: expenseRootId, amount: 300000);
    final rows = await db.getMonthlyBudgets('1405-09');
    expect(rows.single['amount'], 300000);
    expect(rows.single['actual'], 125000);
    final after = Sqflite.firstIntValue(
        await raw.rawQuery('SELECT COUNT(*) FROM journal_transactions'))!;
    expect(after, before);
  });

  test('budget changes and transfers are recorded in history', () async {
    await db.saveMonthlyBudget(
        monthKey: '1405-09', accountId: expenseId, amount: 200000);
    await db.saveMonthlyBudget(
        monthKey: '1405-09', accountId: expenseId, amount: 250000);
    await db.transferMonthlyBudget(
      monthKey: '1405-09',
      fromAccountId: expenseId,
      toAccountId: secondExpenseId,
      amount: 50000,
    );
    final rows = await db.getMonthlyBudgets('1405-09');
    expect(rows, hasLength(2));
    expect(rows.singleWhere((r) => r['account_id'] == expenseId)['amount'],
        200000);
    expect(
        rows.singleWhere((r) => r['account_id'] == secondExpenseId)['amount'],
        50000);
    final history = await db.getBudgetHistory('1405-09');
    expect(history.where((r) => r['action'] == 'create'), hasLength(1));
    expect(history.where((r) => r['action'] == 'update'), hasLength(1));
    expect(history.where((r) => r['action'] == 'transfer_out'), hasLength(1));
    expect(history.where((r) => r['action'] == 'transfer_in'), hasLength(1));
  });

  test(
      'parent and child budgets cannot overlap and deleted budgets remain in history',
      () async {
    await db.saveMonthlyBudget(
        monthKey: '1405-09', accountId: expenseRootId, amount: 500000);
    await expectLater(
      db.saveMonthlyBudget(
          monthKey: '1405-09', accountId: expenseId, amount: 100000),
      throwsStateError,
    );
    final row = (await db.getMonthlyBudgets('1405-09')).single;
    await db.deleteMonthlyBudget(row['id'] as int);
    expect(await db.getMonthlyBudgets('1405-09'), isEmpty);
    expect((await db.getBudgetHistory('1405-09')).first['action'], 'delete');
  });
  test(
      'monthly budget lookup is isolated to the exact Jalali month across year boundary',
      () async {
    await db.saveMonthlyBudget(
        monthKey: '1405-11', accountId: expenseId, amount: 110000);
    await db.saveMonthlyBudget(
        monthKey: '1405-12', accountId: expenseId, amount: 120000);
    await db.saveMonthlyBudget(
        monthKey: '1406-01', accountId: expenseId, amount: 130000);

    final esfand = await db.getMonthlyBudgets('1405-12');
    final farvardin = await db.getMonthlyBudgets('1406-01');
    final nextMonthWithoutBudget = await db.getMonthlyBudgets('1406-02');

    expect(esfand, hasLength(1));
    expect(esfand.single['amount'], 120000);
    expect(farvardin, hasLength(1));
    expect(farvardin.single['amount'], 130000);
    expect(nextMonthWithoutBudget, isEmpty);
  });
}
