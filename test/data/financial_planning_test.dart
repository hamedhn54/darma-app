import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late int bankId;
  late int incomeId;
  late int expenseId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = DarmaDatabase.forTesting(
      databasePath: 'financial_planning_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    final raw = await db.database;
    final assetRoot = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='asset' AND parent_id IS NULL",
    ))!;
    final incomeRoot = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='income' AND parent_id IS NULL",
    ))!;
    final bankGroupId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='asset' AND name='حساب بانکی' AND parent_id=?",
      [assetRoot],
    ))!;
    bankId = await db.createAccount(
      name: 'حساب هدف آزمایشی',
      type: 'asset',
      parentId: bankGroupId,
      accountKind: 'bank',
      bankName: 'آزمایش',
      openingBalance: 100000,
    );
    incomeId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE name='حقوق و دستمزد' AND type='income'",
    ))!;
    expenseId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE name='خوراک و مواد غذایی' AND type='expense'",
    ))!;
    expect(incomeRoot, greaterThan(0));
  });

  tearDown(() async => db.close());

  test('financial goal tracks linked asset balance without creating journal entries', () async {
    final raw = await db.database;
    final before = Sqflite.firstIntValue(await raw.rawQuery(
      'SELECT COUNT(*) FROM journal_transactions',
    ))!;
    final goalId = await db.createFinancialGoal(
      title: 'پس‌انداز اضطراری',
      targetAmount: 500000,
      accountId: bankId,
      targetDate: DateTime(2027, 3, 20),
    );
    var goal = (await db.getFinancialGoals()).single;
    expect(goal['id'], goalId);
    expect(goal['current_progress'], 100000);

    await db.addSimpleTransaction(
      title: 'واریز به حساب هدف',
      amount: 75000,
      kind: 'income',
      categoryAccountId: incomeId,
      financialAccountId: bankId,
      transactionDate: DateTime(2026, 12, 1),
    );
    goal = (await db.getFinancialGoals()).single;
    expect(goal['current_progress'], 175000);
    final after = Sqflite.firstIntValue(await raw.rawQuery(
      'SELECT COUNT(*) FROM journal_transactions',
    ))!;
    expect(after, before + 1);
  });

  test('manual goals can be paused, resumed, completed and deleted', () async {
    final id = await db.createFinancialGoal(
      title: 'خرید لپ‌تاپ',
      targetAmount: 800000,
      manualProgress: 125000,
    );
    expect((await db.getFinancialGoals()).single['current_progress'], 125000);
    await db.setFinancialGoalStatus(id, 'paused');
    expect(await db.getFinancialGoals(includeInactive: false), isEmpty);
    await db.setFinancialGoalStatus(id, 'active');
    await db.updateFinancialGoal(
      goalId: id,
      title: 'خرید لپ‌تاپ جدید',
      targetAmount: 900000,
      manualProgress: 200000,
    );
    expect((await db.getFinancialGoals()).single['title'], 'خرید لپ‌تاپ جدید');
    await db.setFinancialGoalStatus(id, 'completed');
    expect((await db.getFinancialGoals()).single['status'], 'completed');
    await db.deleteFinancialGoal(id);
    expect(await db.getFinancialGoals(), isEmpty);
  });

  test('financial calendar combines transaction and counterparty due events', () async {
    final personId = await db.createPerson(fullName: 'شخص تقویم');
    await db.createCounterpartyItem(
      personId: personId,
      direction: 'receivable',
      title: 'طلب سررسیددار',
      amount: 60000,
      categoryAccountId: incomeId,
      dueDate: DateTime(2026, 12, 10),
      transactionDate: DateTime(2026, 12, 1),
    );
    await db.addSimpleTransaction(
      title: 'هزینه تقویمی',
      amount: 15000,
      kind: 'expense',
      categoryAccountId: expenseId,
      financialAccountId: bankId,
      transactionDate: DateTime(2026, 12, 5),
    );

    final events = await db.getFinancialCalendarEvents(
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 31),
    );
    expect(events.any((e) => e['event_type'] == 'transaction' && e['title'] == 'هزینه تقویمی'), isTrue);
    expect(events.any((e) => e['event_type'] == 'counterparty' && e['title'].toString().contains('طلب سررسیددار')), isTrue);
    expect(events, hasLength(3));
  });
}
