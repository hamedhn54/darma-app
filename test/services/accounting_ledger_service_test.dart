import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:darma/data/darma_database.dart';
import 'package:darma/services/accounting_ledger_service.dart';

void main() {
  late DarmaDatabase database;
  late Database raw;
  late AccountingLedgerService service;
  late int bankId;
  late int incomeId;
  late int expenseId;
  late int receivableId;
  late int payableId;
  late int personId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<int> accountId(String name, String type) async {
    final rows = await raw.query('accounts',
        columns: ['id'],
        where: 'name = ? AND type = ?',
        whereArgs: [name, type],
        limit: 1);
    return rows.single['id'] as int;
  }

  Future<int> post({
    required String title,
    required int amount,
    required String kind,
    required String type,
    required DateTime date,
    required List<Map<String, int>> entries,
  }) async {
    final id = await raw.insert('journal_transactions', {
      'title': title,
      'amount': amount,
      'fee': 0,
      'kind': kind,
      'transaction_type': type,
      'created_at': date.toIso8601String(),
    });
    for (final entry in entries) {
      await raw.insert('journal_entries', {
        'transaction_id': id,
        'account_id': entry['account_id'],
        'debit': entry['debit'] ?? 0,
        'credit': entry['credit'] ?? 0,
        'person_id': entry['person_id'],
      });
    }
    return id;
  }

  setUp(() async {
    final path = 'accounting_ledgers_${DateTime.now().microsecondsSinceEpoch}.db';
    database = DarmaDatabase.forTesting(databasePath: path);
    raw = await database.database;
    service = AccountingLedgerService(database: database);
    final bankGroup = await accountId('حساب بانکی', 'asset');
    final incomeGroup = await accountId('حقوق', 'income');
    final expenseGroup = await accountId('اغذیه و خوراک', 'expense');
    bankId = await database.createAccount(
      name: 'بانک دفتر کل آزمایشی',
      type: 'asset',
      parentId: bankGroup,
      openingBalance: 50000,
      accountKind: 'bank',
    );
    incomeId = await database.createAccount(
      name: 'درآمد دفتر آزمایشی',
      type: 'income',
      parentId: incomeGroup,
    );
    expenseId = await database.createAccount(
      name: 'هزینه دفتر آزمایشی',
      type: 'expense',
      parentId: expenseGroup,
    );
    personId = await database.createPerson(fullName: 'شخص دفتر معین آزمایشی');
    final controls = await raw.query('accounts',
        where: 'person_id = ?', whereArgs: [personId]);
    receivableId = controls.singleWhere(
      (a) => a['person_balance_type'] == 'receivable',
    )['id'] as int;
    payableId = controls.singleWhere(
      (a) => a['person_balance_type'] == 'payable',
    )['id'] as int;
  });

  tearDown(() async {
    await database.close();
  });

  test('general journal lists balanced entry lines in chronological order', () async {
    final date = DateTime(2026, 1, 15, 12);
    await post(
      title: 'دریافت آزمایشی',
      amount: 10000,
      kind: 'income',
      type: 'standard',
      date: date,
      entries: [
        {'account_id': bankId, 'debit': 10000},
        {'account_id': incomeId, 'credit': 10000},
      ],
    );
    final rows = await service.getJournal(
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 2, 1),
    );
    expect(rows, hasLength(2));
    expect(rows.map((r) => r['title']).toSet(), {'دریافت آزمایشی'});
    expect(rows.fold<int>(0, (s, r) => s + (r['debit'] as int)),
        rows.fold<int>(0, (s, r) => s + (r['credit'] as int)));
  });

  test('general ledger includes opening balance and running balance', () async {
    await post(
      title: 'دریافت دوره',
      amount: 10000,
      kind: 'income',
      type: 'standard',
      date: DateTime(2026, 1, 15, 12),
      entries: [
        {'account_id': bankId, 'debit': 10000},
        {'account_id': incomeId, 'credit': 10000},
      ],
    );
    final result = await service.getGeneralLedger(
      accountId: bankId,
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 2, 1),
    );
    expect(result['opening_balance'], 50000);
    expect(result['closing_balance'], 60000);
    final rows = result['rows'] as List<Map<String, Object?>>;
    expect(rows.single['running_balance'], 60000);
  });

  test('subsidiary ledger reports receivable less payable balances', () async {
    await post(
      title: 'مانده ابتدای دوره شخص',
      amount: 3000,
      kind: 'transfer',
      type: 'person_opening',
      date: DateTime(2025, 12, 20, 12),
      entries: [
        {'account_id': receivableId, 'debit': 4000, 'person_id': personId},
        {'account_id': payableId, 'credit': 1000, 'person_id': personId},
        {'account_id': incomeId, 'credit': 3000},
      ],
    );
    await post(
      title: 'تسویه بخشی از طلب و بدهی',
      amount: 500,
      kind: 'transfer',
      type: 'person_adjustment',
      date: DateTime(2026, 1, 15, 12),
      entries: [
        {'account_id': receivableId, 'credit': 500, 'person_id': personId},
        {'account_id': payableId, 'debit': 200, 'person_id': personId},
        {'account_id': expenseId, 'debit': 300},
      ],
    );
    final result = await service.getSubsidiaryLedger(
      personId: personId,
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 2, 1),
    );
    expect(result['opening_balance'], 3000);
    expect(result['closing_balance'], 2700);
    final rows = result['rows'] as List<Map<String, Object?>>;
    expect(rows, hasLength(2));
    expect(rows.last['running_balance'], 2700);
  });

  test('transaction detail returns journal entries and balance validation', () async {
    final id = await post(
      title: 'سند جزئیات',
      amount: 10000,
      kind: 'income',
      type: 'standard',
      date: DateTime(2026, 1, 15, 12),
      entries: [
        {'account_id': bankId, 'debit': 10000},
        {'account_id': incomeId, 'credit': 10000},
      ],
    );
    final result = await service.getTransactionDetail(id);
    expect(result['debit_total'], 10000);
    expect(result['credit_total'], 10000);
    expect(result['is_balanced'], isTrue);
    expect(result['entries'], hasLength(2));
  });
}
