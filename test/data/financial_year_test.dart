import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:darma/data/darma_database.dart';

int? _firstIntValue(List<Map<String, Object?>> rows) {
  if (rows.isEmpty) return null;
  return (rows.first.values.first as num).toInt();
}

void main() {
  late DarmaDatabase db;
  late String databasePath;
  late int bankId;
  late int expenseId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    databasePath = 'financial_year_${DateTime.now().microsecondsSinceEpoch}.db';
    db = DarmaDatabase.forTesting(databasePath: databasePath);
    final raw = await db.database;
    final assetRoot = _firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='asset' AND parent_id IS NULL",
    ))!;
    final bankGroup = _firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='asset' AND name='حساب بانکی' AND parent_id=?",
      [assetRoot],
    ))!;
    bankId = await db.createAccount(
      name: 'بانک سال مالی',
      type: 'asset',
      parentId: bankGroup,
      accountKind: 'bank',
      bankName: 'آزمایش',
      openingBalance: 0,
    );
    final expenseRoot = _firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='expense' AND parent_id IS NULL",
    ))!;
    expenseId = _firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE type='expense' AND parent_id=? LIMIT 1",
      [expenseRoot],
    ))!;
  });

  tearDown(() async => db.close());

  test('financial year is stored from Farvardin 1 to next Farvardin 1',
      () async {
    final year = await db.ensureFinancialYear(1405);
    final start = DateTime.parse(year['start_date'] as String);
    final end = DateTime.parse(year['end_date'] as String);
    expect(Jalali.fromDateTime(start).year, 1405);
    expect(Jalali.fromDateTime(start).month, 1);
    expect(Jalali.fromDateTime(start).day, 1);
    expect(Jalali.fromDateTime(end).year, 1406);
    expect(Jalali.fromDateTime(end).month, 1);
    expect(Jalali.fromDateTime(end).day, 1);
  });

  test('financial-year reporting excludes transactions outside its date range',
      () async {
    final inside = Jalali(1405, 2, 10).toDateTime();
    final outside = Jalali(1406, 2, 10).toDateTime();
    final detailId = await db.createAccount(
      name: 'هزینه آزمایشی سال مالی',
      type: 'expense',
      parentId: expenseId,
    );

    await db.addSimpleTransaction(
      title: 'داخل سال مالی',
      amount: 1000,
      kind: 'expense',
      categoryAccountId: detailId,
      financialAccountId: bankId,
      transactionDate: inside,
    );
    await db.addSimpleTransaction(
      title: 'خارج سال مالی',
      amount: 2000,
      kind: 'expense',
      categoryAccountId: detailId,
      financialAccountId: bankId,
      transactionDate: outside,
    );
    final rows = await db.getTransactionsForFinancialYear(1405);
    expect(rows.map((r) => r['title']), ['داخل سال مالی']);
  });
}
