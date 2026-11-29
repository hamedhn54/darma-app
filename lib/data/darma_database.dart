import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../domain/ledger_entry.dart';

class DarmaDatabase {
  DarmaDatabase._({String? databasePath}) : _databasePath = databasePath;
  static final DarmaDatabase instance = DarmaDatabase._();

  /// Creates an isolated database instance for SQLite integration tests.
  factory DarmaDatabase.forTesting({required String databasePath}) {
    return DarmaDatabase._(databasePath: databasePath);
  }

  final String? _databasePath;
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final path = _databasePath ?? p.join(await getDatabasesPath(), 'darma.db');
    _db = await openDatabase(
      path,
      version: 8,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
        final now = DateTime.now().toIso8601String();
        final roots = {
          'دارایی‌ها': 'asset',
          'بدهی‌ها': 'liability',
          'درآمدها': 'income',
          'هزینه‌ها': 'expense',
        };
        for (final e in roots.entries) {
          await db.insert('accounts', {
            'name': e.key,
            'type': e.value,
            'is_system': 1,
            'created_at': now,
          });
        }
        await _seedDefaultAccounts(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 7) {
          await db.execute('''
            CREATE TABLE people (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              full_name TEXT NOT NULL,
              phone TEXT,
              note TEXT,
              is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0, 1)),
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute(
            'ALTER TABLE journal_entries ADD COLUMN person_id INTEGER REFERENCES people(id) ON DELETE RESTRICT',
          );
          await db.execute(
            'CREATE INDEX idx_entries_person ON journal_entries(person_id)',
          );
          await db.execute(
            'CREATE INDEX idx_people_name ON people(full_name COLLATE NOCASE)',
          );
        }
        if (oldVersion < 8) {
          await db.execute("ALTER TABLE journal_transactions ADD COLUMN transaction_type TEXT NOT NULL DEFAULT 'standard'");
          await _createCounterpartySchema(db);
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE journal_transactions ADD COLUMN fee INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 3) {
          await _seedDefaultAccounts(db);
        }
        if (oldVersion < 5) {
          await db.execute('ALTER TABLE accounts ADD COLUMN account_kind TEXT');
          await db.execute('ALTER TABLE accounts ADD COLUMN bank_name TEXT');
          await db.execute('ALTER TABLE accounts ADD COLUMN card_number TEXT');
          await db.execute(
              'ALTER TABLE accounts ADD COLUMN opening_balance INTEGER NOT NULL DEFAULT 0');
        }
        if (oldVersion < 6) {
          final expenseRootId = Sqflite.firstIntValue(await db.rawQuery(
            "SELECT id FROM accounts WHERE type = 'expense' AND parent_id IS NULL LIMIT 1",
          ));
          if (expenseRootId != null) {
            final feeCount = Sqflite.firstIntValue(await db.rawQuery(
                  "SELECT COUNT(*) FROM accounts WHERE type = 'expense' AND name = 'کارمزد بانکی' AND parent_id = ?",
                  [expenseRootId],
                )) ??
                0;
            if (feeCount == 0) {
              await db.insert('accounts', {
                'name': 'کارمزد بانکی',
                'type': 'expense',
                'parent_id': expenseRootId,
                'is_system': 1,
                'created_at': DateTime.now().toIso8601String(),
              });
            }
          }
          await db.execute(
            "UPDATE accounts SET is_system = 1 WHERE type = 'expense' AND name = 'کارمزد بانکی' AND parent_id = ?",
            [expenseRootId],
          );
        }
      },
    );
    return _db!;
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK(type IN ('asset','liability','income','expense')),
        parent_id INTEGER,
        is_system INTEGER NOT NULL DEFAULT 0,
        account_kind TEXT,
        bank_name TEXT,
        card_number TEXT,
        opening_balance INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY(parent_id) REFERENCES accounts(id)
      )
    ''');
    await db.execute('''
      CREATE TABLE people (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        full_name TEXT NOT NULL,
        phone TEXT,
        note TEXT,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE journal_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        amount INTEGER NOT NULL CHECK(amount > 0),
        fee INTEGER NOT NULL DEFAULT 0 CHECK(fee >= 0),
        kind TEXT NOT NULL CHECK(kind IN ('income','expense','transfer')),
        transaction_type TEXT NOT NULL DEFAULT 'standard',
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE journal_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        transaction_id INTEGER NOT NULL,
        account_id INTEGER NOT NULL,
        debit INTEGER NOT NULL DEFAULT 0,
        credit INTEGER NOT NULL DEFAULT 0,
        person_id INTEGER,
        FOREIGN KEY(person_id) REFERENCES people(id) ON DELETE RESTRICT,
        FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE CASCADE,
        FOREIGN KEY(account_id) REFERENCES accounts(id),
        CHECK(debit >= 0 AND credit >= 0),
        CHECK(NOT (debit > 0 AND credit > 0))
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_entries_account ON journal_entries(account_id)');
    await db.execute(
        'CREATE INDEX idx_entries_transaction ON journal_entries(transaction_id)');
    await db.execute(
        'CREATE INDEX idx_entries_person ON journal_entries(person_id)');
    await db.execute(
        'CREATE INDEX idx_people_name ON people(full_name COLLATE NOCASE)');
    await _createCounterpartySchema(db);
  }

  Future<void> _createCounterpartySchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE counterparty_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        person_id INTEGER NOT NULL,
        direction TEXT NOT NULL CHECK(direction IN ('receivable','payable')),
        title TEXT NOT NULL,
        original_amount INTEGER NOT NULL CHECK(original_amount > 0),
        remaining_amount INTEGER NOT NULL CHECK(remaining_amount >= 0 AND remaining_amount <= original_amount),
        due_date TEXT,
        control_account_id INTEGER NOT NULL,
        category_account_id INTEGER NOT NULL,
        created_transaction_id INTEGER NOT NULL UNIQUE,
        status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','partial','settled')),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY(person_id) REFERENCES people(id) ON DELETE RESTRICT,
        FOREIGN KEY(control_account_id) REFERENCES accounts(id),
        FOREIGN KEY(category_account_id) REFERENCES accounts(id),
        FOREIGN KEY(created_transaction_id) REFERENCES journal_transactions(id) ON DELETE RESTRICT
      )
    ''');
    await db.execute('''
      CREATE TABLE counterparty_settlements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        transaction_id INTEGER NOT NULL UNIQUE,
        amount INTEGER NOT NULL CHECK(amount > 0),
        settled_at TEXT NOT NULL,
        FOREIGN KEY(item_id) REFERENCES counterparty_items(id) ON DELETE RESTRICT,
        FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE RESTRICT
      )
    ''');
    await db.execute('CREATE INDEX idx_counterparty_person_status ON counterparty_items(person_id, status)');
    await db.execute('CREATE INDEX idx_counterparty_due ON counterparty_items(due_date)');
    await db.execute('CREATE INDEX idx_settlements_item ON counterparty_settlements(item_id)');
  }

  Future<void> _seedDefaultAccounts(DatabaseExecutor db) async {
    final defaults = <String, List<String>>{
      'asset': [
        'کیف پول نقدی',
        'حساب بانکی',
        'کیف پول الکترونیکی',
        'پس‌انداز',
        'سرمایه‌گذاری',
        'طلب از اشخاص',
      ],
      'liability': [
        'وام دریافتی',
        'بدهی به اشخاص',
        'خرید اعتباری',
        'اقساط پرداختنی',
        'بدهی کارت و تسهیلات',
      ],
      'income': [
        'حقوق و دستمزد',
        'درآمد شغلی',
        'درآمد کسب‌وکار',
        'درآمد سرمایه‌گذاری',
        'سود سپرده بانکی',
        'هدایا و دریافتی‌های متفرقه',
      ],
      'expense': [
        'خوراک و مواد غذایی',
        'مسکن و اجاره',
        'قبوض و خدمات',
        'حمل‌ونقل و خودرو',
        'درمان و بهداشت',
        'پوشاک و لوازم شخصی',
        'آموزش و توسعه فردی',
        'تفریح و سفر',
        'خرید لوازم خانه',
        'هزینه‌های خانواده',
        'کارمزد بانکی',
        'مالیات و عوارض',
        'سایر هزینه‌ها',
      ],
    };
    final now = DateTime.now().toIso8601String();
    for (final group in defaults.entries) {
      final rootId = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT id FROM accounts WHERE type = ? AND parent_id IS NULL LIMIT 1',
        [group.key],
      ));
      if (rootId == null) continue;
      for (final name in group.value) {
        final existing = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM accounts WHERE type = ? AND name = ?',
          [group.key, name],
        ));
        if ((existing ?? 0) > 0) continue;
        await db.insert('accounts', {
          'name': name,
          'type': group.key,
          'parent_id': rootId,
          'is_system':
              (name == 'کیف پول نقدی' || name == 'کارمزد بانکی') ? 1 : 0,
          'created_at': now,
        });
      }
    }
  }

  Future<List<Map<String, Object?>>> getTransactionAccounts(String type) async {
    final db = await database;
    return db.rawQuery('''
      SELECT a.id, a.name, a.parent_id, a.account_kind, a.bank_name,
        a.card_number, a.opening_balance,
        COALESCE(a.opening_balance, 0) + COALESCE((
          SELECT SUM(e.debit - e.credit) FROM journal_entries e
          WHERE e.account_id = a.id
        ), 0) AS balance,
        (SELECT COUNT(*) FROM accounts child WHERE child.parent_id = a.id) AS child_count
      FROM accounts a
      WHERE a.type = ? AND a.parent_id IS NOT NULL
      ORDER BY a.parent_id, a.id
    ''', [type]);
  }

  Future<int> _bankFeeAccountId(DatabaseExecutor txn) async {
    final id = Sqflite.firstIntValue(await txn.rawQuery(
      "SELECT id FROM accounts WHERE type = 'expense' AND is_system = 1 AND name = 'کارمزد بانکی' AND parent_id = (SELECT id FROM accounts WHERE type = 'expense' AND parent_id IS NULL LIMIT 1) LIMIT 1",
    ));
    if (id == null) throw StateError('حساب کارمزد بانکی یافت نشد');
    return id;
  }

  Future<void> _assertBalanced(DatabaseExecutor txn, int transactionId) async {
    final rows = await txn.query(
      'journal_entries',
      columns: ['account_id', 'debit', 'credit'],
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
    );
    final document = LedgerDocument(
      rows
          .map((row) => LedgerEntry(
                accountId: row['account_id'] as int,
                debit: row['debit'] as int,
                credit: row['credit'] as int,
              ))
          .toList(growable: false),
    );
    if (!document.isBalanced) {
      throw StateError('سند حسابداری معتبر و تراز نیست');
    }
  }

  Future<void> _insertJournalEntries(DatabaseExecutor txn, int transactionId,
      List<LedgerEntry> entries) async {
    for (final entry in entries) {
      await txn.insert('journal_entries', {
        'transaction_id': transactionId,
        'account_id': entry.accountId,
        'debit': entry.debit,
        'credit': entry.credit,
        'person_id': entry.personId,
      });
    }
  }

  Future<void> _validateAssetAccounts(
      DatabaseExecutor txn, List<int> ids) async {
    final placeholders = ids.map((_) => '?').join(',');
    final rows = await txn.rawQuery('''
      SELECT a.id FROM accounts a
      WHERE a.id IN ($placeholders)
        AND a.type = 'asset'
        AND a.parent_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id = a.id)
    ''', ids);
    if (rows.length != ids.length)
      throw StateError('حساب مبدأ یا مقصد معتبر نیست');
  }

  Future<void> addSimpleTransaction({
    required String title,
    required int amount,
    required String kind,
    required int categoryAccountId,
    int? financialAccountId,
    int fee = 0,
    DateTime? transactionDate,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('شرح تراکنش الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    if (fee < 0) throw ArgumentError('کارمزد نمی‌تواند منفی باشد');
    if (kind != 'income' && kind != 'expense')
      throw ArgumentError('نوع تراکنش نامعتبر است');
    if (kind == 'income' && fee > 0)
      throw ArgumentError('کارمزد فقط برای پرداخت و انتقال مجاز است');

    final db = await database;
    await db.transaction((txn) async {
      final selected = await txn.query(
        'accounts',
        where: 'id = ? AND type = ? AND parent_id IS NOT NULL',
        whereArgs: [categoryAccountId, kind],
        limit: 1,
      );
      if (selected.isEmpty) throw StateError('حساب انتخاب‌شده معتبر نیست');
      final children = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
        [categoryAccountId],
      ));
      if ((children ?? 0) > 0)
        throw StateError('برای ثبت تراکنش، تفصیلی این معین را انتخاب کنید');

      final defaultCash = Sqflite.firstIntValue(await txn.rawQuery(
        "SELECT id FROM accounts WHERE name = 'کیف پول نقدی' AND type = 'asset' LIMIT 1",
      ));
      final financialId = financialAccountId ?? defaultCash;
      if (financialId == null) throw StateError('حساب مالی پیش‌فرض پیدا نشد');
      await _validateAssetAccounts(txn, [financialId]);

      final id = await txn.insert('journal_transactions', {
        'title': title.trim(),
        'amount': amount,
        'fee': fee,
        'kind': kind,
        'created_at': (transactionDate ?? DateTime.now()).toIso8601String(),
      });

      final entries = kind == 'income'
          ? TransactionJournal.income(
              financialAccountId: financialId,
              incomeAccountId: categoryAccountId,
              amount: amount,
            )
          : TransactionJournal.expense(
              financialAccountId: financialId,
              expenseAccountId: categoryAccountId,
              amount: amount,
              fee: fee,
              feeAccountId: fee > 0 ? await _bankFeeAccountId(txn) : 0,
            );
      await _insertJournalEntries(txn, id, entries);

      await _assertBalanced(txn, id);
    });
  }

  Future<void> updateSimpleTransaction({
    required int transactionId,
    required String title,
    required int amount,
    required String kind,
    required int categoryAccountId,
    int? financialAccountId,
    int fee = 0,
    DateTime? transactionDate,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('شرح تراکنش الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    if (fee < 0) throw ArgumentError('کارمزد نمی‌تواند منفی باشد');
    if (kind != 'income' && kind != 'expense')
      throw ArgumentError('نوع تراکنش نامعتبر است');
    if (kind == 'income' && fee > 0)
      throw ArgumentError('کارمزد فقط برای پرداخت و انتقال مجاز است');

    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId], limit: 1);
      if (rows.isEmpty) throw StateError('تراکنش پیدا نشد');
      if ((rows.first['transaction_type'] as String? ?? 'standard') != 'standard') {
        throw StateError('تراکنش‌های مرتبط با طلب و بدهی فقط از پرونده شخص قابل اصلاح هستند');
      }
      if (rows.first['kind'] == 'transfer')
        throw StateError('برای ویرایش انتقال از updateTransfer استفاده کنید');

      final categoryRows = await txn.query(
        'accounts',
        where: 'id = ? AND type = ? AND parent_id IS NOT NULL',
        whereArgs: [categoryAccountId, kind],
        limit: 1,
      );
      if (categoryRows.isEmpty) throw StateError('حساب انتخاب‌شده معتبر نیست');
      final children = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
        [categoryAccountId],
      ));
      if ((children ?? 0) > 0)
        throw StateError('برای ثبت تراکنش، تفصیلی را انتخاب کنید');

      final defaultCash = Sqflite.firstIntValue(await txn.rawQuery(
        "SELECT id FROM accounts WHERE name = 'کیف پول نقدی' AND type = 'asset' LIMIT 1",
      ));
      final financialId = financialAccountId ?? defaultCash;
      if (financialId == null) throw StateError('حساب مالی پیش‌فرض پیدا نشد');
      await _validateAssetAccounts(txn, [financialId]);

      await txn.update(
        'journal_transactions',
        {
          'title': title.trim(),
          'amount': amount,
          'fee': fee,
          'kind': kind,
          'created_at': (transactionDate ??
                  DateTime.tryParse(
                      rows.first['created_at'] as String? ?? '') ??
                  DateTime.now())
              .toIso8601String()
        },
        where: 'id = ?',
        whereArgs: [transactionId],
      );

      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);

      final entries = kind == 'income'
          ? TransactionJournal.income(
              financialAccountId: financialId,
              incomeAccountId: categoryAccountId,
              amount: amount,
            )
          : TransactionJournal.expense(
              financialAccountId: financialId,
              expenseAccountId: categoryAccountId,
              amount: amount,
              fee: fee,
              feeAccountId: fee > 0 ? await _bankFeeAccountId(txn) : 0,
            );
      await _insertJournalEntries(txn, transactionId, entries);

      await _assertBalanced(txn, transactionId);
    });
  }

  Future<void> addTransfer({
    required String title,
    required int amount,
    required int fromAccountId,
    required int toAccountId,
    int fee = 0,
    DateTime? transactionDate,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('شرح انتقال الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    if (fee < 0) throw ArgumentError('کارمزد نمی‌تواند منفی باشد');
    if (fromAccountId == toAccountId)
      throw ArgumentError('حساب مبدأ و مقصد باید متفاوت باشند');

    final db = await database;
    await db.transaction((txn) async {
      await _validateAssetAccounts(txn, [fromAccountId, toAccountId]);

      final id = await txn.insert('journal_transactions', {
        'title': title.trim(),
        'amount': amount,
        'fee': fee,
        'kind': 'transfer',
        'created_at': (transactionDate ?? DateTime.now()).toIso8601String(),
      });

      final entries = TransactionJournal.transfer(
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        amount: amount,
        fee: fee,
        feeAccountId: fee > 0 ? await _bankFeeAccountId(txn) : 0,
      );
      await _insertJournalEntries(txn, id, entries);

      await _assertBalanced(txn, id);
    });
  }

  Future<void> updateTransfer({
    required int transactionId,
    required String title,
    required int amount,
    required int fromAccountId,
    required int toAccountId,
    int fee = 0,
    DateTime? transactionDate,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('شرح انتقال الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    if (fee < 0) throw ArgumentError('کارمزد نمی‌تواند منفی باشد');
    if (fromAccountId == toAccountId)
      throw ArgumentError('حساب مبدأ و مقصد باید متفاوت باشند');

    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId], limit: 1);
      if (rows.isEmpty) throw StateError('انتقال پیدا نشد');
      if ((rows.first['transaction_type'] as String? ?? 'standard') != 'standard') {
        throw StateError('تراکنش‌های مرتبط با طلب و بدهی فقط از پرونده شخص قابل اصلاح هستند');
      }
      if (rows.first['kind'] != 'transfer')
        throw StateError('این تراکنش انتقال نیست');

      await _validateAssetAccounts(txn, [fromAccountId, toAccountId]);

      await txn.update(
        'journal_transactions',
        {
          'title': title.trim(),
          'amount': amount,
          'fee': fee,
          'created_at': (transactionDate ??
                  DateTime.tryParse(
                      rows.first['created_at'] as String? ?? '') ??
                  DateTime.now())
              .toIso8601String()
        },
        where: 'id = ?',
        whereArgs: [transactionId],
      );

      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);

      final entries = TransactionJournal.transfer(
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        amount: amount,
        fee: fee,
        feeAccountId: fee > 0 ? await _bankFeeAccountId(txn) : 0,
      );
      await _insertJournalEntries(txn, transactionId, entries);

      await _assertBalanced(txn, transactionId);
    });
  }

  Future<List<Map<String, Object?>>> getTransactions() async {
    final db = await database;
    return db.rawQuery('''
      SELECT t.id, t.title, t.amount, t.fee,
        CASE WHEN t.transaction_type = 'standard' THEN t.kind ELSE t.transaction_type END AS kind,
        t.transaction_type, t.note, t.created_at,
        (SELECT e.account_id FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND a.type = t.kind LIMIT 1) AS category_account_id,
        (SELECT a.name FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND a.type = t.kind LIMIT 1) AS category_name,
        (SELECT CASE WHEN p.parent_id IS NULL THEN a.name ELSE p.name END FROM journal_entries e JOIN accounts a ON a.id = e.account_id LEFT JOIN accounts p ON p.id = a.parent_id WHERE e.transaction_id = t.id AND a.type = t.kind LIMIT 1) AS parent_name,
        (SELECT e.account_id FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND t.kind = 'transfer' AND t.transaction_type = 'standard' AND a.type = 'asset' AND e.credit > 0 LIMIT 1) AS from_account_id,
        (SELECT a.name FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND t.kind = 'transfer' AND t.transaction_type = 'standard' AND a.type = 'asset' AND e.credit > 0 LIMIT 1) AS from_account_name,
        (SELECT e.account_id FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND t.kind = 'transfer' AND t.transaction_type = 'standard' AND a.type = 'asset' AND e.debit > 0 LIMIT 1) AS to_account_id,
        (SELECT a.name FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND t.kind = 'transfer' AND t.transaction_type = 'standard' AND a.type = 'asset' AND e.debit > 0 LIMIT 1) AS to_account_name,
        (SELECT e.account_id FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND a.type = 'asset' AND ((t.kind = 'income' AND e.debit > 0) OR (t.kind = 'expense' AND e.credit > 0)) LIMIT 1) AS financial_account_id,
        (SELECT a.name FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.transaction_id = t.id AND a.type = 'asset' AND ((t.kind = 'income' AND e.debit > 0) OR (t.kind = 'expense' AND e.credit > 0)) LIMIT 1) AS financial_account_name
      FROM journal_transactions t
      ORDER BY t.id DESC
    ''');
  }

  Future<void> deleteTransaction(int transactionId) async {
    final db = await database;
    await db.transaction((txn) async {
      final count = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM journal_transactions WHERE id = ?',
        [transactionId],
      ));
      if ((count ?? 0) == 0) throw StateError('تراکنش پیدا نشد');
      final linked = Sqflite.firstIntValue(await txn.rawQuery('''
        SELECT (SELECT COUNT(*) FROM counterparty_items WHERE created_transaction_id = ?) +
               (SELECT COUNT(*) FROM counterparty_settlements WHERE transaction_id = ?)
      ''', [transactionId, transactionId])) ?? 0;
      if (linked > 0) throw StateError('این تراکنش به پرونده طلب/بدهی متصل است و قابل حذف مستقیم نیست');
      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);
      await txn.delete('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId]);
    });
  }

  Future<List<Map<String, Object?>>> getAccountSummaries() async {
    final db = await database;
    return db.rawQuery('''
      SELECT a.id, a.name, a.type, a.parent_id, a.is_system,
        a.account_kind, a.bank_name, a.card_number, a.opening_balance,
        (SELECT root.id FROM accounts root WHERE root.type = a.type AND root.parent_id IS NULL LIMIT 1) AS root_id,
        CASE WHEN a.type IN ('asset','expense')
          THEN COALESCE(a.opening_balance, 0) + COALESCE(SUM(e.debit - e.credit), 0)
          ELSE COALESCE(SUM(e.credit - e.debit), 0)
        END AS balance,
        COUNT(e.id) AS entry_count
      FROM accounts a
      LEFT JOIN journal_entries e ON e.account_id = a.id
      WHERE a.parent_id IS NOT NULL
      GROUP BY a.id
      ORDER BY a.type, a.id
    ''');
  }

  Future<int> createAccount({
    required String name,
    required String type,
    int? parentId,
    String? accountKind,
    String? bankName,
    String? cardNumber,
    int openingBalance = 0,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('نام حساب الزامی است');
    if (openingBalance < 0)
      throw ArgumentError('موجودی اولیه نمی‌تواند منفی باشد');
    if (accountKind != null &&
        !const ['bank', 'cash', 'wallet', 'other'].contains(accountKind)) {
      throw ArgumentError('نوع حساب مالی نامعتبر است');
    }
    if (accountKind != null && (type != 'asset' || parentId == null)) {
      throw ArgumentError('اطلاعات مالی فقط برای تفصیلی دارایی مجاز است');
    }
    if ((bankName != null || cardNumber != null) && accountKind != 'bank') {
      throw ArgumentError('اطلاعات بانک فقط برای حساب بانکی مجاز است');
    }
    if (type != 'asset' &&
        (accountKind != null ||
            openingBalance != 0 ||
            bankName != null ||
            cardNumber != null)) {
      throw ArgumentError('اطلاعات حساب مالی فقط برای دارایی‌ها مجاز است');
    }
    if (!const ['asset', 'liability', 'income', 'expense'].contains(type)) {
      throw ArgumentError('نوع حساب نامعتبر است');
    }
    final db = await database;
    return db.transaction((txn) async {
      int targetParent;
      if (parentId == null) {
        final rootId = Sqflite.firstIntValue(await txn.rawQuery(
          'SELECT id FROM accounts WHERE type = ? AND parent_id IS NULL LIMIT 1',
          [type],
        ));
        if (rootId == null) throw StateError('سرفصل اصلی پیدا نشد');
        targetParent = rootId;
      } else {
        final parents = await txn.query('accounts',
            where: 'id = ?', whereArgs: [parentId], limit: 1);
        if (parents.isEmpty || parents.first['type'] != type) {
          throw StateError('حساب معین معتبر نیست');
        }
        if (parents.first['parent_id'] == null) {
          throw StateError('امکان ایجاد تفصیلی زیر سرفصل اصلی وجود ندارد');
        }
        final grandparent = await txn.query(
          'accounts',
          where: 'id = ?',
          whereArgs: [parents.first['parent_id']],
          limit: 1,
        );
        if (grandparent.isEmpty || grandparent.first['parent_id'] != null) {
          throw StateError('ساختار حساب فقط تا سطح معین و تفصیلی مجاز است');
        }
        if (type == 'asset') {
          final used = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM journal_entries WHERE account_id = ?',
            [parentId],
          ));
          if ((used ?? 0) > 0) {
            throw StateError(
                'این حساب گردش مالی دارد و نمی‌توان آن را به حساب مادر تبدیل کرد');
          }
        }
        targetParent = parentId;
      }
      final duplicate = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM accounts WHERE name = ? AND type = ? AND parent_id = ?',
        [cleanName, type, targetParent],
      ));
      if ((duplicate ?? 0) > 0)
        throw StateError('حسابی با این نام در این گروه وجود دارد');
      return txn.insert('accounts', {
        'name': cleanName,
        'type': type,
        'parent_id': targetParent,
        'is_system': 0,
        'account_kind': accountKind,
        'bank_name': bankName?.trim().isEmpty == true ? null : bankName?.trim(),
        'card_number':
            cardNumber?.trim().isEmpty == true ? null : cardNumber?.trim(),
        'opening_balance': openingBalance,
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  Future<void> updateFinancialAccount({
    required int id,
    required String name,
    required String accountKind,
    String? bankName,
    String? cardNumber,
    required int openingBalance,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('نام حساب الزامی است');
    if (openingBalance < 0) {
      throw ArgumentError('موجودی اولیه نمی‌تواند منفی باشد');
    }
    if (!const ['bank', 'cash', 'wallet', 'other'].contains(accountKind)) {
      throw ArgumentError('نوع حساب مالی نامعتبر است');
    }
    if (accountKind == 'bank' &&
        (bankName == null || bankName.trim().isEmpty)) {
      throw ArgumentError('نام بانک را وارد کنید');
    }
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'accounts',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty ||
          rows.first['type'] != 'asset' ||
          rows.first['parent_id'] == null ||
          rows.first['is_system'] == 1) {
        throw StateError('این حساب مالی قابل ویرایش نیست');
      }
      final entryCount = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM journal_entries WHERE account_id = ?',
            [id],
          )) ??
          0;
      final oldOpeningBalance =
          (rows.first['opening_balance'] as num?)?.toInt() ?? 0;
      if (entryCount > 0 && openingBalance != oldOpeningBalance) {
        throw StateError(
            'این حساب گردش مالی دارد؛ اصلاح موجودی اولیه باید با سند اصلاحی انجام شود');
      }
      final duplicate = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM accounts WHERE name = ? AND type = ? AND parent_id = ? AND id != ?',
        [cleanName, 'asset', rows.first['parent_id'], id],
      ));
      if ((duplicate ?? 0) > 0) {
        throw StateError('حسابی با این نام در این گروه وجود دارد');
      }
      await txn.update(
        'accounts',
        {
          'name': cleanName,
          'account_kind': accountKind,
          'bank_name': accountKind == 'bank' ? bankName!.trim() : null,
          'card_number':
              accountKind == 'bank' && cardNumber?.trim().isNotEmpty == true
                  ? cardNumber!.trim()
                  : null,
          'opening_balance': openingBalance,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> renameAccount({required int id, required String name}) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('نام حساب الزامی است');
    final db = await database;
    final rows =
        await db.query('accounts', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty || rows.first['is_system'] == 1)
      throw StateError('این حساب قابل ویرایش نیست');
    final duplicate = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM accounts WHERE name = ? AND type = ? AND parent_id IS ? AND id != ?',
      [cleanName, rows.first['type'], rows.first['parent_id'], id],
    ));
    if ((duplicate ?? 0) > 0) throw StateError('حسابی با این نام وجود دارد');
    await db.update('accounts', {'name': cleanName},
        where: 'id = ?', whereArgs: [id]);
  }

  /// Returns income/expense analytics from balanced journal entries.
  /// [level] can be total, main, or detail. Transfers are intentionally excluded.
  Future<Map<String, Object?>> getFinancialReport({
    required DateTime startDate,
    required DateTime endDate,
    String level = 'total',
    String filterType = 'all',
    int? selectedAccountId,
  }) async {
    if (!const ['total', 'main', 'detail'].contains(level)) {
      throw ArgumentError('سطح گزارش نامعتبر است');
    }
    if (!const ['all', 'income', 'expense'].contains(filterType)) {
      throw ArgumentError('نوع گزارش نامعتبر است');
    }
    final db = await database;
    final start = DateTime(startDate.year, startDate.month, startDate.day)
        .toIso8601String();
    final end =
        DateTime(endDate.year, endDate.month, endDate.day).toIso8601String();

    final summaryRows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN a.type = 'income' THEN e.credit - e.debit ELSE 0 END), 0) AS income,
        COALESCE(SUM(CASE WHEN a.type = 'expense' THEN e.debit - e.credit ELSE 0 END), 0) AS expense,
        COUNT(DISTINCT t.id) AS transaction_count
      FROM journal_entries e
      JOIN journal_transactions t ON t.id = e.transaction_id
      JOIN accounts a ON a.id = e.account_id
      LEFT JOIN accounts p ON p.id = a.parent_id
      WHERE a.type IN ('income', 'expense')
        AND (t.kind IN ('income', 'expense') OR (t.transaction_type = 'receivable' AND a.type = 'income') OR (t.transaction_type = 'payable' AND a.type = 'expense'))
        AND t.created_at >= ? AND t.created_at < ?
        AND (? = 'all' OR (CASE WHEN t.transaction_type = 'receivable' THEN 'income' WHEN t.transaction_type = 'payable' THEN 'expense' ELSE t.kind END) = ?)
        AND (? IS NULL OR a.id = ? OR a.parent_id = ?)
    ''', [
      start,
      end,
      filterType,
      filterType,
      selectedAccountId,
      selectedAccountId,
      selectedAccountId,
    ]);
    final summary = summaryRows.first;

    final breakdown = await db.rawQuery('''
      SELECT
        CASE
          WHEN ? = 'total' THEN 0
          WHEN ? = 'main' THEN CASE WHEN p.parent_id IS NULL THEN a.id ELSE p.id END
          ELSE a.id
        END AS account_id,
        CASE
          WHEN ? = 'total' THEN CASE WHEN a.type = 'income' THEN 'درآمدها' ELSE 'هزینه‌ها' END
          WHEN ? = 'main' THEN CASE WHEN p.parent_id IS NULL THEN a.name ELSE p.name END
          ELSE a.name
        END AS label,
        a.type AS kind,
        SUM(CASE WHEN a.type = 'income' THEN e.credit - e.debit ELSE e.debit - e.credit END) AS amount,
        COUNT(DISTINCT t.id) AS transaction_count
      FROM journal_entries e
      JOIN journal_transactions t ON t.id = e.transaction_id
      JOIN accounts a ON a.id = e.account_id
      LEFT JOIN accounts p ON p.id = a.parent_id
      WHERE a.type IN ('income', 'expense')
        AND (t.kind IN ('income', 'expense') OR (t.transaction_type = 'receivable' AND a.type = 'income') OR (t.transaction_type = 'payable' AND a.type = 'expense'))
        AND t.created_at >= ? AND t.created_at < ?
        AND (? = 'all' OR (CASE WHEN t.transaction_type = 'receivable' THEN 'income' WHEN t.transaction_type = 'payable' THEN 'expense' ELSE t.kind END) = ?)
        AND (? IS NULL OR a.id = ? OR a.parent_id = ?)
      GROUP BY account_id, label, a.type
      HAVING amount != 0
      ORDER BY amount DESC
    ''', [
      level,
      level,
      level,
      level,
      start,
      end,
      filterType,
      filterType,
      selectedAccountId,
      selectedAccountId,
      selectedAccountId,
    ]);

    final trend = await db.rawQuery('''
      SELECT
        strftime('%Y-%m', t.created_at) AS month_key,
        COALESCE(SUM(CASE WHEN a.type = 'income' THEN e.credit - e.debit ELSE 0 END), 0) AS income,
        COALESCE(SUM(CASE WHEN a.type = 'expense' THEN e.debit - e.credit ELSE 0 END), 0) AS expense
      FROM journal_entries e
      JOIN journal_transactions t ON t.id = e.transaction_id
      JOIN accounts a ON a.id = e.account_id
      WHERE a.type IN ('income', 'expense')
        AND (t.kind IN ('income', 'expense') OR (t.transaction_type = 'receivable' AND a.type = 'income') OR (t.transaction_type = 'payable' AND a.type = 'expense'))
        AND t.created_at >= ? AND t.created_at < ?
        AND (? = 'all' OR (CASE WHEN t.transaction_type = 'receivable' THEN 'income' WHEN t.transaction_type = 'payable' THEN 'expense' ELSE t.kind END) = ?)
        AND (? IS NULL OR a.id = ? OR a.parent_id = ?)
      GROUP BY month_key
      ORDER BY month_key
    ''', [
      start,
      end,
      filterType,
      filterType,
      selectedAccountId,
      selectedAccountId,
      selectedAccountId,
    ]);

    return {
      'income': (summary['income'] as num?)?.toInt() ?? 0,
      'expense': (summary['expense'] as num?)?.toInt() ?? 0,
      'transaction_count': (summary['transaction_count'] as num?)?.toInt() ?? 0,
      'breakdown': breakdown,
      'trend': trend,
    };
  }

  /// Creates a natural-person contact. Names are unique only by exact normalized
  /// value so family members may legitimately share a name.
  Future<int> createPerson({
    required String fullName,
    String? phone,
    String? note,
    int openingBalance = 0,
    String openingDirection = 'receivable',
  }) async {
    final name = fullName.trim();
    if (name.isEmpty) throw ArgumentError('نام شخص الزامی است');
    if (openingBalance < 0) throw ArgumentError('مانده افتتاحیه نمی‌تواند منفی باشد');
    if (openingBalance > 0 &&
        openingDirection != 'receivable' && openingDirection != 'payable') {
      throw ArgumentError('جهت مانده افتتاحیه نامعتبر است');
    }
    final cleanPhone = phone?.trim();
    final cleanNote = note?.trim();
    final now = DateTime.now().toIso8601String();
    final db = await database;
    return db.transaction((txn) async {
      final personId = await txn.insert('people', {
        'full_name': name,
        'phone': cleanPhone == null || cleanPhone.isEmpty ? null : cleanPhone,
        'note': cleanNote == null || cleanNote.isEmpty ? null : cleanNote,
        'is_active': 1,
        'created_at': now,
        'updated_at': now,
      });
      if (openingBalance > 0) {
        final controlName = openingDirection == 'receivable'
            ? 'طلب از اشخاص' : 'بدهی به اشخاص';
        final controlType = openingDirection == 'receivable' ? 'asset' : 'liability';
        final controlId = Sqflite.firstIntValue(await txn.rawQuery(
          'SELECT id FROM accounts WHERE name = ? AND type = ? AND parent_id IS NOT NULL LIMIT 1',
          [controlName, controlType],
        ));
        if (controlId == null) throw StateError('حساب کنترلی اشخاص یافت نشد');
        final liabilityRoot = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE type = 'liability' AND parent_id IS NULL LIMIT 1",
        ));
        if (liabilityRoot == null) throw StateError('سرفصل بدهی‌ها یافت نشد');
        var clearingId = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE name = 'تراز افتتاحیه اشخاص' AND type = 'liability' LIMIT 1",
        ));
        if (clearingId == null) {
          clearingId = await txn.insert('accounts', {
            'name': 'تراز افتتاحیه اشخاص',
            'type': 'liability',
            'parent_id': liabilityRoot,
            'is_system': 1,
            'created_at': now,
          });
        }
        final txId = await txn.insert('journal_transactions', {
          'title': 'مانده افتتاحیه ${name}',
          'amount': openingBalance,
          'fee': 0,
          'kind': 'transfer',
          'transaction_type': 'person_opening',
          'created_at': now,
        });
        final entries = openingDirection == 'receivable'
            ? [
                LedgerEntry(accountId: controlId, debit: openingBalance, personId: personId),
                LedgerEntry(accountId: clearingId, credit: openingBalance),
              ]
            : [
                LedgerEntry(accountId: clearingId, debit: openingBalance),
                LedgerEntry(accountId: controlId, credit: openingBalance, personId: personId),
              ];
        await _insertJournalEntries(txn, txId, entries);
        await _assertBalanced(txn, txId);
      }
      return personId;
    });
  }

  /// Lists people with their signed ledger balance. Positive means receivable
  /// from the person; negative means payable to the person.
  Future<List<Map<String, Object?>>> getPeople({
    bool includeInactive = false,
  }) async {
    final db = await database;
    return db.rawQuery('''
      SELECT p.id, p.full_name, p.phone, p.note, p.is_active,
        p.created_at, p.updated_at,
        COALESCE((SELECT SUM(e.debit - e.credit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.name = 'طلب از اشخاص'), 0) AS receivable_balance,
        COALESCE((SELECT SUM(e.credit - e.debit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.name = 'بدهی به اشخاص'), 0) AS payable_balance,
        COALESCE((SELECT SUM(e.credit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id JOIN journal_transactions t ON t.id = e.transaction_id WHERE e.person_id = p.id AND a.name = 'بدهی به اشخاص' AND t.transaction_type = 'person_receipt'), 0) AS total_received,
        COALESCE((SELECT SUM(e.debit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id JOIN journal_transactions t ON t.id = e.transaction_id WHERE e.person_id = p.id AND a.name = 'طلب از اشخاص' AND t.transaction_type = 'person_payment'), 0) AS total_paid,
        COALESCE((SELECT SUM(e.debit - e.credit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.name = 'طلب از اشخاص'), 0) -
        COALESCE((SELECT SUM(e.credit - e.debit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.name = 'بدهی به اشخاص'), 0) AS net_balance
      FROM people p
      WHERE (? = 1 OR p.is_active = 1)
      ORDER BY p.is_active DESC, p.full_name COLLATE NOCASE, p.id
    ''', [includeInactive ? 1 : 0]);
  }

  Future<List<Map<String, Object?>>> getCounterpartyItems(int personId) async {
    final db = await database;
    await getPerson(personId);
    return db.rawQuery('''
      SELECT i.*, COALESCE((SELECT SUM(s.amount) FROM counterparty_settlements s WHERE s.item_id = i.id), 0) AS settled_amount
      FROM counterparty_items i WHERE i.person_id = ?
      ORDER BY CASE i.status WHEN 'open' THEN 0 WHEN 'partial' THEN 1 ELSE 2 END,
        i.due_date IS NULL, i.due_date, i.id DESC
    ''', [personId]);
  }

  Future<int> createCounterpartyItem({
    required int personId, required String direction, required String title,
    required int amount, required int categoryAccountId,
    DateTime? dueDate, DateTime? transactionDate,
  }) async {
    if (direction != 'receivable' && direction != 'payable') throw ArgumentError('نوع پرونده نامعتبر است');
    if (title.trim().isEmpty) throw ArgumentError('شرح طلب یا بدهی الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    final db = await database;
    return db.transaction((txn) async {
      final person = await txn.query('people', columns: ['id','is_active'], where: 'id = ?', whereArgs: [personId], limit: 1);
      if (person.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
      if (person.first['is_active'] != 1) throw StateError('برای شخص غیرفعال پرونده جدید ثبت نمی‌شود');
      final categoryType = direction == 'receivable' ? 'income' : 'expense';
      final category = await txn.query('accounts', where: 'id = ? AND type = ? AND parent_id IS NOT NULL', whereArgs: [categoryAccountId, categoryType], limit: 1);
      if (category.isEmpty) throw StateError('حساب مقابل معتبر نیست');
      final childCount = Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM accounts WHERE parent_id = ?', [categoryAccountId])) ?? 0;
      if (childCount > 0) throw StateError('برای ثبت، حساب تفصیلی را انتخاب کنید');
      final controlName = direction == 'receivable' ? 'طلب از اشخاص' : 'بدهی به اشخاص';
      final controlRows = await txn.query('accounts', where: 'name = ? AND type = ? AND parent_id IS NOT NULL', whereArgs: [controlName, direction == 'receivable' ? 'asset' : 'liability'], limit: 1);
      if (controlRows.isEmpty) throw StateError('حساب کنترلی ' + controlName + ' یافت نشد');
      final controlId = controlRows.first['id'] as int;
      final date = (transactionDate ?? DateTime.now()).toIso8601String();
      final txId = await txn.insert('journal_transactions', {
        'title': title.trim(), 'amount': amount, 'fee': 0, 'kind': 'transfer',
        'transaction_type': direction, 'created_at': date,
      });
      final entries = direction == 'receivable'
        ? [LedgerEntry(accountId: controlId, debit: amount, personId: personId), LedgerEntry(accountId: categoryAccountId, credit: amount)]
        : [LedgerEntry(accountId: categoryAccountId, debit: amount), LedgerEntry(accountId: controlId, credit: amount, personId: personId)];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      return txn.insert('counterparty_items', {
        'person_id': personId, 'direction': direction, 'title': title.trim(),
        'original_amount': amount, 'remaining_amount': amount,
        'due_date': dueDate?.toIso8601String(), 'control_account_id': controlId,
        'category_account_id': categoryAccountId, 'created_transaction_id': txId,
        'status': 'open', 'created_at': date, 'updated_at': date,
      });
    });
  }

  /// Records a cash/bank movement directly against the person's running balance.
  /// A receipt increases the payable balance; a payment increases the receivable.
  Future<int> addPersonCashTransaction({
    required int personId,
    required String direction,
    required int amount,
    required int financialAccountId,
    DateTime? transactionDate,
    String? note,
  }) async {
    if (direction != 'receipt' && direction != 'payment') {
      throw ArgumentError('نوع گردش شخص نامعتبر است');
    }
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    final db = await database;
    return db.transaction((txn) async {
      final people = await txn.query('people',
          columns: ['id', 'full_name', 'is_active'],
          where: 'id = ?', whereArgs: [personId], limit: 1);
      if (people.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
      if (people.first['is_active'] != 1) throw StateError('شخص غیرفعال است');
      await _validateAssetAccounts(txn, [financialAccountId]);
      final controlName = direction == 'receipt' ? 'بدهی به اشخاص' : 'طلب از اشخاص';
      final controlType = direction == 'receipt' ? 'liability' : 'asset';
      final controlId = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT id FROM accounts WHERE name = ? AND type = ? AND parent_id IS NOT NULL LIMIT 1',
        [controlName, controlType],
      ));
      if (controlId == null) throw StateError('حساب کنترلی اشخاص یافت نشد');
      final date = (transactionDate ?? DateTime.now()).toIso8601String();
      final personName = people.first['full_name'] as String;
      final title = note?.trim().isNotEmpty == true
          ? note!.trim()
          : (direction == 'receipt' ? 'دریافت از $personName' : 'پرداخت به $personName');
      final txId = await txn.insert('journal_transactions', {
        'title': title,
        'amount': amount,
        'fee': 0,
        'kind': 'transfer',
        'transaction_type': direction == 'receipt' ? 'person_receipt' : 'person_payment',
        'created_at': date,
      });
      final entries = direction == 'receipt'
          ? [
              LedgerEntry(accountId: financialAccountId, debit: amount),
              LedgerEntry(accountId: controlId, credit: amount, personId: personId),
            ]
          : [
              LedgerEntry(accountId: controlId, debit: amount, personId: personId),
              LedgerEntry(accountId: financialAccountId, credit: amount),
            ];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      return txId;
    });
  }

  Future<int> settleCounterpartyItem({
    required int itemId, required int amount, required int financialAccountId,
    DateTime? settlementDate, String? note,
  }) async {
    if (amount <= 0) throw ArgumentError('مبلغ تسویه باید بیشتر از صفر باشد');
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('counterparty_items', where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) throw StateError('پرونده طلب/بدهی پیدا نشد');
      final item = rows.first;
      final remaining = item['remaining_amount'] as int;
      if (remaining <= 0 || item['status'] == 'settled') throw StateError('این پرونده تسویه شده است');
      if (amount > remaining) throw StateError('مبلغ تسویه از مانده پرونده بیشتر است');
      await _validateAssetAccounts(txn, [financialAccountId]);
      final financial = await txn.query(
        'accounts',
        columns: ['id', 'name', 'account_kind'],
        where: 'id = ?',
        whereArgs: [financialAccountId],
        limit: 1,
      );
      if (financial.isEmpty ||
          (financial.first['account_kind'] == null &&
              financial.first['name'] != 'کیف پول نقدی')) {
        throw StateError('برای تسویه، حساب بانکی، نقدی یا کیف پول را انتخاب کنید');
      }
      final direction = item['direction'] as String;
      final personId = item['person_id'] as int;
      final controlId = item['control_account_id'] as int;
      final date = (settlementDate ?? DateTime.now()).toIso8601String();
      final type = direction == 'receivable' ? 'receivable_settlement' : 'payable_settlement';
      final txId = await txn.insert('journal_transactions', {
        'title': note?.trim().isNotEmpty == true ? note!.trim() : 'تسویه پرونده',
        'amount': amount, 'fee': 0, 'kind': 'transfer',
        'transaction_type': type, 'created_at': date,
      });
      final entries = direction == 'receivable'
        ? [LedgerEntry(accountId: financialAccountId, debit: amount), LedgerEntry(accountId: controlId, credit: amount, personId: personId)]
        : [LedgerEntry(accountId: controlId, debit: amount, personId: personId), LedgerEntry(accountId: financialAccountId, credit: amount)];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      await txn.insert('counterparty_settlements', {'item_id': itemId, 'transaction_id': txId, 'amount': amount, 'settled_at': date});
      final left = remaining - amount;
      await txn.update('counterparty_items', {'remaining_amount': left, 'status': left == 0 ? 'settled' : 'partial', 'updated_at': date}, where: 'id = ?', whereArgs: [itemId]);
      return txId;
    });
  }

  Future<Map<String, Object?>> getPerson(int personId) async {
    final db = await database;
    final rows = await db.query(
      'people',
      where: 'id = ?',
      whereArgs: [personId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
    return rows.first;
  }

  Future<void> updatePerson({
    required int personId,
    required String fullName,
    String? phone,
    String? note,
  }) async {
    final name = fullName.trim();
    if (name.isEmpty) throw ArgumentError('نام شخص الزامی است');
    final db = await database;
    final existing = await db.query(
      'people',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [personId],
      limit: 1,
    );
    if (existing.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
    final cleanPhone = phone?.trim();
    final cleanNote = note?.trim();
    await db.update(
      'people',
      {
        'full_name': name,
        'phone': cleanPhone == null || cleanPhone.isEmpty ? null : cleanPhone,
        'note': cleanNote == null || cleanNote.isEmpty ? null : cleanNote,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [personId],
    );
  }

  Future<void> setPersonActive({
    required int personId,
    required bool isActive,
  }) async {
    final db = await database;
    final changed = await db.update(
      'people',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [personId],
    );
    if (changed == 0) throw StateError('شخص موردنظر پیدا نشد');
  }

  /// A person with journal history is retained; use inactive status instead.
  Future<void> deletePerson(int personId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'people',
        where: 'id = ?',
        whereArgs: [personId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
      final linkedEntries = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM journal_entries WHERE person_id = ?',
        [personId],
      )) ?? 0;
      if (linkedEntries > 0) {
        throw StateError('این شخص سابقه مالی دارد؛ به‌جای حذف، غیرفعالش کنید');
      }
      await txn.delete('people', where: 'id = ?', whereArgs: [personId]);
    });
  }

  Future<List<Map<String, Object?>>> getPersonLedger(int personId) async {
    final db = await database;
    await getPerson(personId);
    return db.rawQuery('''
      SELECT e.id AS entry_id, e.transaction_id, e.account_id,
        a.name AS account_name, e.debit, e.credit,
        t.title, t.kind, t.amount, t.fee, t.note, t.created_at
      FROM journal_entries e
      JOIN journal_transactions t ON t.id = e.transaction_id
      JOIN accounts a ON a.id = e.account_id
      WHERE e.person_id = ?
      ORDER BY t.created_at DESC, e.id DESC
    ''', [personId]);
  }

  Future<void> close() async {
    final current = _db;
    _db = null;
    if (current != null) await current.close();
  }

  Future<void> deleteAccount(int id) async {
    final db = await database;
    final rows =
        await db.query('accounts', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty || rows.first['is_system'] == 1)
      throw StateError('حساب اصلی یا پیش‌فرض قابل حذف نیست');
    final used = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM journal_entries WHERE account_id = ?',
      [id],
    ));
    final children = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
      [id],
    ));
    if ((used ?? 0) > 0 || (children ?? 0) > 0) {
      throw StateError('این حساب سابقه مالی یا زیرحساب دارد و قابل حذف نیست');
    }
    await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
  }
}
