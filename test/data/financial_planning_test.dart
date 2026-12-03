import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late String databasePath;
  late int bankId;
  late int incomeId;
  late int expenseId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    databasePath =
        'financial_planning_${DateTime.now().microsecondsSinceEpoch}.db';
    db = DarmaDatabase.forTesting(databasePath: databasePath);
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
      "SELECT id FROM accounts WHERE name='حقوق ماهیانه' AND type='income'",
    ))!;
    expenseId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE name='سوپرمارکت' AND type='expense'",
    ))!;
    expect(incomeRoot, greaterThan(0));
  });

  tearDown(() async => db.close());

  test(
      'financial goal tracks linked asset balance without creating journal entries',
      () async {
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

  test(
      'linked goals can be paused, resumed and completed; deletion protects remaining funds',
      () async {
    final id = await db.createFinancialGoal(
      title: 'خرید لپ‌تاپ',
      targetAmount: 800000,
      accountId: bankId,
    );
    await db.setFinancialGoalStatus(id, 'paused');
    expect(await db.getFinancialGoals(includeInactive: false), isEmpty);
    await db.setFinancialGoalStatus(id, 'active');
    await db.updateFinancialGoal(
      goalId: id,
      title: 'خرید لپ‌تاپ جدید',
      targetAmount: 900000,
      accountId: bankId,
    );
    expect((await db.getFinancialGoals()).single['title'], 'خرید لپ‌تاپ جدید');
    await db.setFinancialGoalStatus(id, 'completed');
    expect((await db.getFinancialGoals()).single['status'], 'completed');
    await expectLater(db.deleteFinancialGoal(id), throwsA(isA<StateError>()));
  });

  test('financial calendar combines transaction and counterparty due events',
      () async {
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
    expect(
        events.any((e) =>
            e['event_type'] == 'transaction' && e['title'] == 'هزینه تقویمی'),
        isTrue);
    expect(
        events.any((e) =>
            e['event_type'] == 'counterparty' &&
            e['title'].toString().contains('طلب سررسیددار')),
        isTrue);
    expect(events, hasLength(3));
  });

  test('recurring planned events expand across month boundaries', () async {
    final id = await db.createPlannedFinancialEvent(
      title: 'اجاره ماهانه',
      amount: 250000,
      direction: 'expense',
      eventDate: DateTime(2026, 12, 1),
      recurrence: 'monthly',
      reminderEnabled: true,
      reminderDaysBefore: 3,
    );
    final rows = await db.getPlannedFinancialEvents(
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2027, 2, 28),
    );
    expect(
        rows
            .where((r) => r['id'] == id)
            .map((r) => (r['occurrence_date'] as String).substring(0, 10)),
        ['2026-12-01', '2027-01-01', '2027-02-01']);
    await db.setPlannedFinancialEventStatus(id, 'completed');
    expect(
        await db.getPlannedFinancialEvents(
          startDate: DateTime(2026, 12, 1),
          endDate: DateTime(2027, 2, 28),
        ),
        isEmpty);
  });

  test('cashflow forecast includes current liquid balances and planned events',
      () async {
    final base = DateTime(2027, 1, 1);
    await db.createPlannedFinancialEvent(
      title: 'دریافت حقوق',
      amount: 50000,
      direction: 'income',
      eventDate: base.add(const Duration(days: 5)),
    );
    await db.createPlannedFinancialEvent(
      title: 'پرداخت قبض',
      amount: 30000,
      direction: 'expense',
      eventDate: base.add(const Duration(days: 8)),
    );
    final forecast =
        await db.getFinancialCashflowForecast(days: 30, fromDate: base);
    expect(forecast['opening_balance'], 100000);
    expect(forecast['ending_balance'], 120000);
    expect((forecast['events'] as List).length, 2);
  });

  test(
      'goal funding and withdrawals are real transfers and every cash movement is tracked',
      () async {
    final raw = await db.database;
    final assetRoot = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='asset' AND parent_id IS NULL",
    ))!;
    final bankGroupId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='asset' AND name='حساب بانکی' AND parent_id=?",
      [assetRoot],
    ))!;
    final sourceId = await db.createAccount(
      name: 'حساب مبدأ تأمین',
      type: 'asset',
      parentId: bankGroupId,
      accountKind: 'bank',
      bankName: 'آزمایش',
      openingBalance: 200000,
    );
    final goalId = await db.createFinancialGoal(
      title: 'هدف متصل',
      targetAmount: 300000,
      accountId: bankId,
    );
    await db.addTransfer(
      title: 'تأمین هدف',
      amount: 90000,
      fromAccountId: sourceId,
      toAccountId: bankId,
      transactionDate: DateTime(2026, 12, 2),
    );
    expect(await db.getBankAccountBalance(bankId), 190000);
    expect(await db.getBankAccountBalance(sourceId), 110000);
    expect((await db.getFinancialGoals()).single['current_progress'], 190000);

    await db.addTransfer(
      title: 'برداشت از هدف',
      amount: 30000,
      fromAccountId: bankId,
      toAccountId: sourceId,
      transactionDate: DateTime(2026, 12, 3),
    );
    await db.addSimpleTransaction(
      title: 'هزینه از صندوق هدف',
      amount: 10000,
      kind: 'expense',
      categoryAccountId: expenseId,
      financialAccountId: bankId,
    );
    expect(await db.getBankAccountBalance(bankId), 150000);
    final history = await db.getFinancialGoalContributions(goalId);
    expect(history, hasLength(3));
    expect(history.where((r) => r['movement_type'] == 'funding'), hasLength(1));
    expect(
        history.where((r) => r['movement_type'] == 'withdrawal'), hasLength(2));
    expect(history.where((r) => r['transaction_id'] != null), hasLength(3));
    expect((await db.getFinancialGoals()).single['current_progress'], 150000);
    await expectLater(
      db.addSimpleTransaction(
        title: 'برداشت بیش از موجودی هدف',
        amount: 200000,
        kind: 'expense',
        categoryAccountId: expenseId,
        financialAccountId: bankId,
      ),
      throwsA(anything),
    );
    expect(await db.getBankAccountBalance(bankId), 150000);
    await expectLater(
        db.deleteFinancialGoal(goalId), throwsA(isA<StateError>()));
  });

  test('a goal requires a dedicated financial asset account', () async {
    await expectLater(
      db.createFinancialGoal(title: 'بدون حساب', targetAmount: 100000),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('recurring event completion applies to one occurrence only', () async {
    final id = await db.createPlannedFinancialEvent(
      title: 'قسط دوره‌ای',
      amount: 10000,
      direction: 'expense',
      eventDate: DateTime(2026, 12, 1),
      recurrence: 'monthly',
    );
    await db.setPlannedFinancialEventOccurrenceStatus(
      eventId: id,
      occurrenceDate: DateTime(2026, 12, 1),
      status: 'completed',
    );
    final rows = await db.getPlannedFinancialEvents(
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2027, 2, 1),
    );
    expect(rows, hasLength(3));
    expect(rows[0]['occurrence_status'], 'completed');
    expect(rows[1]['occurrence_status'], 'planned');
    final forecast = await db.getFinancialCashflowForecast(
      days: 30,
      fromDate: DateTime(2026, 12, 1),
    );
    expect(
        (forecast['events'] as List).where((e) => e['title'] == 'قسط دوره‌ای'),
        hasLength(0));
  });

  test(
      'cashflow forecast carries overdue counterparty balances into the first day',
      () async {
    final personId = await db.createPerson(fullName: 'بدهکار معوق');
    await db.createCounterpartyItem(
      personId: personId,
      direction: 'payable',
      title: 'بدهی معوق',
      amount: 30000,
      categoryAccountId: expenseId,
      dueDate: DateTime(2026, 11, 20),
      transactionDate: DateTime(2026, 11, 1),
    );

    final forecast = await db.getFinancialCashflowForecast(
      days: 30,
      fromDate: DateTime(2026, 12, 1),
    );
    final overdue = (forecast['events'] as List<Map<String, Object?>>)
        .where((event) => event['event_type'] == 'counterparty')
        .single;
    expect(overdue['event_date'], '2026-12-01T00:00:00.000');
    expect(overdue['event_status'], 'معوق');
    expect(forecast['ending_balance'], 70000);
    expect((forecast['daily'] as List), hasLength(30));
  });

  test('linked asset account cannot be deleted while a financial goal uses it',
      () async {
    await db.createFinancialGoal(
      title: 'هدف حساب بانکی',
      targetAmount: 500000,
      accountId: bankId,
    );

    await expectLater(
      db.deleteAccount(bankId),
      throwsA(isA<StateError>()),
    );
    final raw = await db.database;
    expect(await raw.query('accounts', where: 'id=?', whereArgs: [bankId]),
        hasLength(1));
  });

  test('upgrades a v16 database by adding financial planning v2 tables',
      () async {
    final goalId = await db.createFinancialGoal(
      title: 'هدف باقی‌مانده از نسخه ۱۶',
      targetAmount: 250000,
      accountId: bankId,
    );
    await db.addSimpleTransaction(
      title: 'درآمد حساب هدف پیش از مهاجرت',
      amount: 25000,
      kind: 'income',
      categoryAccountId: incomeId,
      financialAccountId: bankId,
      transactionDate: DateTime(2026, 11, 30),
    );
    final raw = await db.database;
    await raw.execute('DROP TABLE financial_goal_contributions');
    await raw.execute('DROP TABLE planned_event_occurrences');
    await raw.execute('DROP TABLE planned_financial_events');
    await raw.execute('PRAGMA user_version = 16');
    await db.close();

    db = DarmaDatabase.forTesting(databasePath: databasePath);
    final upgraded = await db.database;
    final tables = await upgraded.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final names = tables.map((row) => row['name']).toSet();
    expect(
        names,
        containsAll([
          'planned_financial_events',
          'planned_event_occurrences',
          'financial_goal_contributions',
        ]));
    final contributionColumns = await upgraded
        .rawQuery('PRAGMA table_info(financial_goal_contributions)');
    expect(
        contributionColumns.map((c) => c['name']),
        containsAll([
          'movement_type',
          'transaction_id',
          'source_account_id',
          'counter_account_id',
        ]));
    final movementTriggers = await upgraded.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='trigger' AND name LIKE 'financial_goal_movement_%'",
    );
    expect(movementTriggers, hasLength(2));
    final restoredHistory = await db.getFinancialGoalContributions(goalId);
    expect(restoredHistory, hasLength(1));
    expect(restoredHistory.single['movement_type'], 'funding');
    expect(
        Sqflite.firstIntValue(await upgraded.rawQuery('PRAGMA user_version')),
        23);
    expect(
        await upgraded
            .query('financial_goals', where: 'id=?', whereArgs: [goalId]),
        hasLength(1));
  });

  test('one-day cashflow forecast is a valid single-day range', () async {
    final forecast = await db.getFinancialCashflowForecast(
      days: 1,
      fromDate: DateTime(2026, 12, 1),
    );
    expect((forecast['daily'] as List), hasLength(1));
    expect(forecast['opening_balance'], 100000);
    expect(forecast['ending_balance'], 100000);
  });
}
