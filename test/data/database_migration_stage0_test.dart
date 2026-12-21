import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:darma/data/darma_database.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('upgrades a v24 database to v25 without losing financial data', () async {
    final path =
        'darma_v24_to_v25_${DateTime.now().microsecondsSinceEpoch}.db';
    final initial = DarmaDatabase.forTesting(databasePath: path);
    final raw = await initial.database;

    final accountId = await initial.createAccount(
      name: 'حساب حفظ اطلاعات مهاجرت',
      type: 'asset',
    );
    final personId = await initial.createPerson(fullName: 'شخص حفظ اطلاعات');

    for (final index in [
      'idx_loan_installments_loan_status_due',
      'idx_loan_installments_status_due_loan',
      'idx_credit_installments_purchase_paid',
      'idx_credit_installments_status_due_purchase',
    ]) {
      await raw.execute('DROP INDEX IF EXISTS $index');
    }
    await raw.execute('PRAGMA user_version = 24');
    await initial.close();

    final upgraded = DarmaDatabase.forTesting(databasePath: path);
    final migrated = await upgraded.database;

    final account = await migrated.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [accountId],
    );
    final person = await migrated.query(
      'people',
      where: 'id = ?',
      whereArgs: [personId],
    );
    expect(account, hasLength(1));
    expect(account.single['name'], 'حساب حفظ اطلاعات مهاجرت');
    expect(person, hasLength(1));
    expect(person.single['full_name'], 'شخص حفظ اطلاعات');

    final indexes = await migrated.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index'",
    );
    final indexNames = indexes.map((row) => row['name']).toSet();
    expect(
      indexNames,
      containsAll([
        'idx_loan_installments_loan_status_due',
        'idx_loan_installments_status_due_loan',
        'idx_credit_installments_purchase_paid',
        'idx_credit_installments_status_due_purchase',
      ]),
    );
    expect(
      Sqflite.firstIntValue(await migrated.rawQuery('PRAGMA user_version')),
      DarmaDatabase.currentVersion,
    );

    await upgraded.close();
  });
}
