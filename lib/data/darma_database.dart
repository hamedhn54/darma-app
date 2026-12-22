import 'dart:math';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../domain/ledger_entry.dart';

class DarmaDatabase {
  static const int currentVersion = 25;
  DarmaDatabase._({String? databasePath}) : _databasePath = databasePath;
  static final DarmaDatabase instance = DarmaDatabase._();

  /// Creates an isolated database instance for SQLite integration tests.
  factory DarmaDatabase.forTesting({required String databasePath}) {
    return DarmaDatabase._(databasePath: databasePath);
  }

  final String? _databasePath;
  Database? _db;

  Future<String> prepareForBackup() async {
    final db = await database;
    final checkpoint = await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    if (checkpoint.isNotEmpty && (checkpoint.first['busy'] as num? ?? 0) != 0) {
      throw StateError(
          'پایگاه داده در حال استفاده است؛ کمی بعد دوباره تلاش کنید');
    }
    final path = _databasePath ?? p.join(await getDatabasesPath(), 'darma.db');
    await closeForMaintenance();
    return path;
  }

  Future<void> closeForMaintenance() async {
    final current = _db;
    _db = null;
    if (current != null && current.isOpen) await current.close();
  }

  Future<void> reopenAfterMaintenance() async {
    await closeForMaintenance();
    await database;
  }

  /// Permanently removes user-entered records and rebuilds a clean default database.
  Future<void> resetToDefaults() async {
    // Use the resolved SQLite path; test databases may be opened from relative paths.
    final path = (await database).path;
    await closeForMaintenance();
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    }
    if (_databasePath == null) {
      final attachments =
          Directory(p.join(p.dirname(path), 'loan_attachments'));
      if (await attachments.exists()) await attachments.delete(recursive: true);
    }
    await database;
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    final path = _databasePath ?? p.join(await getDatabasesPath(), 'darma.db');
    _db = await openDatabase(
      path,
      version: currentVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
        await _createFinancePerformanceIndexes(db);
        await _createFinancialGoalsSchema(db);
        await _createFinancialPlanningV2Schema(db);
        await _createFinancialGoalMovementTriggers(db);
        await _createFinancialYearSchema(db);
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
        await _ensureBankAdjustmentAccount(db);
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
          await db.execute(
              "ALTER TABLE journal_transactions ADD COLUMN transaction_type TEXT NOT NULL DEFAULT 'standard'");
          await _createCounterpartySchema(db);
        }
        if (oldVersion < 9) await _createLoanSchema(db);
        if (oldVersion < 10) {
          final loanPaymentColumns =
              await db.rawQuery('PRAGMA table_info(loan_payments)');
          final hasInterestDiscount = loanPaymentColumns.any(
            (column) => column['name'] == 'interest_discount_amount',
          );
          if (!hasInterestDiscount) {
            await db.execute(
              'ALTER TABLE loan_payments ADD COLUMN interest_discount_amount INTEGER NOT NULL DEFAULT 0',
            );
          }
        }
        if (oldVersion < 12) await _createCreditPurchaseSchema(db);
        if (oldVersion < 13) {
          await _createBankReconciliationSchema(db);
          await _ensureBankAdjustmentAccount(db);
        }
        if (oldVersion < 14) await _createBudgetSchema(db);
        if (oldVersion < 15) await _createBankSmsInboxSchema(db);
        if (oldVersion < 16) await _createFinancialGoalsSchema(db);
        if (oldVersion < 17) await _createFinancialPlanningV2Schema(db);
        if (oldVersion < 18) {
          final contributionColumns = await db.rawQuery(
            'PRAGMA table_info(financial_goal_contributions)',
          );
          final existingContributionColumns = contributionColumns
              .map((column) => column['name'] as String)
              .toSet();
          if (!existingContributionColumns.contains('movement_type')) {
            await db.execute(
              "ALTER TABLE financial_goal_contributions ADD COLUMN movement_type TEXT NOT NULL DEFAULT 'legacy'",
            );
          }
          if (!existingContributionColumns.contains('transaction_id')) {
            await db.execute(
              'ALTER TABLE financial_goal_contributions ADD COLUMN transaction_id INTEGER REFERENCES journal_transactions(id) ON DELETE CASCADE',
            );
          }
          if (!existingContributionColumns.contains('source_account_id')) {
            await db.execute(
              'ALTER TABLE financial_goal_contributions ADD COLUMN source_account_id INTEGER',
            );
          }
          if (!existingContributionColumns.contains('counter_account_id')) {
            await db.execute(
              'ALTER TABLE financial_goal_contributions ADD COLUMN counter_account_id INTEGER',
            );
          }
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_goal_contribution_transaction ON financial_goal_contributions(transaction_id)',
          );
        }
        if (oldVersion < 19) await _createFinancialGoalMovementTriggers(db);
        if (oldVersion < 11) {
          await db.execute(
              "ALTER TABLE journal_transactions ADD COLUMN recorded_at TEXT NOT NULL DEFAULT ''");
          await db.execute(
              "UPDATE journal_transactions SET recorded_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE recorded_at = ''");
          await db.execute('''
            CREATE TRIGGER journal_transactions_recorded_at_insert
            AFTER INSERT ON journal_transactions
            WHEN NEW.recorded_at = ''
            BEGIN
              UPDATE journal_transactions
              SET recorded_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
              WHERE id = NEW.id;
            END
          ''');
          await db.execute('''
            CREATE TRIGGER journal_transactions_recorded_at_update
            AFTER UPDATE OF title, amount, fee, kind, transaction_type, note, created_at
            ON journal_transactions
            BEGIN
              UPDATE journal_transactions
              SET recorded_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
              WHERE id = NEW.id;
            END
          ''');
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
        if (oldVersion < 20) {
          await _ensureLoanLiabilityCategory(db);
          await _seedDefaultAccounts(db);
          await _ensureBankAdjustmentAccount(db);
        }
        if (oldVersion < 21) {
          // Some intermediate/test databases already contain one or both columns.
          // Make the migration idempotent so upgrades never fail on duplicate columns.
          final accountColumns =
              await db.rawQuery('PRAGMA table_info(accounts)');
          final existingAccountColumns =
              accountColumns.map((column) => column['name'] as String).toSet();
          if (!existingAccountColumns.contains('person_id')) {
            await db.execute(
              'ALTER TABLE accounts ADD COLUMN person_id INTEGER REFERENCES people(id) ON DELETE CASCADE',
            );
          }
          if (!existingAccountColumns.contains('person_balance_type')) {
            await db.execute(
              'ALTER TABLE accounts ADD COLUMN person_balance_type TEXT',
            );
          }
          await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_accounts_person_subledger ON accounts(person_id, person_balance_type) WHERE person_id IS NOT NULL',
          );
          await _migratePersonSubledgers(db);
        }
        if (oldVersion < 22) {
          final loanColumns = await db.rawQuery('PRAGMA table_info(loans)');
          final names = loanColumns.map((c) => c['name'] as String).toSet();
          if (!names.contains('period_unit')) {
            await db.execute(
                "ALTER TABLE loans ADD COLUMN period_unit TEXT NOT NULL DEFAULT 'monthly'");
          }
          if (!names.contains('period_interval')) {
            await db.execute(
                'ALTER TABLE loans ADD COLUMN period_interval INTEGER NOT NULL DEFAULT 1');
          }
          await db.execute(
              "UPDATE loans SET period_unit='weekly' WHERE period='weekly' AND period_unit='monthly'");
          await _createFinancialYearSchema(db);
        }
        if (oldVersion < 23) {
          final creditColumns =
              await db.rawQuery('PRAGMA table_info(credit_purchases)');
          final creditColumnNames =
              creditColumns.map((column) => column['name'] as String).toSet();
          if (!creditColumnNames.contains('period_interval')) {
            await db.execute(
              'ALTER TABLE credit_purchases ADD COLUMN period_interval INTEGER NOT NULL DEFAULT 1 CHECK(period_interval > 0)',
            );
          }
        }
        if (oldVersion < 24) {
          final platformColumns =
              await db.rawQuery('PRAGMA table_info(credit_platforms)');
          final platformColumnNames =
              platformColumns.map((column) => column['name'] as String).toSet();
          if (!platformColumnNames.contains('credit_limit')) {
            await db.execute(
              'ALTER TABLE credit_platforms ADD COLUMN credit_limit INTEGER NOT NULL DEFAULT 0 CHECK(credit_limit >= 0)',
            );
          }
          // The bank name becomes the canonical display name for existing bank accounts.
          await db.execute("""
            UPDATE accounts
            SET name = TRIM(bank_name)
            WHERE account_kind = 'bank'
              AND bank_name IS NOT NULL
              AND TRIM(bank_name) <> ''
          """);
        }
        if (oldVersion < 25) await _createFinancePerformanceIndexes(db);
      },
    );
    return _db!;
  }

  Future<void> _createFinancePerformanceIndexes(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_loan_installments_loan_status_due ON loan_installments(loan_id, status, due_date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_loan_installments_status_due_loan ON loan_installments(status, due_date, loan_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_credit_installments_purchase_paid ON credit_purchase_installments(purchase_id, paid_amount, amount)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_credit_installments_status_due_purchase ON credit_purchase_installments(status, due_date, purchase_id)',
    );
  }

  Future<void> _createFinancialYearSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS financial_years (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      jalali_year INTEGER NOT NULL UNIQUE,
      title TEXT NOT NULL,
      start_date TEXT NOT NULL,
      end_date TEXT NOT NULL,
      is_closed INTEGER NOT NULL DEFAULT 0 CHECK(is_closed IN (0,1)),
      created_at TEXT NOT NULL
    )''');
    final currentYear = Jalali.now().year;
    final existing = await db.query('financial_years',
        where: 'jalali_year = ?', whereArgs: [currentYear], limit: 1);
    if (existing.isEmpty) {
      final start = Jalali(currentYear, 1, 1).toDateTime();
      final end = Jalali(currentYear + 1, 1, 1).toDateTime();
      await db.insert('financial_years', {
        'jalali_year': currentYear,
        'title': 'سال مالی $currentYear',
        'start_date': start.toIso8601String(),
        'end_date': end.toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
      });
    }
  }

  Future<List<Map<String, Object?>>> getFinancialYears() async {
    final db = await database;
    await _createFinancialYearSchema(db);
    return db.query('financial_years', orderBy: 'jalali_year DESC');
  }

  Future<Map<String, Object?>> ensureFinancialYear(int jalaliYear) async {
    final db = await database;
    await _createFinancialYearSchema(db);
    final start = Jalali(jalaliYear, 1, 1).toDateTime();
    final end = Jalali(jalaliYear + 1, 1, 1).toDateTime();
    await db.insert(
        'financial_years',
        {
          'jalali_year': jalaliYear,
          'title': 'سال مالی $jalaliYear',
          'start_date': start.toIso8601String(),
          'end_date': end.toIso8601String(),
          'created_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore);
    final rows = await db.query('financial_years',
        where: 'jalali_year = ?', whereArgs: [jalaliYear], limit: 1);
    return rows.single;
  }

  Future<List<Map<String, Object?>>> getTransactionsForFinancialYear(
      int jalaliYear) async {
    final year = await ensureFinancialYear(jalaliYear);
    final db = await database;
    return db.rawQuery('''
      SELECT t.*, COALESCE(SUM(e.debit),0) AS debit_total,
        COALESCE(SUM(e.credit),0) AS credit_total
      FROM journal_transactions t
      LEFT JOIN journal_entries e ON e.transaction_id = t.id
      WHERE datetime(t.created_at) >= datetime(?)
        AND datetime(t.created_at) < datetime(?)
      GROUP BY t.id
      ORDER BY datetime(t.created_at) DESC, t.id DESC
    ''', [year['start_date'], year['end_date']]);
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
        person_id INTEGER REFERENCES people(id) ON DELETE CASCADE,
        person_balance_type TEXT CHECK(person_balance_type IN ('receivable','payable')),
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
        created_at TEXT NOT NULL,
        recorded_at TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TRIGGER journal_transactions_recorded_at_insert
      AFTER INSERT ON journal_transactions
      WHEN NEW.recorded_at = ''
      BEGIN
        UPDATE journal_transactions
        SET recorded_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE id = NEW.id;
      END
    ''');
    await db.execute('''
      CREATE TRIGGER journal_transactions_recorded_at_update
      AFTER UPDATE OF title, amount, fee, kind, transaction_type, note, created_at
      ON journal_transactions
      BEGIN
        UPDATE journal_transactions
        SET recorded_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE id = NEW.id;
      END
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
    await _createLoanSchema(db);
    await _createCreditPurchaseSchema(db);
    await _createBankReconciliationSchema(db);
    await _createBudgetSchema(db);
    await _createBankSmsInboxSchema(db);
  }

  Future<void> _createBankSmsInboxSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE bank_sms_inbox (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      message_key TEXT NOT NULL UNIQUE,
      sender TEXT NOT NULL,
      body TEXT NOT NULL,
      received_at TEXT NOT NULL,
      direction TEXT NOT NULL CHECK(direction IN ('income','expense')),
      amount INTEGER NOT NULL CHECK(amount > 0),
      account_suffix TEXT,
      bank_name TEXT,
      status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','recorded','ignored')),
      transaction_id INTEGER,
      created_at TEXT NOT NULL,
      FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE SET NULL
    )''');
    await db.execute(
        'CREATE INDEX idx_bank_sms_status_received ON bank_sms_inbox(status, received_at DESC)');
  }

  Future<void> saveBankSmsMessages(List<Map<String, Object?>> messages) async {
    if (messages.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final message in messages) {
      batch.insert(
          'bank_sms_inbox',
          {
            'message_key': message['message_key'],
            'sender': message['sender'],
            'body': message['body'],
            'received_at': message['received_at'],
            'direction': message['direction'],
            'amount': message['amount'],
            'account_suffix': message['account_suffix'],
            'bank_name': message['bank_name'],
            'status': 'pending',
            'created_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Map<String, Object?>>> getBankSmsInbox(
      {String status = 'all'}) async {
    final db = await database;
    if (status == 'all') {
      return db.query('bank_sms_inbox', orderBy: 'received_at DESC, id DESC');
    }
    return db.query('bank_sms_inbox',
        where: 'status = ?',
        whereArgs: [status],
        orderBy: 'received_at DESC, id DESC');
  }

  Future<int> getPendingBankSmsCount() async {
    final db = await database;
    return Sqflite.firstIntValue(await db.rawQuery(
          "SELECT COUNT(*) FROM bank_sms_inbox WHERE status = 'pending'",
        )) ??
        0;
  }

  Future<void> setBankSmsStatus(int id, String status) async {
    if (!['pending', 'recorded', 'ignored'].contains(status)) {
      throw ArgumentError('وضعیت پیامک نامعتبر است');
    }
    final db = await database;
    final changed = await db.update('bank_sms_inbox', {'status': status},
        where: 'id = ?', whereArgs: [id]);
    if (changed == 0) throw StateError('پیامک موردنظر پیدا نشد');
  }

  Future<void> deleteBankSms(int id) async {
    final db = await database;
    await db.delete('bank_sms_inbox', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> recordBankSms({
    required int inboxId,
    required String title,
    required int amount,
    required String kind,
    required int categoryAccountId,
    required int financialAccountId,
    required DateTime transactionDate,
  }) async {
    if (title.trim().isEmpty || amount <= 0) {
      throw ArgumentError('شرح و مبلغ تراکنش معتبر نیست');
    }
    if (kind != 'income' && kind != 'expense') {
      throw ArgumentError('نوع تراکنش نامعتبر است');
    }
    final db = await database;
    return db.transaction((txn) async {
      final smsRows = await txn.query('bank_sms_inbox',
          where: "id = ? AND status = 'pending'",
          whereArgs: [inboxId],
          limit: 1);
      if (smsRows.isEmpty) throw StateError('این پیامک قبلاً پردازش شده است');
      final categories = await txn.query('accounts',
          where: 'id = ? AND type = ? AND parent_id IS NOT NULL',
          whereArgs: [categoryAccountId, kind],
          limit: 1);
      if (categories.isEmpty) throw StateError('سرفصل انتخاب‌شده معتبر نیست');
      final children = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
              [categoryAccountId])) ??
          0;
      if (children > 0) {
        throw StateError('برای ثبت، حساب تفصیلی را انتخاب کنید');
      }
      await _validateAssetAccounts(txn, [financialAccountId]);
      final id = await txn.insert('journal_transactions', {
        'title': title.trim(),
        'amount': amount,
        'fee': 0,
        'kind': kind,
        'transaction_type': 'standard',
        'note': 'ثبت از صندوق پیامک بانکی',
        'created_at': transactionDate.toIso8601String(),
      });
      final entries = kind == 'income'
          ? TransactionJournal.income(
              financialAccountId: financialAccountId,
              incomeAccountId: categoryAccountId,
              amount: amount)
          : TransactionJournal.expense(
              financialAccountId: financialAccountId,
              expenseAccountId: categoryAccountId,
              amount: amount,
              fee: 0,
              feeAccountId: 0);
      await _insertJournalEntries(txn, id, entries);
      await _assertBalanced(txn, id);
      await txn.update(
          'bank_sms_inbox',
          {
            'status': 'recorded',
            'transaction_id': id,
          },
          where: 'id = ?',
          whereArgs: [inboxId]);
      return id;
    });
  }

  Future<void> _createBudgetSchema(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE budgets (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      month_key TEXT NOT NULL,
      account_id INTEGER NOT NULL,
      amount INTEGER NOT NULL CHECK(amount > 0),
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      UNIQUE(month_key, account_id),
      FOREIGN KEY(account_id) REFERENCES accounts(id) ON DELETE RESTRICT
    )''');
    await db.execute('''CREATE TABLE budget_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      month_key TEXT NOT NULL,
      account_id INTEGER NOT NULL,
      action TEXT NOT NULL CHECK(action IN ('create','update','delete','transfer_in','transfer_out')),
      amount INTEGER NOT NULL DEFAULT 0,
      old_amount INTEGER,
      new_amount INTEGER,
      note TEXT,
      created_at TEXT NOT NULL
    )''');
    await db.execute('CREATE INDEX idx_budgets_month ON budgets(month_key)');
    await db.execute(
        'CREATE INDEX idx_budget_history_month ON budget_history(month_key, created_at)');
  }

  Future<void> _createFinancialGoalsSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE financial_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        target_amount INTEGER NOT NULL CHECK(target_amount > 0),
        target_date TEXT,
        account_id INTEGER,
        manual_progress INTEGER NOT NULL DEFAULT 0 CHECK(manual_progress >= 0),
        status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','paused','completed')),
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY(account_id) REFERENCES accounts(id) ON DELETE SET NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_financial_goals_status ON financial_goals(status, target_date)');
  }

  Future<void> _createFinancialGoalMovementTriggers(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS financial_goal_movement_insert
      AFTER INSERT ON journal_entries
      BEGIN
        INSERT INTO financial_goal_contributions(
          goal_id,amount,contribution_date,note,movement_type,transaction_id,
          source_account_id,counter_account_id,created_at
        )
        SELECT g.id,ABS(NEW.debit-NEW.credit),t.created_at,t.note,
          CASE WHEN NEW.debit>NEW.credit THEN 'funding' ELSE 'withdrawal' END,
          NEW.transaction_id,NULL,NULL,strftime('%Y-%m-%dT%H:%M:%fZ','now')
        FROM financial_goals g
        JOIN journal_transactions t ON t.id=NEW.transaction_id
        WHERE g.account_id=NEW.account_id AND NEW.debit!=NEW.credit;

        UPDATE financial_goal_contributions
        SET source_account_id=CASE
              WHEN movement_type='funding' THEN (
                SELECT e.account_id FROM journal_entries e
                JOIN accounts a ON a.id=e.account_id
                WHERE e.transaction_id=NEW.transaction_id
                  AND e.account_id!=(SELECT account_id FROM financial_goals WHERE id=financial_goal_contributions.goal_id)
                  AND a.type='asset' AND e.credit>0 LIMIT 1
              )
              ELSE (SELECT account_id FROM financial_goals WHERE id=financial_goal_contributions.goal_id)
            END,
            counter_account_id=CASE
              WHEN movement_type='funding' THEN (SELECT account_id FROM financial_goals WHERE id=financial_goal_contributions.goal_id)
              ELSE (
                SELECT e.account_id FROM journal_entries e
                JOIN accounts a ON a.id=e.account_id
                WHERE e.transaction_id=NEW.transaction_id
                  AND e.account_id!=(SELECT account_id FROM financial_goals WHERE id=financial_goal_contributions.goal_id)
                  AND a.type='asset' AND e.debit>0 LIMIT 1
              )
            END
        WHERE transaction_id=NEW.transaction_id;

        SELECT CASE WHEN EXISTS(
          SELECT 1 FROM financial_goals g
          JOIN accounts a ON a.id=g.account_id
          WHERE g.account_id=NEW.account_id
            AND COALESCE(a.opening_balance,0)+COALESCE((
              SELECT SUM(e.debit-e.credit) FROM journal_entries e WHERE e.account_id=a.id
            ),0)<0
        ) THEN RAISE(ABORT,'موجودی حساب اختصاصی هدف کافی نیست') END;
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS financial_goal_movement_delete
      AFTER DELETE ON journal_entries
      BEGIN
        DELETE FROM financial_goal_contributions
        WHERE transaction_id=OLD.transaction_id;
      END
    ''');
    await db.execute('''
      INSERT INTO financial_goal_contributions(
        goal_id,amount,contribution_date,note,movement_type,transaction_id,
        source_account_id,counter_account_id,created_at
      )
      SELECT g.id,ABS(e.debit-e.credit),t.created_at,t.note,
        CASE WHEN e.debit>e.credit THEN 'funding' ELSE 'withdrawal' END,
        t.id,
        CASE WHEN e.credit>e.debit THEN g.account_id ELSE (
          SELECT e2.account_id FROM journal_entries e2
          JOIN accounts a2 ON a2.id=e2.account_id
          WHERE e2.transaction_id=t.id AND e2.account_id!=g.account_id
            AND a2.type='asset' AND e2.credit>0 LIMIT 1
        ) END,
        CASE WHEN e.debit>e.credit THEN g.account_id ELSE (
          SELECT e2.account_id FROM journal_entries e2
          JOIN accounts a2 ON a2.id=e2.account_id
          WHERE e2.transaction_id=t.id AND e2.account_id!=g.account_id
            AND a2.type='asset' AND e2.debit>0 LIMIT 1
        ) END,
        t.created_at
      FROM financial_goals g
      JOIN journal_entries e ON e.account_id=g.account_id
      JOIN journal_transactions t ON t.id=e.transaction_id
      WHERE e.debit!=e.credit
        AND NOT EXISTS(
          SELECT 1 FROM financial_goal_contributions c
          WHERE c.goal_id=g.id AND c.transaction_id=t.id
        )
    ''');
  }

  Future<String?> getFinancialGoalTitleForAccount(int accountId) async {
    final rows = await (await database).query('financial_goals',
        columns: ['title'],
        where: 'account_id=?',
        whereArgs: [accountId],
        limit: 1);
    return rows.isEmpty ? null : rows.first['title'] as String?;
  }

  Future<void> _createFinancialPlanningV2Schema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE planned_financial_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        amount INTEGER NOT NULL CHECK(amount > 0),
        direction TEXT NOT NULL CHECK(direction IN ('income','expense')),
        event_date TEXT NOT NULL,
        recurrence TEXT NOT NULL DEFAULT 'none' CHECK(recurrence IN ('none','weekly','monthly','yearly')),
        reminder_enabled INTEGER NOT NULL DEFAULT 1 CHECK(reminder_enabled IN (0,1)),
        reminder_days_before INTEGER NOT NULL DEFAULT 1 CHECK(reminder_days_before BETWEEN 0 AND 365),
        status TEXT NOT NULL DEFAULT 'planned' CHECK(status IN ('planned','completed','cancelled')),
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_planned_events_date ON planned_financial_events(event_date,status)');
    await db.execute('''
      CREATE TABLE planned_event_occurrences (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_id INTEGER NOT NULL,
        occurrence_date TEXT NOT NULL,
        status TEXT NOT NULL CHECK(status IN ('completed','skipped')),
        updated_at TEXT NOT NULL,
        FOREIGN KEY(event_id) REFERENCES planned_financial_events(id) ON DELETE CASCADE,
        UNIQUE(event_id,occurrence_date)
      )
    ''');
    await db.execute('''
      CREATE TABLE financial_goal_contributions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        goal_id INTEGER NOT NULL,
        amount INTEGER NOT NULL CHECK(amount > 0),
        contribution_date TEXT NOT NULL,
        note TEXT,
        movement_type TEXT NOT NULL DEFAULT 'legacy' CHECK(movement_type IN ('legacy','funding','withdrawal')),
        transaction_id INTEGER REFERENCES journal_transactions(id) ON DELETE CASCADE,
        source_account_id INTEGER,
        counter_account_id INTEGER,
        created_at TEXT NOT NULL,
        FOREIGN KEY(goal_id) REFERENCES financial_goals(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_goal_contributions_goal_date ON financial_goal_contributions(goal_id,contribution_date,id)');
    await db.execute(
        'CREATE INDEX idx_goal_contribution_transaction ON financial_goal_contributions(transaction_id)');
  }

  Future<void> _createBankReconciliationSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE bank_reconciliations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL,
        transaction_id INTEGER UNIQUE,
        book_balance_before INTEGER NOT NULL,
        actual_balance INTEGER NOT NULL,
        difference INTEGER NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY(account_id) REFERENCES accounts(id) ON DELETE RESTRICT,
        FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE SET NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_bank_reconciliations_account ON bank_reconciliations(account_id, created_at)');
  }

  Future<int> _ensureBankAdjustmentAccount(DatabaseExecutor db) async {
    final columns = (await db.rawQuery('PRAGMA table_info(accounts)'))
        .map((row) => row['name'] as String)
        .toSet();
    if (!columns.containsAll({'id', 'name', 'type', 'parent_id'})) {
      throw StateError(
          'ساختار جدول accounts برای ایجاد تعدیلات بانکی کامل نیست');
    }
    Map<String, Object?> supported(Map<String, Object?> values) =>
        Map.fromEntries(
            values.entries.where((entry) => columns.contains(entry.key)));
    var rootId = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE type='liability' AND parent_id IS NULL LIMIT 1",
    ));
    rootId ??= await db.insert(
        'accounts',
        supported({
          'name': 'بدهی‌ها',
          'type': 'liability',
          'parent_id': null,
          'is_system': 1,
          'created_at': DateTime.now().toIso8601String(),
        }));
    final existing = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE type='liability' AND parent_id=? AND name='تعدیلات بانکی' LIMIT 1",
      [rootId],
    ));
    if (existing != null) return existing;
    return db.insert(
        'accounts',
        supported({
          'name': 'تعدیلات بانکی',
          'type': 'liability',
          'parent_id': rootId,
          'is_system': 1,
          'created_at': DateTime.now().toIso8601String(),
        }));
  }

  Future<void> _createCreditPurchaseSchema(DatabaseExecutor db) async {
    await db.execute(
        '''CREATE TABLE credit_platforms (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL COLLATE NOCASE UNIQUE, liability_account_id INTEGER NOT NULL UNIQUE, credit_limit INTEGER NOT NULL DEFAULT 0 CHECK(credit_limit >= 0), is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)), created_at TEXT NOT NULL, updated_at TEXT NOT NULL, FOREIGN KEY(liability_account_id) REFERENCES accounts(id) ON DELETE RESTRICT)''');
    await db.execute(
        '''CREATE TABLE credit_purchases (id INTEGER PRIMARY KEY AUTOINCREMENT, platform_id INTEGER NOT NULL, title TEXT NOT NULL, purchase_amount INTEGER NOT NULL CHECK(purchase_amount > 0), category_account_id INTEGER NOT NULL, installment_count INTEGER NOT NULL CHECK(installment_count > 0), period TEXT NOT NULL CHECK(period IN ('monthly','weekly')), period_interval INTEGER NOT NULL DEFAULT 1 CHECK(period_interval > 0), first_due_date TEXT NOT NULL, purchased_at TEXT NOT NULL, transaction_id INTEGER NOT NULL UNIQUE, status TEXT NOT NULL DEFAULT 'active', created_at TEXT NOT NULL, updated_at TEXT NOT NULL, FOREIGN KEY(platform_id) REFERENCES credit_platforms(id) ON DELETE RESTRICT, FOREIGN KEY(category_account_id) REFERENCES accounts(id) ON DELETE RESTRICT, FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE RESTRICT)''');
    await db.execute(
        '''CREATE TABLE credit_purchase_installments (id INTEGER PRIMARY KEY AUTOINCREMENT, purchase_id INTEGER NOT NULL, installment_no INTEGER NOT NULL, due_date TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount > 0), paid_amount INTEGER NOT NULL DEFAULT 0 CHECK(paid_amount >= 0), status TEXT NOT NULL DEFAULT 'pending', FOREIGN KEY(purchase_id) REFERENCES credit_purchases(id) ON DELETE CASCADE, UNIQUE(purchase_id, installment_no), CHECK(paid_amount <= amount))''');
    await db.execute(
        '''CREATE TABLE credit_purchase_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, purchase_id INTEGER NOT NULL, transaction_id INTEGER NOT NULL UNIQUE, amount INTEGER NOT NULL CHECK(amount > 0), fee_amount INTEGER NOT NULL DEFAULT 0 CHECK(fee_amount >= 0), paid_at TEXT NOT NULL, FOREIGN KEY(purchase_id) REFERENCES credit_purchases(id) ON DELETE RESTRICT, FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE RESTRICT)''');
    await db.execute(
        '''CREATE TABLE credit_purchase_payment_allocations (id INTEGER PRIMARY KEY AUTOINCREMENT, payment_id INTEGER NOT NULL, installment_id INTEGER NOT NULL, amount INTEGER NOT NULL CHECK(amount > 0), FOREIGN KEY(payment_id) REFERENCES credit_purchase_payments(id) ON DELETE CASCADE, FOREIGN KEY(installment_id) REFERENCES credit_purchase_installments(id) ON DELETE RESTRICT, UNIQUE(payment_id, installment_id))''');
    await db.execute(
        '''CREATE TABLE credit_purchase_payment_attachments (id INTEGER PRIMARY KEY AUTOINCREMENT, payment_id INTEGER NOT NULL, file_name TEXT NOT NULL, file_path TEXT NOT NULL, mime_type TEXT, created_at TEXT NOT NULL, FOREIGN KEY(payment_id) REFERENCES credit_purchase_payments(id) ON DELETE CASCADE)''');
    await db.execute(
        'CREATE INDEX idx_credit_purchase_platform ON credit_purchases(platform_id, status)');
    await db.execute(
        'CREATE INDEX idx_credit_installment_due ON credit_purchase_installments(due_date, status)');
    await db.execute(
        'CREATE INDEX idx_credit_installment_purchase ON credit_purchase_installments(purchase_id, installment_no)');
    await db.execute(
        'CREATE INDEX idx_credit_payment_purchase ON credit_purchase_payments(purchase_id, paid_at)');
  }

  Future<void> _createLoanSchema(DatabaseExecutor db) async {
    await db.execute(
        '''CREATE TABLE loans (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, loan_kind TEXT NOT NULL CHECK(loan_kind IN ('existing','current')), principal_amount INTEGER NOT NULL CHECK(principal_amount > 0), total_interest INTEGER NOT NULL DEFAULT 0, installment_amount INTEGER NOT NULL, installment_count INTEGER NOT NULL, paid_installments INTEGER NOT NULL DEFAULT 0, period TEXT NOT NULL CHECK(period IN ('monthly','weekly')), period_unit TEXT NOT NULL DEFAULT 'monthly', period_interval INTEGER NOT NULL DEFAULT 1 CHECK(period_interval > 0), received_at TEXT NOT NULL, first_due_date TEXT NOT NULL, last_payment_date TEXT, account_id INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'active', created_at TEXT NOT NULL, FOREIGN KEY(account_id) REFERENCES accounts(id))''');
    await db.execute(
        '''CREATE TABLE loan_installments (id INTEGER PRIMARY KEY AUTOINCREMENT, loan_id INTEGER NOT NULL, installment_no INTEGER NOT NULL, due_date TEXT NOT NULL, principal_due INTEGER NOT NULL, interest_due INTEGER NOT NULL, paid_principal INTEGER NOT NULL DEFAULT 0, paid_interest INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'pending', FOREIGN KEY(loan_id) REFERENCES loans(id) ON DELETE RESTRICT, UNIQUE(loan_id, installment_no))''');
    await db.execute(
        '''CREATE TABLE loan_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, loan_id INTEGER NOT NULL, installment_id INTEGER NOT NULL, transaction_id INTEGER NOT NULL UNIQUE, principal_amount INTEGER NOT NULL, interest_amount INTEGER NOT NULL, fee_amount INTEGER NOT NULL DEFAULT 0, interest_discount_amount INTEGER NOT NULL DEFAULT 0, paid_at TEXT NOT NULL, FOREIGN KEY(loan_id) REFERENCES loans(id) ON DELETE RESTRICT, FOREIGN KEY(installment_id) REFERENCES loan_installments(id) ON DELETE RESTRICT, FOREIGN KEY(transaction_id) REFERENCES journal_transactions(id) ON DELETE RESTRICT)''');
    await db.execute(
        '''CREATE TABLE loan_payment_attachments (id INTEGER PRIMARY KEY AUTOINCREMENT, payment_id INTEGER NOT NULL, file_name TEXT NOT NULL, file_path TEXT NOT NULL, mime_type TEXT, created_at TEXT NOT NULL, FOREIGN KEY(payment_id) REFERENCES loan_payments(id) ON DELETE CASCADE)''');
    await db.execute(
        'CREATE INDEX idx_loan_installments_due ON loan_installments(due_date, status)');
    await db.execute(
        'CREATE INDEX idx_loan_installments_loan ON loan_installments(loan_id, installment_no)');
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
    await db.execute(
        'CREATE INDEX idx_counterparty_person_status ON counterparty_items(person_id, status)');
    await db.execute(
        'CREATE INDEX idx_counterparty_due ON counterparty_items(due_date)');
    await db.execute(
        'CREATE INDEX idx_settlements_item ON counterparty_settlements(item_id)');
  }

  Future<void> _seedDefaultAccounts(DatabaseExecutor db) async {
    const defaults = <String, Map<String, List<String>>>{
      'asset': {
        'کیف پول نقدی': [],
        'حساب بانکی': [],
        'کیف پول الکترونیکی': [],
        'پس‌انداز': [],
        'سرمایه‌گذاری': [],
        'طلب از اشخاص': [],
      },
      'liability': {
        'وام‌ها و تسهیلات': [],
        'بدهی به اشخاص': [],
        'خرید اعتباری': [],
        'اقساط پرداختنی': [],
        'بدهی کارت و تسهیلات': [],
        'بدهی‌های جاری': [],
        'سایر بدهی‌ها': [],
      },
      'income': {
        'اجاره ملک': ['اجاره مغازه', 'اجاره خانه', 'سایر'],
        'حقوق': ['حقوق ماهیانه', 'پاداش', 'سایر'],
        'سایر': [],
        'سود بانکی': ['سود سپرده بانکی'],
        'سود سرمایه‌گذاری': [
          'سود سهام',
          'سود صندوق‌های سرمایه‌گذاری',
          'سود اوراق و سایر سرمایه‌گذاری‌ها',
          'سایر'
        ],
        'یارانه، کمک‌ها و هدایا': ['یارانه', 'هدیه', 'سایر'],
        'درآمد خدمات و فعالیت‌های آزاد': [
          'اسنپ',
          'تپسی',
          'پیک موتوری',
          'پیک خودرو',
          'خدمات حمل‌ونقل',
          'خدمات فریلنسری',
          'خدمات فنی و تخصصی',
          'سایر'
        ],
      },
      'expense': {
        'اغذیه و خوراک': [
          'سوپرمارکت',
          'خواربار',
          'نانوایی',
          'میوه و تره‌بار',
          'قصابی',
          'مرغ‌فروشی',
          'لبنیاتی',
          'عطاری',
          'خشکبار',
          'نوشیدنی',
          'رستوران',
          'فست‌فود',
          'کافی‌شاپ',
          'شیرینی و آجیل',
          'سفارش آنلاین غذا',
          'سایر'
        ],
        'مسکن و محل سکونت': [
          'اجاره‌بها',
          'شارژ ساختمان',
          'تعمیرات منزل',
          'لوازم منزل',
          'مبلمان',
          'لوازم آشپزخانه',
          'نظافت',
          'آب',
          'برق',
          'گاز',
          'تلفن ثابت',
          'اینترنت خانگی',
          'سایر'
        ],
        'خودرو': [
          'بنزین و سوخت',
          'تعویض روغن و فیلتر',
          'لوازم مصرفی',
          'مکانیکی',
          'برق خودرو',
          'باتری',
          'لاستیک',
          'پنچرگیری',
          'جلوبندی',
          'صافکاری و نقاشی',
          'کارواش',
          'بیمه شخص ثالث',
          'بیمه بدنه',
          'معاینه فنی',
          'عوارض',
          'پارکینگ',
          'امداد خودرو',
          'سایر'
        ],
        'حمل‌ونقل': [
          'تاکسی',
          'تاکسی اینترنتی',
          'مترو',
          'اتوبوس',
          'قطار',
          'هواپیما',
          'کرایه و اجاره خودرو',
          'سایر'
        ],
        'پوشاک و ظاهر شخصی': [
          'لباس روزمره',
          'لباس رسمی',
          'کفش',
          'کیف',
          'لباس زیر',
          'خیاطی',
          'خشکشویی',
          'آرایشگاه',
          'مراقبت پوست و مو',
          'لوازم آرایشی',
          'عطر',
          'سایر'
        ],
        'درمان و سلامت': [
          'پزشک',
          'دندانپزشکی',
          'داروخانه',
          'آزمایشگاه',
          'تصویربرداری',
          'بیمارستان',
          'فیزیوتراپی',
          'عینک',
          'بیمه درمانی',
          'سایر'
        ],
        'ارتباطات و فناوری': [
          'شارژ تلفن',
          'اینترنت موبایل',
          'خرید و تعمیر گوشی',
          'لوازم جانبی',
          'کامپیوتر و لپ‌تاپ',
          'نرم‌افزار',
          'اشتراک دیجیتال',
          'سایر'
        ],
        'خانواده و فرزندان': [
          'هزینه فرزند',
          'پوشاک فرزند',
          'تغذیه فرزند',
          'لوازم کودک',
          'مهدکودک',
          'مدرسه',
          'کلاس فوق‌برنامه',
          'اسباب‌بازی',
          'کمک‌هزینه خانواده',
          'سایر'
        ],
        'آموزش و توسعه فردی': [
          'شهریه',
          'دوره آموزشی',
          'کلاس زبان',
          'کتاب',
          'لوازم‌التحریر',
          'آزمون',
          'آموزش آنلاین',
          'مشاوره تحصیلی و شغلی',
          'سایر'
        ],
        'فرهنگی و سرگرمی': [
          'سینما',
          'تئاتر',
          'کنسرت',
          'رویدادها',
          'سفر',
          'هتل',
          'تفریحات',
          'شهربازی',
          'باشگاه',
          'استخر',
          'بازی',
          'اشتراک فیلم و موسیقی',
          'هدایا و کادو',
          'مراسم و مناسبت‌ها',
          'سایر'
        ],
        'اجتماعی و خیریه': [
          'کمک به خانواده',
          'کمک به دوستان',
          'خیریه',
          'صدقه',
          'نذورات',
          'کمک‌های اجتماعی',
          'سایر'
        ],
        'هزینه‌های اداری و کارمزدها': [
          'کارمزد بانکی',
          'کارمزد وام و تسهیلات',
          'هزینه‌های اداری',
          'صدور و تمدید مدارک',
          'هزینه خدمات اداری',
          'جریمه دیرکرد',
          'سایر'
        ],
        'متفرقه': ['هزینه‌های پیش‌بینی‌نشده', 'سایر'],
      },
    };
    final now = DateTime.now().toIso8601String();
    for (final group in defaults.entries) {
      final rootId = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT id FROM accounts WHERE type = ? AND parent_id IS NULL LIMIT 1',
        [group.key],
      ));
      if (rootId == null) continue;
      for (final main in group.value.entries) {
        var mainId = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT id FROM accounts WHERE type = ? AND name = ? AND parent_id = ? LIMIT 1',
          [group.key, main.key, rootId],
        ));
        if (mainId == null) {
          mainId = await db.insert('accounts', {
            'name': main.key,
            'type': group.key,
            'parent_id': rootId,
            'is_system': 1,
            'created_at': now,
          });
        } else {
          await db.update('accounts', {'is_system': 1},
              where: 'id = ?', whereArgs: [mainId]);
        }
        for (final detail in main.value) {
          if (group.key == 'expense' &&
              main.key == 'هزینه‌های اداری و کارمزدها' &&
              detail == 'کارمزد بانکی') {
            final legacyFee = await db.query('accounts',
                where: "type='expense' AND name='کارمزد بانکی' AND parent_id=?",
                whereArgs: [rootId],
                limit: 1);
            if (legacyFee.isNotEmpty) {
              await db.update('accounts', {'parent_id': mainId, 'is_system': 1},
                  where: 'id=?', whereArgs: [legacyFee.first['id']]);
              continue;
            }
          }
          final detailId = Sqflite.firstIntValue(await db.rawQuery(
            'SELECT id FROM accounts WHERE type = ? AND name = ? AND parent_id = ? LIMIT 1',
            [group.key, detail, mainId],
          ));
          if (detailId == null) {
            await db.insert('accounts', {
              'name': detail,
              'type': group.key,
              'parent_id': mainId,
              'is_system': 1,
              'created_at': now,
            });
          } else {
            await db.update('accounts', {'is_system': 1},
                where: 'id = ?', whereArgs: [detailId]);
          }
        }
      }
    }

    // Person control accounts are shared by all movements, with person_id
    // stored on journal entries to keep one identity and two gross balances.
    for (final entry in const [
      ('asset', 'طلب از اشخاص'),
      ('liability', 'بدهی به اشخاص')
    ]) {
      await db.execute(
        'UPDATE accounts SET is_system = 1 WHERE type = ? AND name = ? AND parent_id = (SELECT id FROM accounts WHERE type = ? AND parent_id IS NULL LIMIT 1)',
        [entry.$1, entry.$2, entry.$1],
      );
    }

    // Re-parent the existing bank-fee ledger account instead of replacing it,
    // preserving all historical journal-entry references.
    final expenseRoot = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE type='expense' AND parent_id IS NULL LIMIT 1",
    ));
    final adminMain = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE type='expense' AND name='هزینه‌های اداری و کارمزدها' AND parent_id=? LIMIT 1",
      [expenseRoot],
    ));
    if (adminMain != null && expenseRoot != null) {
      final oldFee = await db.query('accounts',
          where: "type='expense' AND name='کارمزد بانکی' AND parent_id=?",
          whereArgs: [expenseRoot],
          limit: 1);
      if (oldFee.isNotEmpty) {
        await db.update('accounts', {'parent_id': adminMain, 'is_system': 1},
            where: 'id = ?', whereArgs: [oldFee.first['id']]);
      }
    }
  }

  Future<void> _ensureLoanLiabilityCategory(DatabaseExecutor db) async {
    final rootId = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE type='liability' AND parent_id IS NULL LIMIT 1",
    ));
    if (rootId == null) return;
    final targetId = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE type='liability' AND name='وام‌ها و تسهیلات' AND parent_id=? LIMIT 1",
      [rootId],
    ));
    final legacy = await db.query('accounts',
        where: "type='liability' AND name='وام دریافتی' AND parent_id=?",
        whereArgs: [rootId],
        limit: 1);
    if (targetId == null && legacy.isNotEmpty) {
      await db.update('accounts', {'name': 'وام‌ها و تسهیلات', 'is_system': 1},
          where: 'id=?', whereArgs: [legacy.first['id']]);
    } else if (targetId != null && legacy.isNotEmpty) {
      final legacyId = legacy.first['id'] as int;
      final legacyBalance =
          (legacy.first['opening_balance'] as num?)?.toInt() ?? 0;
      if (legacyBalance != 0) {
        await db.rawUpdate(
          'UPDATE accounts SET opening_balance = COALESCE(opening_balance, 0) + ? WHERE id = ?',
          [legacyBalance, targetId],
        );
      }
      await db.update('accounts', {'parent_id': targetId},
          where: 'parent_id=?', whereArgs: [legacyId]);

      // Preserve references to the legacy control account (journal, budget,
      // reconciliation and platform records) before removing the duplicate.
      const linkedColumns = {
        'account_id',
        'control_account_id',
        'category_account_id',
        'liability_account_id',
        'source_account_id',
        'counter_account_id',
      };
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );
      for (final tableRow in tables) {
        final table = tableRow['name'] as String;
        final columns = await db.rawQuery('PRAGMA table_info("$table")');
        for (final column in columns) {
          final columnName = column['name'] as String;
          if (!linkedColumns.contains(columnName)) continue;
          await db.rawUpdate(
            'UPDATE "$table" SET "$columnName" = ? WHERE "$columnName" = ?',
            [targetId, legacyId],
          );
        }
      }
      await db.delete('accounts', where: 'id=?', whereArgs: [legacyId]);
    }
  }

  Future<int> _personSubledgerAccountId(
    DatabaseExecutor db,
    int personId,
    String side,
  ) async {
    if (side != 'receivable' && side != 'payable') {
      throw ArgumentError('نوع حساب شخص نامعتبر است');
    }
    final existing = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT id FROM accounts WHERE person_id=? AND person_balance_type=? LIMIT 1',
      [personId, side],
    ));
    if (existing != null) return existing;
    final people = await db.query('people',
        columns: ['full_name'], where: 'id=?', whereArgs: [personId], limit: 1);
    if (people.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
    final type = side == 'receivable' ? 'asset' : 'liability';
    final parentName = side == 'receivable' ? 'طلب از اشخاص' : 'بدهی به اشخاص';
    final parentId = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT id FROM accounts WHERE name=? AND type=? AND parent_id IS NOT NULL AND person_id IS NULL LIMIT 1',
      [parentName, type],
    ));
    if (parentId == null) throw StateError('حساب کنترلی اشخاص یافت نشد');
    return db.insert('accounts', {
      'name': people.first['full_name'],
      'type': type,
      'parent_id': parentId,
      'is_system': 1,
      'person_id': personId,
      'person_balance_type': side,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _migratePersonSubledgers(DatabaseExecutor db) async {
    final people = await db.query('people', columns: ['id']);
    for (final person in people) {
      final personId = person['id'] as int;
      final receivableId =
          await _personSubledgerAccountId(db, personId, 'receivable');
      final payableId =
          await _personSubledgerAccountId(db, personId, 'payable');
      final receivableControlId = Sqflite.firstIntValue(await db.rawQuery(
        "SELECT id FROM accounts WHERE name='طلب از اشخاص' AND type='asset' AND person_id IS NULL LIMIT 1",
      ));
      final payableControlId = Sqflite.firstIntValue(await db.rawQuery(
        "SELECT id FROM accounts WHERE name='بدهی به اشخاص' AND type='liability' AND person_id IS NULL LIMIT 1",
      ));
      if (receivableControlId != null) {
        await db.update('journal_entries', {'account_id': receivableId},
            where: 'person_id=? AND account_id=?',
            whereArgs: [personId, receivableControlId]);
      }
      if (payableControlId != null) {
        await db.update('journal_entries', {'account_id': payableId},
            where: 'person_id=? AND account_id=?',
            whereArgs: [personId, payableControlId]);
      }
      await db.update(
          'counterparty_items', {'control_account_id': receivableId},
          where: "person_id=? AND direction='receivable'",
          whereArgs: [personId]);
      await db.update('counterparty_items', {'control_account_id': payableId},
          where: "person_id=? AND direction='payable'", whereArgs: [personId]);
    }
  }

  Future<List<Map<String, Object?>>> getTransactionAccounts(String type) async {
    final db = await database;
    return db.rawQuery('''
      SELECT a.id, a.name, a.parent_id,
        (SELECT parent.name FROM accounts parent WHERE parent.id = a.parent_id) AS parent_name,
        (SELECT root.id FROM accounts root WHERE root.type = a.type AND root.parent_id IS NULL LIMIT 1) AS root_id,
        a.account_kind, a.bank_name, a.card_number, a.opening_balance,
        a.person_id, a.person_balance_type,
        COALESCE(a.opening_balance, 0) + COALESCE((
          SELECT SUM(e.debit - e.credit) FROM journal_entries e
          WHERE e.account_id = a.id
        ), 0) AS balance,
        (SELECT COUNT(*) FROM accounts child WHERE child.parent_id = a.id) AS child_count,
        (SELECT g.title FROM financial_goals g WHERE g.account_id=a.id LIMIT 1) AS linked_goal_title
      FROM accounts a
      WHERE a.type = ? AND a.parent_id IS NOT NULL AND a.person_id IS NULL
      ORDER BY a.parent_id, a.id
    ''', [type]);
  }

  Future<int> getBankAccountBalance(int accountId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT COALESCE(a.opening_balance, 0) +
        COALESCE(SUM(e.debit - e.credit), 0) AS balance
      FROM accounts a
      LEFT JOIN journal_entries e ON e.account_id = a.id
      WHERE a.id = ? AND a.type = 'asset'
        AND a.parent_id IS NOT NULL AND a.account_kind = 'bank'
      GROUP BY a.id
    ''', [accountId]);
    if (rows.isEmpty) throw StateError('حساب بانکی معتبر پیدا نشد');
    return (rows.first['balance'] as num).toInt();
  }

  Future<List<Map<String, Object?>>> getBankReconciliations(
      int accountId) async {
    final db = await database;
    return db.query(
      'bank_reconciliations',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'created_at DESC, id DESC',
    );
  }

  Future<int> reconcileBankBalance({
    required int accountId,
    required int actualBalance,
    String? note,
    DateTime? reconciledAt,
  }) async {
    if (actualBalance < 0) {
      throw ArgumentError('موجودی واقعی نمی‌تواند منفی باشد');
    }
    final db = await database;
    return db.transaction((txn) async {
      final accountRows = await txn.query(
        'accounts',
        where:
            "id = ? AND type = 'asset' AND parent_id IS NOT NULL AND account_kind = 'bank'",
        whereArgs: [accountId],
        limit: 1,
      );
      if (accountRows.isEmpty) {
        throw StateError('فقط حساب بانکی قابل مغایرت‌گیری است');
      }
      final account = accountRows.first;
      final childCount = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
            [accountId],
          )) ??
          0;
      if (childCount > 0) {
        throw StateError('برای مغایرت‌گیری باید حساب بانکی تفصیلی انتخاب شود');
      }

      final balanceRows = await txn.rawQuery('''
        SELECT COALESCE(a.opening_balance, 0) +
          COALESCE(SUM(e.debit - e.credit), 0) AS balance
        FROM accounts a LEFT JOIN journal_entries e ON e.account_id = a.id
        WHERE a.id = ? GROUP BY a.id
      ''', [accountId]);
      final before = (balanceRows.first['balance'] as num).toInt();
      final difference = actualBalance - before;
      final date = (reconciledAt ?? DateTime.now()).toIso8601String();
      int? transactionId;

      if (difference != 0) {
        final adjustmentAccountId = await _ensureBankAdjustmentAccount(txn);
        final amount = difference.abs();
        transactionId = await txn.insert('journal_transactions', {
          'title': 'مغایرت بانکی: ${account['name']}',
          'amount': amount,
          'fee': 0,
          'kind': 'transfer',
          'transaction_type': 'bank_reconciliation',
          'note': note?.trim().isEmpty == true ? null : note?.trim(),
          'created_at': date,
        });
        await _insertJournalEntries(txn, transactionId, [
          if (difference > 0) ...[
            LedgerEntry(accountId: accountId, debit: amount),
            LedgerEntry(accountId: adjustmentAccountId, credit: amount),
          ] else ...[
            LedgerEntry(accountId: adjustmentAccountId, debit: amount),
            LedgerEntry(accountId: accountId, credit: amount),
          ],
        ]);
        await _assertBalanced(txn, transactionId);
      }

      await txn.insert('bank_reconciliations', {
        'account_id': accountId,
        'transaction_id': transactionId,
        'book_balance_before': before,
        'actual_balance': actualBalance,
        'difference': difference,
        'note': note?.trim().isEmpty == true ? null : note?.trim(),
        'created_at': date,
      });
      return difference;
    });
  }

  Future<int> _bankFeeAccountId(DatabaseExecutor txn) async {
    final id = Sqflite.firstIntValue(await txn.rawQuery(
      "SELECT id FROM accounts WHERE type = 'expense' AND is_system = 1 AND name = 'کارمزد بانکی' AND parent_id = (SELECT id FROM accounts WHERE name='هزینه‌های اداری و کارمزدها' AND type='expense' AND parent_id = (SELECT id FROM accounts WHERE type='expense' AND parent_id IS NULL LIMIT 1) LIMIT 1) LIMIT 1",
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
        AND a.person_id IS NULL
        AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id = a.id)
    ''', ids);
    if (rows.length != ids.length) {
      throw StateError('حساب مبدأ یا مقصد معتبر نیست');
    }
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
    if (kind != 'income' && kind != 'expense') {
      throw ArgumentError('نوع تراکنش نامعتبر است');
    }
    if (kind == 'income' && fee > 0) {
      throw ArgumentError('کارمزد فقط برای پرداخت و انتقال مجاز است');
    }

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
      if ((children ?? 0) > 0) {
        throw StateError('برای ثبت تراکنش، تفصیلی این معین را انتخاب کنید');
      }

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
    if (kind != 'income' && kind != 'expense') {
      throw ArgumentError('نوع تراکنش نامعتبر است');
    }
    if (kind == 'income' && fee > 0) {
      throw ArgumentError('کارمزد فقط برای پرداخت و انتقال مجاز است');
    }

    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId], limit: 1);
      if (rows.isEmpty) throw StateError('تراکنش پیدا نشد');
      if ((rows.first['transaction_type'] as String? ?? 'standard') !=
          'standard') {
        throw StateError(
            'تراکنش‌های مرتبط با طلب و بدهی فقط از پرونده شخص قابل اصلاح هستند');
      }
      if (rows.first['kind'] == 'transfer') {
        throw StateError('برای ویرایش انتقال از updateTransfer استفاده کنید');
      }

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
      if ((children ?? 0) > 0) {
        throw StateError('برای ثبت تراکنش، تفصیلی را انتخاب کنید');
      }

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
    String? note,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('شرح انتقال الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    if (fee < 0) throw ArgumentError('کارمزد نمی‌تواند منفی باشد');
    if (fromAccountId == toAccountId) {
      throw ArgumentError('حساب مبدأ و مقصد باید متفاوت باشند');
    }

    final db = await database;
    await db.transaction((txn) async {
      await _validateAssetAccounts(txn, [fromAccountId, toAccountId]);

      final id = await txn.insert('journal_transactions', {
        'title': title.trim(),
        'amount': amount,
        'fee': fee,
        'kind': 'transfer',
        'note': note?.trim().isEmpty == true ? null : note?.trim(),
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
    if (fromAccountId == toAccountId) {
      throw ArgumentError('حساب مبدأ و مقصد باید متفاوت باشند');
    }

    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId], limit: 1);
      if (rows.isEmpty) throw StateError('انتقال پیدا نشد');
      if ((rows.first['transaction_type'] as String? ?? 'standard') !=
          'standard') {
        throw StateError(
            'تراکنش‌های مرتبط با طلب و بدهی فقط از پرونده شخص قابل اصلاح هستند');
      }
      if (rows.first['kind'] != 'transfer') {
        throw StateError('این تراکنش انتقال نیست');
      }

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
        t.transaction_type, t.note, t.created_at, t.recorded_at,
        (SELECT p.id FROM loan_payments p WHERE p.transaction_id=t.id LIMIT 1) AS loan_payment_id,
        (SELECT p.id FROM credit_purchase_payments p WHERE p.transaction_id=t.id LIMIT 1) AS credit_payment_id,
        (SELECT i.id FROM counterparty_items i WHERE i.created_transaction_id=t.id LIMIT 1) AS counterparty_item_id,
        (SELECT s.id FROM counterparty_settlements s WHERE s.transaction_id=t.id LIMIT 1) AS counterparty_settlement_id,
        (SELECT p.id FROM credit_purchases p WHERE p.transaction_id=t.id LIMIT 1) AS credit_purchase_id,
        br.difference AS bank_difference,
        br.actual_balance AS bank_actual_balance,
        br.book_balance_before AS bank_book_balance_before,
        ba.name AS bank_account_name,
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
      LEFT JOIN bank_reconciliations br ON br.transaction_id = t.id
      LEFT JOIN accounts ba ON ba.id = br.account_id
      ORDER BY t.id DESC
    ''');
  }

  Future<void> deleteTransaction(int transactionId) async {
    final db = await database;
    final loanPayments = await db.query(
      'loan_payments',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (loanPayments.isNotEmpty) {
      await deleteLoanPayment(loanPayments.first['id'] as int);
      return;
    }
    final creditPayments = await db.query(
      'credit_purchase_payments',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (creditPayments.isNotEmpty) {
      await deleteCreditPurchasePayment(creditPayments.first['id'] as int);
      return;
    }
    final settlements = await db.query(
      'counterparty_settlements',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (settlements.isNotEmpty) {
      await deleteCounterpartySettlement(settlements.first['id'] as int);
      return;
    }
    final counterpartyItems = await db.query(
      'counterparty_items',
      columns: ['id'],
      where: 'created_transaction_id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (counterpartyItems.isNotEmpty) {
      await deleteCounterpartyItem(counterpartyItems.first['id'] as int);
      return;
    }
    final creditPurchases = await db.query(
      'credit_purchases',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (creditPurchases.isNotEmpty) {
      await deleteCreditPurchase(creditPurchases.first['id'] as int);
      return;
    }
    await db.transaction((txn) async {
      final count = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM journal_transactions WHERE id = ?',
        [transactionId],
      ));
      if ((count ?? 0) == 0) throw StateError('تراکنش پیدا نشد');
      final linked = Sqflite.firstIntValue(await txn.rawQuery('''
        SELECT (SELECT COUNT(*) FROM counterparty_items WHERE created_transaction_id = ?) +
               (SELECT COUNT(*) FROM counterparty_settlements WHERE transaction_id = ?) +
               (SELECT COUNT(*) FROM credit_purchases WHERE transaction_id = ?) +
               (SELECT COUNT(*) FROM bank_reconciliations WHERE transaction_id = ?) +
               (SELECT COUNT(*) FROM journal_transactions WHERE id = ? AND transaction_type = 'loan_received')
      ''', [
            transactionId,
            transactionId,
            transactionId,
            transactionId,
            transactionId
          ])) ??
          0;
      if (linked > 0) {
        throw StateError(
            'این تراکنش به پرونده طلب، بدهی یا وام متصل است و فقط از بخش مربوط قابل اصلاح است');
      }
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
        a.person_id, a.person_balance_type,
        (SELECT root.id FROM accounts root WHERE root.type = a.type AND root.parent_id IS NULL LIMIT 1) AS root_id,
        CASE WHEN a.type IN ('asset','expense')
          THEN COALESCE(a.opening_balance, 0) + COALESCE(SUM(e.debit - e.credit), 0)
          ELSE COALESCE(a.opening_balance, 0) + COALESCE(SUM(e.credit - e.debit), 0)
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
    if (openingBalance < 0) {
      throw ArgumentError('موجودی اولیه نمی‌تواند منفی باشد');
    }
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
      if ((duplicate ?? 0) > 0) {
        throw StateError('حسابی با این نام در این گروه وجود دارد');
      }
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
          rows.first['parent_id'] == null) {
        throw StateError('این حساب مالی قابل ویرایش نیست');
      }
      final hasEntries = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM journal_entries WHERE account_id = ?',
            [id],
          )) ??
          0;
      final oldOpeningBalance =
          (rows.first['opening_balance'] as num?)?.toInt() ?? 0;
      if (hasEntries > 0 && oldOpeningBalance != openingBalance) {
        throw StateError(
            'این حساب گردش مالی دارد؛ تغییر موجودی اولیه مجاز نیست. برای اصلاح مانده از «مغایرت بانکی» استفاده کنید.');
      }
      if (hasEntries > 0 && rows.first['account_kind'] != accountKind) {
        throw StateError('نوع حسابی که گردش مالی دارد قابل تغییر نیست.');
      }
      final reconciliationCount = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM bank_reconciliations WHERE account_id = ?',
            [id],
          )) ??
          0;
      if (reconciliationCount > 0 && accountKind != 'bank') {
        throw StateError('نوع حساب دارای سابقه مغایرت بانکی قابل تغییر نیست.');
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
    if (rows.isEmpty) throw StateError('حساب موردنظر پیدا نشد');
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
    if (openingBalance < 0) {
      throw ArgumentError('مانده افتتاحیه نمی‌تواند منفی باشد');
    }
    if (openingBalance > 0 &&
        openingDirection != 'receivable' &&
        openingDirection != 'payable') {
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
      final receivableControlId =
          await _personSubledgerAccountId(txn, personId, 'receivable');
      final payableControlId =
          await _personSubledgerAccountId(txn, personId, 'payable');
      if (openingBalance > 0) {
        final controlId = openingDirection == 'receivable'
            ? receivableControlId
            : payableControlId;
        final liabilityRoot = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE type = 'liability' AND parent_id IS NULL LIMIT 1",
        ));
        if (liabilityRoot == null) throw StateError('سرفصل بدهی‌ها یافت نشد');
        var clearingId = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE name = 'تراز افتتاحیه اشخاص' AND type = 'liability' LIMIT 1",
        ));
        clearingId ??= await txn.insert('accounts', {
          'name': 'تراز افتتاحیه اشخاص',
          'type': 'liability',
          'parent_id': liabilityRoot,
          'is_system': 1,
          'created_at': now,
        });
        final txId = await txn.insert('journal_transactions', {
          'title': 'مانده افتتاحیه $name',
          'amount': openingBalance,
          'fee': 0,
          'kind': 'transfer',
          'transaction_type': 'person_opening',
          'created_at': now,
        });
        final entries = openingDirection == 'receivable'
            ? [
                LedgerEntry(
                    accountId: controlId,
                    debit: openingBalance,
                    personId: personId),
                LedgerEntry(accountId: clearingId, credit: openingBalance),
              ]
            : [
                LedgerEntry(accountId: clearingId, debit: openingBalance),
                LedgerEntry(
                    accountId: controlId,
                    credit: openingBalance,
                    personId: personId),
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
        COALESCE((SELECT SUM(e.debit - e.credit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.person_id = p.id AND a.person_balance_type = 'receivable'), 0) AS receivable_balance,
        COALESCE((SELECT SUM(e.credit - e.debit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.person_id = p.id AND a.person_balance_type = 'payable'), 0) AS payable_balance,
        COALESCE((SELECT SUM(e.credit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id JOIN journal_transactions t ON t.id = e.transaction_id WHERE e.person_id = p.id AND a.person_id = p.id AND a.person_balance_type = 'payable' AND t.transaction_type = 'person_receipt'), 0) AS total_received,
        COALESCE((SELECT SUM(e.debit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id JOIN journal_transactions t ON t.id = e.transaction_id WHERE e.person_id = p.id AND a.person_id = p.id AND a.person_balance_type = 'receivable' AND t.transaction_type = 'person_payment'), 0) AS total_paid,
        COALESCE((SELECT SUM(e.debit - e.credit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.person_id = p.id AND a.person_balance_type = 'receivable'), 0) -
        COALESCE((SELECT SUM(e.credit - e.debit) FROM journal_entries e JOIN accounts a ON a.id = e.account_id WHERE e.person_id = p.id AND a.person_id = p.id AND a.person_balance_type = 'payable'), 0) AS net_balance
      FROM people p
      WHERE (? = 1 OR p.is_active = 1)
      ORDER BY p.is_active DESC, p.full_name COLLATE NOCASE, p.id
    ''', [includeInactive ? 1 : 0]);
  }

  Future<Map<String, int>> getPeopleBalancesAt(DateTime asOf) async {
    final db = await database;
    final cutoff = DateTime(asOf.year, asOf.month, asOf.day)
        .add(const Duration(days: 1))
        .toIso8601String();
    final row = (await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN a.person_balance_type='receivable' THEN e.debit-e.credit ELSE 0 END),0) AS receivable,
        COALESCE(SUM(CASE WHEN a.person_balance_type='payable' THEN e.credit-e.debit ELSE 0 END),0) AS payable
      FROM journal_entries e
      JOIN accounts a ON a.id=e.account_id
      JOIN journal_transactions t ON t.id=e.transaction_id
      WHERE e.person_id IS NOT NULL AND a.person_id = e.person_id AND t.created_at < ?
    ''', [cutoff])).first;
    final receivable = (row['receivable'] as num).toInt();
    final payable = (row['payable'] as num).toInt();
    return {
      'receivable': receivable,
      'payable': payable,
      'net': receivable - payable
    };
  }

  Future<Map<String, int>> getAccountBalancesAt(DateTime asOf) async {
    final db = await database;
    final cutoff = DateTime(asOf.year, asOf.month, asOf.day)
        .add(const Duration(days: 1))
        .toIso8601String();
    final rows = await db.rawQuery('''
      SELECT a.type,
        SUM(CASE WHEN a.type IN ('asset','expense')
          THEN COALESCE(a.opening_balance,0)+COALESCE(x.balance,0)
          ELSE COALESCE(a.opening_balance,0)-COALESCE(x.balance,0) END) AS amount
      FROM accounts a
      LEFT JOIN (
        SELECT e.account_id,SUM(e.debit-e.credit) AS balance
        FROM journal_entries e JOIN journal_transactions t ON t.id=e.transaction_id
        WHERE t.created_at < ? GROUP BY e.account_id
      ) x ON x.account_id=a.id
      WHERE a.parent_id IS NOT NULL
      GROUP BY a.type
    ''', [cutoff]);
    final result = <String, int>{
      'asset': 0,
      'liability': 0,
      'income': 0,
      'expense': 0
    };
    for (final row in rows) {
      result[row['type'] as String] = (row['amount'] as num?)?.toInt() ?? 0;
    }
    result['net_asset'] = (result['asset'] ?? 0) - (result['liability'] ?? 0);
    return result;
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

  Future<List<Map<String, Object?>>> getCounterpartySettlements(
      int itemId) async {
    final db = await database;
    return db.rawQuery('''
      SELECT s.*, t.title AS transaction_title
      FROM counterparty_settlements s
      JOIN journal_transactions t ON t.id = s.transaction_id
      WHERE s.item_id = ?
      ORDER BY s.settled_at DESC, s.id DESC
    ''', [itemId]);
  }

  Future<int> createCounterpartyItem({
    required int personId,
    required String direction,
    required String title,
    required int amount,
    required int categoryAccountId,
    DateTime? dueDate,
    DateTime? transactionDate,
  }) async {
    if (direction != 'receivable' && direction != 'payable') {
      throw ArgumentError('نوع پرونده نامعتبر است');
    }
    if (title.trim().isEmpty) throw ArgumentError('شرح طلب یا بدهی الزامی است');
    if (amount <= 0) throw ArgumentError('مبلغ باید بیشتر از صفر باشد');
    final db = await database;
    return db.transaction((txn) async {
      final person = await txn.query('people',
          columns: ['id', 'is_active'],
          where: 'id = ?',
          whereArgs: [personId],
          limit: 1);
      if (person.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
      if (person.first['is_active'] != 1) {
        throw StateError('برای شخص غیرفعال پرونده جدید ثبت نمی‌شود');
      }
      final categoryType = direction == 'receivable' ? 'income' : 'expense';
      final category = await txn.query('accounts',
          where: 'id = ? AND type = ? AND parent_id IS NOT NULL',
          whereArgs: [categoryAccountId, categoryType],
          limit: 1);
      if (category.isEmpty) throw StateError('حساب مقابل معتبر نیست');
      final childCount = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
              [categoryAccountId])) ??
          0;
      if (childCount > 0) {
        throw StateError('برای ثبت، حساب تفصیلی را انتخاب کنید');
      }
      final controlId =
          await _personSubledgerAccountId(txn, personId, direction);
      final date = (transactionDate ?? DateTime.now()).toIso8601String();
      final txId = await txn.insert('journal_transactions', {
        'title': title.trim(),
        'amount': amount,
        'fee': 0,
        'kind': 'transfer',
        'transaction_type': direction,
        'created_at': date,
      });
      final entries = direction == 'receivable'
          ? [
              LedgerEntry(
                  accountId: controlId, debit: amount, personId: personId),
              LedgerEntry(accountId: categoryAccountId, credit: amount)
            ]
          : [
              LedgerEntry(accountId: categoryAccountId, debit: amount),
              LedgerEntry(
                  accountId: controlId, credit: amount, personId: personId)
            ];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      return txn.insert('counterparty_items', {
        'person_id': personId,
        'direction': direction,
        'title': title.trim(),
        'original_amount': amount,
        'remaining_amount': amount,
        'due_date': dueDate?.toIso8601String(),
        'control_account_id': controlId,
        'category_account_id': categoryAccountId,
        'created_transaction_id': txId,
        'status': 'open',
        'created_at': date,
        'updated_at': date,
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
          where: 'id = ?',
          whereArgs: [personId],
          limit: 1);
      if (people.isEmpty) throw StateError('شخص موردنظر پیدا نشد');
      if (people.first['is_active'] != 1) throw StateError('شخص غیرفعال است');
      await _validateAssetAccounts(txn, [financialAccountId]);
      final controlId = await _personSubledgerAccountId(
          txn, personId, direction == 'receipt' ? 'payable' : 'receivable');
      final date = (transactionDate ?? DateTime.now()).toIso8601String();
      final personName = people.first['full_name'] as String;
      final title = note?.trim().isNotEmpty == true
          ? note!.trim()
          : (direction == 'receipt'
              ? 'دریافت از $personName'
              : 'پرداخت به $personName');
      final txId = await txn.insert('journal_transactions', {
        'title': title,
        'amount': amount,
        'fee': 0,
        'kind': 'transfer',
        'transaction_type':
            direction == 'receipt' ? 'person_receipt' : 'person_payment',
        'created_at': date,
      });
      final entries = direction == 'receipt'
          ? [
              LedgerEntry(accountId: financialAccountId, debit: amount),
              LedgerEntry(
                  accountId: controlId, credit: amount, personId: personId),
            ]
          : [
              LedgerEntry(
                  accountId: controlId, debit: amount, personId: personId),
              LedgerEntry(accountId: financialAccountId, credit: amount),
            ];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      return txId;
    });
  }

  Future<int> settleCounterpartyItem({
    required int itemId,
    required int amount,
    required int financialAccountId,
    DateTime? settlementDate,
    String? note,
  }) async {
    if (amount <= 0) throw ArgumentError('مبلغ تسویه باید بیشتر از صفر باشد');
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('counterparty_items',
          where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) throw StateError('پرونده طلب/بدهی پیدا نشد');
      final item = rows.first;
      final remaining = item['remaining_amount'] as int;
      if (remaining <= 0 || item['status'] == 'settled') {
        throw StateError('این پرونده تسویه شده است');
      }
      if (amount > remaining) {
        throw StateError('مبلغ تسویه از مانده پرونده بیشتر است');
      }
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
        throw StateError(
            'برای تسویه، حساب بانکی، نقدی یا کیف پول را انتخاب کنید');
      }
      final direction = item['direction'] as String;
      final personId = item['person_id'] as int;
      final controlId = item['control_account_id'] as int;
      final date = (settlementDate ?? DateTime.now()).toIso8601String();
      final type = direction == 'receivable'
          ? 'receivable_settlement'
          : 'payable_settlement';
      final txId = await txn.insert('journal_transactions', {
        'title':
            note?.trim().isNotEmpty == true ? note!.trim() : 'تسویه پرونده',
        'amount': amount,
        'fee': 0,
        'kind': 'transfer',
        'transaction_type': type,
        'created_at': date,
      });
      final entries = direction == 'receivable'
          ? [
              LedgerEntry(accountId: financialAccountId, debit: amount),
              LedgerEntry(
                  accountId: controlId, credit: amount, personId: personId)
            ]
          : [
              LedgerEntry(
                  accountId: controlId, debit: amount, personId: personId),
              LedgerEntry(accountId: financialAccountId, credit: amount)
            ];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      await txn.insert('counterparty_settlements', {
        'item_id': itemId,
        'transaction_id': txId,
        'amount': amount,
        'settled_at': date
      });
      final left = remaining - amount;
      await txn.update(
          'counterparty_items',
          {
            'remaining_amount': left,
            'status': left == 0 ? 'settled' : 'partial',
            'updated_at': date
          },
          where: 'id = ?',
          whereArgs: [itemId]);
      return txId;
    });
  }

  Future<void> deleteCounterpartySettlement(int settlementId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'counterparty_settlements',
        where: 'id = ?',
        whereArgs: [settlementId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('تسویه موردنظر پیدا نشد');
      final settlement = rows.first;
      final itemRows = await txn.query(
        'counterparty_items',
        where: 'id = ?',
        whereArgs: [settlement['item_id']],
        limit: 1,
      );
      if (itemRows.isEmpty) throw StateError('پرونده مرتبط با تسویه پیدا نشد');
      final item = itemRows.first;
      final transactionId = settlement['transaction_id'] as int;
      final expectedType = item['direction'] == 'receivable'
          ? 'receivable_settlement'
          : 'payable_settlement';
      final documents = await txn.query(
        'journal_transactions',
        where: 'id = ? AND transaction_type = ?',
        whereArgs: [transactionId, expectedType],
        limit: 1,
      );
      if (documents.isEmpty) {
        throw StateError('سند حسابداری تسویه قابل شناسایی نیست');
      }
      await _assertBalanced(txn, transactionId);

      final restored = (item['remaining_amount'] as num).toInt() +
          (settlement['amount'] as num).toInt();
      final original = (item['original_amount'] as num).toInt();
      if (restored > original) {
        throw StateError('مبلغ تسویه با مانده پرونده سازگار نیست');
      }
      await txn.delete('counterparty_settlements',
          where: 'id = ?', whereArgs: [settlementId]);
      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);
      await txn.delete('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId]);
      await txn.update(
          'counterparty_items',
          {
            'remaining_amount': restored,
            'status': restored == original ? 'open' : 'partial',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [item['id']]);
    });
  }

  Future<void> deleteCounterpartyItem(int itemId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'counterparty_items',
        where: 'id = ?',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('پرونده طلب/بدهی پیدا نشد');
      final item = rows.first;
      final settlementCount = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM counterparty_settlements WHERE item_id = ?',
            [itemId],
          )) ??
          0;
      if (settlementCount > 0) {
        throw StateError(
            'این پرونده سابقه تسویه دارد؛ ابتدا تسویه‌ها را از تاریخچه حذف کنید');
      }
      final transactionId = item['created_transaction_id'] as int;
      final direction = item['direction'] as String;
      final documents = await txn.query(
        'journal_transactions',
        where: 'id = ? AND transaction_type = ?',
        whereArgs: [transactionId, direction],
        limit: 1,
      );
      if (documents.isEmpty) {
        throw StateError('سند اولیه پرونده قابل شناسایی نیست');
      }
      await _assertBalanced(txn, transactionId);
      await txn
          .delete('counterparty_items', where: 'id = ?', whereArgs: [itemId]);
      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);
      await txn.delete('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId]);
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
    await db.update('accounts', {'name': name},
        where: 'person_id = ?', whereArgs: [personId]);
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
          )) ??
          0;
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

  DateTime _loanDueDate(DateTime first, String period, int index,
      {int interval = 1}) {
    if (period == 'daily') {
      return first.add(Duration(days: index * interval));
    }
    if (period == 'weekly') {
      return first.add(Duration(days: index * 7 * interval));
    }
    final jalali = Jalali.fromDateTime(first);
    final m = jalali.month - 1 + index * interval;
    final y = jalali.year + m ~/ 12;
    final month = m % 12 + 1;
    final day = jalali.day.clamp(1, Jalali(y, month, 1).monthLength).toInt();
    return Jalali(y, month, day).toDateTime();
  }

  Future<int> createLoan({
    required String title,
    required String loanKind,
    required int principalAmount,
    required int totalInterest,
    required int installmentAmount,
    required int installmentCount,
    required String period,
    int periodInterval = 1,
    required DateTime receivedAt,
    required DateTime firstDueDate,
    required int paidInstallments,
    DateTime? lastPaymentDate,
    int? receivingAccountId,
  }) async {
    final name = title.trim();
    if (name.isEmpty) throw ArgumentError('عنوان وام الزامی است');
    if (!const ['existing', 'current'].contains(loanKind) ||
        !const ['monthly', 'daily', 'weekly'].contains(period) ||
        periodInterval <= 0) {
      throw ArgumentError('نوع وام یا دوره اقساط نامعتبر است');
    }
    if (principalAmount <= 0 ||
        installmentAmount <= 0 ||
        installmentCount <= 0 ||
        totalInterest < 0) {
      throw ArgumentError('مبالغ و تعداد اقساط نامعتبر است');
    }
    if (paidInstallments < 0 ||
        (loanKind == 'existing' && paidInstallments >= installmentCount) ||
        (loanKind == 'current' && paidInstallments != 0)) {
      throw ArgumentError('تعداد اقساط پرداخت‌شده نامعتبر است');
    }
    final totalDue = principalAmount + totalInterest;
    if (installmentAmount > totalDue ||
        (installmentCount > 1 &&
            installmentAmount * (installmentCount - 1) >= totalDue)) {
      throw ArgumentError(
          'مبلغ اقساط عادی باید کمتر از کل بدهی باشد تا مانده در قسط آخر قرار بگیرد');
    }
    final db = await database;
    return db.transaction((txn) async {
      final root = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE name='وام‌ها و تسهیلات' AND type='liability' AND parent_id IS NOT NULL LIMIT 1"));
      if (root == null) throw StateError('حساب وام‌ها و تسهیلات یافت نشد');
      final exists = Sqflite.firstIntValue(await txn.rawQuery(
              "SELECT COUNT(*) FROM accounts WHERE name=? AND type='liability' AND parent_id=?",
              [name, root])) ??
          0;
      final accountName = exists == 0
          ? name
          : '$name #${DateTime.now().microsecondsSinceEpoch}';
      final installmentTotals = List<int>.generate(
          installmentCount,
          (i) => i == installmentCount - 1
              ? totalDue - installmentAmount * (installmentCount - 1)
              : installmentAmount,
        );
        var cumulativeDue = 0;
        var allocatedPrincipal = 0;
        final principals = <int>[];
        final interests = <int>[];
        for (var i = 0; i < installmentCount; i++) {
          cumulativeDue += installmentTotals[i];
          final cumulativePrincipal = i == installmentCount - 1
              ? principalAmount
              : cumulativeDue * principalAmount ~/ totalDue;
          final principalPart = cumulativePrincipal - allocatedPrincipal;
          principals.add(principalPart);
          interests.add(installmentTotals[i] - principalPart);
          allocatedPrincipal = cumulativePrincipal;
        }
      final opening = loanKind == 'existing'
          ? principals.skip(paidInstallments).fold<int>(0, (a, b) => a + b)
          : 0;
      final accountId = await txn.insert('accounts', {
        'name': accountName,
        'type': 'liability',
        'parent_id': root,
        'is_system': 0,
        'opening_balance': opening,
        'created_at': DateTime.now().toIso8601String()
      });
      final now = DateTime.now().toIso8601String();
      final loanId = await txn.insert('loans', {
        'title': name,
        'loan_kind': loanKind,
        'principal_amount': principalAmount,
        'total_interest': totalInterest,
        'installment_amount': installmentAmount,
        'installment_count': installmentCount,
        'paid_installments': paidInstallments,
        'period': period == 'daily' ? 'weekly' : period,
        'period_unit': period,
        'period_interval': periodInterval,
        'received_at': receivedAt.toIso8601String(),
        'first_due_date': firstDueDate.toIso8601String(),
        'last_payment_date': lastPaymentDate?.toIso8601String(),
        'account_id': accountId,
        'status': 'active',
        'created_at': now
      });
      if (loanKind == 'current') {
        if (receivingAccountId == null) {
          throw ArgumentError('حساب دریافت وام جدید را انتخاب کنید');
        }
        await _validateAssetAccounts(txn, [receivingAccountId]);
        final receiver = await txn.query('accounts',
            columns: ['name', 'account_kind'],
            where: 'id = ?',
            whereArgs: [receivingAccountId],
            limit: 1);
        if (receiver.isEmpty ||
            (receiver.first['account_kind'] == null &&
                receiver.first['name'] != 'کیف پول نقدی')) {
          throw StateError(
              'حساب دریافت‌کننده باید بانکی، نقدی یا کیف پول باشد');
        }
        final tx = await txn.insert('journal_transactions', {
          'title': 'دریافت وام: $name',
          'amount': principalAmount,
          'fee': 0,
          'kind': 'transfer',
          'transaction_type': 'loan_received',
          'created_at': receivedAt.toIso8601String()
        });
        await _insertJournalEntries(txn, tx, [
          LedgerEntry(accountId: receivingAccountId, debit: principalAmount),
          LedgerEntry(accountId: accountId, credit: principalAmount)
        ]);
        await _assertBalanced(txn, tx);
      }
      for (var i = 0; i < installmentCount; i++) {
        final due =
            _loanDueDate(firstDueDate, period, i, interval: periodInterval);
        final paid = loanKind == 'existing' && i < paidInstallments;
        await txn.insert('loan_installments', {
          'loan_id': loanId,
          'installment_no': i + 1,
          'due_date': due.toIso8601String(),
          'principal_due': principals[i],
          'interest_due': interests[i],
          'paid_principal': paid ? principals[i] : 0,
          'paid_interest': paid ? interests[i] : 0,
          'status': paid ? 'paid' : 'pending'
        });
      }
      return loanId;
    });
  }

  /// Updates a loan without rewriting any journal history.
  /// Structural changes are allowed only while no accounting transaction or payment exists.
  Future<void> updateLoan({
    required int loanId,
    required String title,
    required String loanKind,
    required int principalAmount,
    required int totalInterest,
    required int installmentAmount,
    required int installmentCount,
    required String period,
    int periodInterval = 1,
    required DateTime receivedAt,
    required DateTime firstDueDate,
    required int paidInstallments,
    DateTime? lastPaymentDate,
  }) async {
    final name = title.trim();
    if (name.isEmpty) throw ArgumentError('عنوان وام الزامی است');
    if (!const ['existing', 'current'].contains(loanKind) ||
        !const ['monthly', 'daily', 'weekly'].contains(period) ||
        periodInterval <= 0) {
      throw ArgumentError('نوع وام یا دوره اقساط نامعتبر است');
    }
    if (principalAmount <= 0 ||
        installmentAmount <= 0 ||
        installmentCount <= 0 ||
        totalInterest < 0 ||
        installmentAmount > principalAmount + totalInterest ||
        (installmentCount > 1 &&
            installmentAmount * (installmentCount - 1) >=
                principalAmount + totalInterest)) {
      throw ArgumentError(
          'مبلغ اقساط عادی باید کمتر از کل بدهی باشد تا مانده در قسط آخر قرار بگیرد');
    }
    if (paidInstallments < 0 ||
        paidInstallments >= installmentCount ||
        (loanKind == 'current' && paidInstallments != 0)) {
      throw ArgumentError('تعداد اقساط پرداخت‌شده نامعتبر است');
    }
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('loans',
          where: 'id = ?', whereArgs: [loanId], limit: 1);
      if (rows.isEmpty) throw StateError('وام موردنظر پیدا نشد');
      final loan = rows.first;
      final paymentCount = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM loan_payments WHERE loan_id = ?',
              [loanId])) ??
          0;
      final journalCount = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM journal_entries WHERE account_id = ?',
              [loan['account_id']])) ??
          0;
      final receiptRows = await txn.rawQuery(
          "SELECT DISTINCT t.id FROM journal_transactions t JOIN journal_entries e ON e.transaction_id=t.id WHERE e.account_id=? AND t.transaction_type='loan_received'",
          [loan['account_id']]);
      final hasReceipt = receiptRows.length == 1 && journalCount == 1;
      final structuralChange = loanKind != loan['loan_kind'] ||
          principalAmount != loan['principal_amount'] ||
          totalInterest != loan['total_interest'] ||
          installmentAmount != loan['installment_amount'] ||
          installmentCount != loan['installment_count'] ||
          period !=
              (loan['period_unit'] as String? ?? loan['period'] as String) ||
          periodInterval != ((loan['period_interval'] as num?)?.toInt() ?? 1) ||
          paidInstallments != loan['paid_installments'] ||
          receivedAt.toIso8601String().substring(0, 10) !=
              (loan['received_at'] as String).substring(0, 10) ||
          firstDueDate.toIso8601String().substring(0, 10) !=
              (loan['first_due_date'] as String).substring(0, 10);
      if (loanKind != loan['loan_kind']) {
        throw StateError('نوع وام پس از ثبت قابل تغییر نیست');
      }
      if (paymentCount > 0 && structuralChange) {
        throw StateError(
            'این وام سابقه پرداخت دارد؛ تغییر مبالغ و برنامه اقساط مجاز نیست');
      }
      if (journalCount > 0 && !hasReceipt && structuralChange) {
        throw StateError(
            'به‌دلیل وجود سند حسابداری مرتبط، تغییر ساختاری این وام مجاز نیست');
      }
      if (journalCount > 0 && !hasReceipt && paymentCount == 0) {
        throw StateError(
            'سند حسابداری وام قابل شناسایی نیست؛ برای حفظ سوابق فقط عنوان را ویرایش کنید');
      }
      final accountId = loan['account_id'] as int;
      final root = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE name='وام‌ها و تسهیلات' AND type='liability' AND parent_id IS NOT NULL LIMIT 1"));
      if (root == null) throw StateError('حساب وام‌ها و تسهیلات یافت نشد');
      final duplicate = Sqflite.firstIntValue(await txn.rawQuery(
              "SELECT COUNT(*) FROM accounts WHERE name=? AND type='liability' AND parent_id=? AND id!=?",
              [name, root, accountId])) ??
          0;
      if (duplicate > 0) throw StateError('وام دیگری با این عنوان وجود دارد');
      await txn.update('accounts', {'name': name},
          where: 'id = ?', whereArgs: [accountId]);
      await txn.update(
          'loans',
          {
            'title': name,
            'loan_kind': loanKind,
            'principal_amount': principalAmount,
            'total_interest': totalInterest,
            'installment_amount': installmentAmount,
            'installment_count': installmentCount,
            'paid_installments': paidInstallments,
            'period': period == 'daily' ? 'weekly' : period,
            'period_unit': period,
            'period_interval': periodInterval,
            'received_at': receivedAt.toIso8601String(),
            'first_due_date': firstDueDate.toIso8601String(),
            'last_payment_date': lastPaymentDate?.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [loanId]);
      if (hasReceipt && paymentCount == 0) {
        final receiptId = receiptRows.single['id'] as int;
        await txn.update(
            'journal_transactions',
            {
              'title': 'دریافت وام: $name',
              'amount': principalAmount,
              'created_at': receivedAt.toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [receiptId]);
        await txn.update(
            'journal_entries',
            {
              'debit': principalAmount,
              'credit': 0,
            },
            where: 'transaction_id = ? AND account_id != ?',
            whereArgs: [receiptId, accountId]);
        await txn.update(
            'journal_entries',
            {
              'debit': 0,
              'credit': principalAmount,
            },
            where: 'transaction_id = ? AND account_id = ?',
            whereArgs: [receiptId, accountId]);
        await _assertBalanced(txn, receiptId);
      }
      if (paymentCount == 0) {
        final totalDue = principalAmount + totalInterest;
        final installmentTotals = List<int>.generate(
          installmentCount,
          (i) => i == installmentCount - 1
              ? totalDue - installmentAmount * (installmentCount - 1)
              : installmentAmount,
        );
        var cumulativeDue = 0;
        var allocatedPrincipal = 0;
        final principals = <int>[];
        final interests = <int>[];
        for (var i = 0; i < installmentCount; i++) {
          cumulativeDue += installmentTotals[i];
          final cumulativePrincipal = i == installmentCount - 1
              ? principalAmount
              : cumulativeDue * principalAmount ~/ totalDue;
          final principalPart = cumulativePrincipal - allocatedPrincipal;
          principals.add(principalPart);
          interests.add(installmentTotals[i] - principalPart);
          allocatedPrincipal = cumulativePrincipal;
        }
        final opening = loanKind == 'existing'
            ? principals.skip(paidInstallments).fold<int>(0, (a, b) => a + b)
            : 0;
        await txn.update('accounts', {'opening_balance': opening},
            where: 'id = ?', whereArgs: [accountId]);
        await txn.delete('loan_installments',
            where: 'loan_id = ?', whereArgs: [loanId]);
        for (var i = 0; i < installmentCount; i++) {
          final paid = loanKind == 'existing' && i < paidInstallments;
          await txn.insert('loan_installments', {
            'loan_id': loanId,
            'installment_no': i + 1,
            'due_date':
                _loanDueDate(firstDueDate, period, i, interval: periodInterval)
                    .toIso8601String(),
            'principal_due': principals[i],
            'interest_due': interests[i],
            'paid_principal': paid ? principals[i] : 0,
            'paid_interest': paid ? interests[i] : 0,
            'status': paid ? 'paid' : 'pending',
          });
        }
      }
      await txn.update('loans', {'status': 'active'},
          where: 'id = ?', whereArgs: [loanId]);
      if (journalCount > 0 && (!hasReceipt || paymentCount > 0)) {
        await txn.rawUpdate(
          "UPDATE journal_transactions SET title = ? WHERE id IN (SELECT e.transaction_id FROM journal_entries e WHERE e.account_id = ?) AND transaction_type = 'loan_received'",
          ['دریافت وام: $name', accountId],
        );
      }
    });
  }

  /// A loan can be deleted only when it has no payment or journal history.
  Future<void> deleteLoan(int loanId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('loans',
          where: 'id = ?', whereArgs: [loanId], limit: 1);
      if (rows.isEmpty) throw StateError('وام موردنظر پیدا نشد');
      final accountId = rows.first['account_id'] as int;
      final payments = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM loan_payments WHERE loan_id = ?',
              [loanId])) ??
          0;
      final entryRows = await txn.query('journal_entries',
          where: 'account_id = ?', whereArgs: [accountId]);
      if (payments > 0) {
        throw StateError('این وام سابقه پرداخت دارد و قابل حذف نیست');
      }

      // A current loan has one initial receipt journal. It can be reversed
      // safely only when it is the loan account's sole journal entry and the
      // linked transaction is the expected, balanced loan-received document.
      if (entryRows.isNotEmpty) {
        if (entryRows.length != 1) {
          throw StateError('این وام اسناد حسابداری دیگری دارد و قابل حذف نیست');
        }
        final receiptEntry = entryRows.single;
        final receiptId = receiptEntry['transaction_id'] as int;
        final receipt = await txn.query(
          'journal_transactions',
          where: "id = ? AND transaction_type = 'loan_received'",
          whereArgs: [receiptId],
          limit: 1,
        );
        if (receipt.isEmpty) {
          throw StateError('سند حسابداری وام قابل شناسایی نیست؛ حذف انجام نشد');
        }
        final receiptEntries = await txn.query(
          'journal_entries',
          where: 'transaction_id = ?',
          whereArgs: [receiptId],
        );
        final debit = receiptEntries.fold<int>(
            0, (sum, row) => sum + (row['debit'] as num).toInt());
        final credit = receiptEntries.fold<int>(
            0, (sum, row) => sum + (row['credit'] as num).toInt());
        if (receiptEntries.length != 2 ||
            debit != credit ||
            receiptEntries
                    .where((row) => row['account_id'] == accountId)
                    .length !=
                1) {
          throw StateError(
              'سند دریافت وام معتبر یا متوازن نیست؛ حذف انجام نشد');
        }
        await txn.delete('journal_entries',
            where: 'transaction_id = ?', whereArgs: [receiptId]);
        await txn.delete('journal_transactions',
            where: 'id = ?', whereArgs: [receiptId]);
      }
      await txn.delete('loan_installments',
          where: 'loan_id = ?', whereArgs: [loanId]);
      await txn.delete('loans', where: 'id = ?', whereArgs: [loanId]);
      await txn.delete('accounts', where: 'id = ?', whereArgs: [accountId]);
    });
  }

  Future<Map<String, Object?>> getLoanAnalytics({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await database;
    final from = DateTime(startDate.year, startDate.month, startDate.day)
        .toIso8601String();
    final to = DateTime(endDate.year, endDate.month, endDate.day)
        .add(const Duration(days: 1))
        .toIso8601String();
    final totals = (await db.rawQuery('''
      SELECT COALESCE(SUM(p.principal_amount),0) AS principal,
        COALESCE(SUM(p.interest_amount),0) AS interest,
        COALESCE(SUM(p.fee_amount),0) AS fees,
        COUNT(p.id) AS payment_count
      FROM loan_payments p WHERE p.paid_at >= ? AND p.paid_at < ?
    ''', [from, to])).first;
    final trend = await db.rawQuery('''
      SELECT strftime('%Y-%m', p.paid_at) AS month_key,
        SUM(p.principal_amount) AS principal,
        SUM(p.interest_amount) AS interest,
        SUM(p.fee_amount) AS fees
      FROM loan_payments p WHERE p.paid_at >= ? AND p.paid_at < ?
      GROUP BY month_key ORDER BY month_key
    ''', [from, to]);
    final remaining = await db.rawQuery('''
      SELECT l.id, l.title,
        COALESCE(SUM(i.principal_due-i.paid_principal),0) AS principal_remaining,
        COALESCE(SUM(i.interest_due-i.paid_interest),0) AS interest_remaining,
        COALESCE(SUM(i.principal_due-i.paid_principal+i.interest_due-i.paid_interest),0) AS total_remaining,
        COUNT(CASE WHEN i.status!='paid' THEN 1 END) AS installments_remaining
      FROM loans l JOIN loan_installments i ON i.loan_id=l.id
      GROUP BY l.id ORDER BY total_remaining DESC
    ''');
    return {
      'principal_paid': (totals['principal'] as num).toInt(),
      'interest_paid': (totals['interest'] as num).toInt(),
      'fees_paid': (totals['fees'] as num).toInt(),
      'payment_count': (totals['payment_count'] as num).toInt(),
      'trend': trend,
      'loans': remaining
    };
  }

  Future<List<Map<String, Object?>>> getLoans(
      {bool includeClosed = true}) async {
    final db = await database;
    return db.rawQuery('''
      SELECT l.*,
        COALESCE(a.remaining_amount, 0) AS remaining_amount,
        COALESCE(a.remaining_principal, 0) AS remaining_principal,
        COALESCE(a.remaining_interest, 0) AS remaining_interest,
        COALESCE(a.paid_installment_count, 0) AS paid_installment_count,
        COALESCE(a.remaining_installments, 0) AS remaining_installments,
        a.final_due_date, a.next_due_date
      FROM loans l
      LEFT JOIN (
        SELECT loan_id,
          SUM(principal_due-paid_principal+interest_due-paid_interest) AS remaining_amount,
          SUM(principal_due-paid_principal) AS remaining_principal,
          SUM(interest_due-paid_interest) AS remaining_interest,
          SUM(CASE WHEN status='paid' THEN 1 ELSE 0 END) AS paid_installment_count,
          SUM(CASE WHEN status!='paid' THEN 1 ELSE 0 END) AS remaining_installments,
          MAX(due_date) AS final_due_date,
          MIN(CASE WHEN status!='paid' THEN due_date END) AS next_due_date
        FROM loan_installments GROUP BY loan_id
      ) a ON a.loan_id=l.id
      WHERE (?=1 OR l.status='active')
      ORDER BY l.status,l.first_due_date
    ''', [includeClosed ? 1 : 0]);
  }

  Future<List<Map<String, Object?>>> getLoanInstallments(int loanId) async {
    final db = await database;
    return db.rawQuery(
        'SELECT i.*,i.principal_due-i.paid_principal AS remaining_principal,i.interest_due-i.paid_interest AS remaining_interest,i.principal_due-i.paid_principal+i.interest_due-i.paid_interest AS remaining_amount FROM loan_installments i WHERE i.loan_id=? ORDER BY i.installment_no',
        [loanId]);
  }

  /// Updates one unpaid installment while preserving the loan's total
  /// contractual principal and interest by rebalancing the final unpaid installment.
  Future<void> updateLoanInstallmentPlan({
    required int installmentId,
    required int principalAmount,
    required int interestAmount,
    required DateTime dueDate,
  }) async {
    if (principalAmount < 0 ||
        interestAmount < 0 ||
        principalAmount + interestAmount <= 0) {
      throw ArgumentError('مبلغ قسط باید معتبر و بزرگ‌تر از صفر باشد');
    }
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.rawQuery("""
        SELECT i.*, l.status AS loan_status
        FROM loan_installments i JOIN loans l ON l.id=i.loan_id
        WHERE i.id=? LIMIT 1
      """, [installmentId]);
      if (rows.isEmpty || rows.first['loan_status'] != 'active') {
        throw StateError('وام یا قسط فعال پیدا نشد');
      }
      final current = rows.first;
      if (current['status'] == 'paid') {
        throw StateError('قسط پرداخت‌شده قابل تغییر نیست');
      }
      final history = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM loan_payments WHERE installment_id=?',
              [installmentId])) ??
          0;
      if (history > 0) {
        throw StateError(
            'برای تغییر مبلغ این قسط ابتدا باید پرداخت‌های آن اصلاح شوند');
      }
      final oldPrincipal = current['principal_due'] as int;
      final oldInterest = current['interest_due'] as int;
      final principalDelta = principalAmount - oldPrincipal;
      final interestDelta = interestAmount - oldInterest;
      final others = await txn.query('loan_installments',
          where: "loan_id=? AND id!=? AND status!='paid'",
          whereArgs: [current['loan_id'], installmentId],
          orderBy: 'installment_no DESC',
          limit: 1);
      if ((principalDelta != 0 || interestDelta != 0) && others.isEmpty) {
        throw StateError(
            'برای حفظ جمع کل قرارداد، قسط دیگری برای تعدیل وجود ندارد');
      }
      if (others.isNotEmpty) {
        final last = others.first;
        final nextPrincipal = (last['principal_due'] as int) - principalDelta;
        final nextInterest = (last['interest_due'] as int) - interestDelta;
        if (nextPrincipal < (last['paid_principal'] as int) ||
            nextInterest < (last['paid_interest'] as int) ||
            nextPrincipal + nextInterest <= 0) {
          throw StateError(
              'مبلغ تعدیل‌شده قسط پایانی نمی‌تواند منفی یا کمتر از پرداخت قبلی باشد');
        }
        await txn.update(
            'loan_installments',
            {
              'principal_due': nextPrincipal,
              'interest_due': nextInterest,
            },
            where: 'id=?',
            whereArgs: [last['id']]);
      }
      await txn.update(
          'loan_installments',
          {
            'principal_due': principalAmount,
            'interest_due': interestAmount,
            'due_date': DateTime(dueDate.year, dueDate.month, dueDate.day, 12)
                .toIso8601String(),
          },
          where: 'id=?',
          whereArgs: [installmentId]);
    });
  }

  Future<List<Map<String, Object?>>> getLoanPayments(int loanId) async {
    final db = await database;
    return db.rawQuery(
        'SELECT p.*,t.title,t.fee,t.created_at,i.installment_no FROM loan_payments p JOIN journal_transactions t ON t.id=p.transaction_id JOIN loan_installments i ON i.id=p.installment_id WHERE p.loan_id=? ORDER BY p.paid_at DESC',
        [loanId]);
  }

  Future<Map<String, Object?>> getLoanDashboard({DateTime? month}) async {
    final db = await database;
    final j = Jalali.fromDateTime(month ?? DateTime.now());
    final from = Jalali(j.year, j.month, 1).toDateTime();
    final to = (j.month == 12
            ? Jalali(j.year + 1, 1, 1)
            : Jalali(j.year, j.month + 1, 1))
        .toDateTime();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueSoonEnd = today.add(const Duration(days: 8));
    final fromKey = from.toIso8601String().substring(0, 10);
    final toKey = to.toIso8601String().substring(0, 10);
    final todayKey = today.toIso8601String().substring(0, 10);
    final dueSoonEndKey = dueSoonEnd.toIso8601String().substring(0, 10);
    // One aggregate scan replaces three independent scans of active installments.
    final summary = (await db.rawQuery("""
      SELECT COUNT(DISTINCT l.id) AS active_count,
        COALESCE(SUM(i.principal_due-i.paid_principal+i.interest_due-i.paid_interest),0) AS remaining_total,
        COALESCE(SUM(CASE WHEN i.status!='paid' AND i.due_date>=? AND i.due_date<? THEN
          i.principal_due-i.paid_principal+i.interest_due-i.paid_interest ELSE 0 END),0) AS month_amount,
        COUNT(CASE WHEN i.status!='paid' AND i.due_date>=? AND i.due_date<? THEN 1 END) AS month_count,
        COUNT(CASE WHEN i.status!='paid' AND i.due_date<? THEN 1 END) AS overdue_count,
        COUNT(CASE WHEN i.status!='paid' AND i.due_date>=? AND i.due_date<? THEN 1 END) AS due_soon_count
      FROM loans l JOIN loan_installments i ON i.loan_id=l.id
      WHERE l.status='active'
    """, [fromKey, toKey, fromKey, toKey, todayKey, todayKey, dueSoonEndKey])).first;
    final next = await db.rawQuery(
        "SELECT i.id AS installment_id,i.due_date,i.installment_no,i.principal_due-i.paid_principal+i.interest_due-i.paid_interest AS remaining_amount,l.id AS loan_id,l.title AS loan_title FROM loan_installments i JOIN loans l ON l.id=i.loan_id WHERE l.status='active' AND i.status!='paid' ORDER BY i.due_date,i.installment_no LIMIT 1");
    return {
      'active_count': (summary['active_count'] as num?)?.toInt() ?? 0,
      'remaining_total': (summary['remaining_total'] as num?)?.toInt() ?? 0,
      'month_amount': (summary['month_amount'] as num?)?.toInt() ?? 0,
      'month_count': (summary['month_count'] as num?)?.toInt() ?? 0,
      'overdue_count': (summary['overdue_count'] as num?)?.toInt() ?? 0,
      'due_soon_count': (summary['due_soon_count'] as num?)?.toInt() ?? 0,
      'next_installment': next.isEmpty ? null : next.first
    };
  }

  Future<List<Map<String, Object?>>> getLoanInstallmentsOverview(
      {String status = 'all', int? loanId, DateTime? month}) async {
    final db = await database;
    final where = <String>["l.status='active'"];
    final args = <Object?>[];
    if (month != null) {
      final selected = Jalali.fromDateTime(month);
      final monthStart = Jalali(selected.year, selected.month, 1)
          .toDateTime().toIso8601String().substring(0, 10);
      final nextMonth = selected.month == 12
          ? Jalali(selected.year + 1, 1, 1)
          : Jalali(selected.year, selected.month + 1, 1);
      final monthEnd = nextMonth.toDateTime().toIso8601String().substring(0, 10);
      where.add('i.due_date >= ? AND i.due_date < ?');
      args..add(monthStart)..add(monthEnd);
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final dueSoonEnd = today.add(const Duration(days: 8));
    // Date-only boundaries preserve SQLite date() semantics for both legacy
    // YYYY-MM-DD values and current ISO timestamps, while keeping the column
    // sargable (no date() wrapper around due_date).
    final todayKey = today.toIso8601String().substring(0, 10);
    final tomorrowKey = tomorrow.toIso8601String().substring(0, 10);
    final dueSoonEndKey = dueSoonEnd.toIso8601String().substring(0, 10);
    switch (status) {
      case 'all':
        where.add("i.status!='paid'");
        break;
      case 'partial':
        where.add("i.status='partial'");
        break;
      case 'due':
        where.add("i.status!='paid'");
        where.add('i.due_date >= ? AND i.due_date < ?');
        args..add(todayKey)..add(tomorrowKey);
        break;
      case 'overdue':
        where.add("i.status!='paid'");
        where.add('i.due_date < ?');
        args.add(todayKey);
        break;
      case 'upcoming':
        where.add("i.status!='paid'");
        where.add('i.due_date >= ?');
        args.add(tomorrowKey);
        break;
      case 'due_soon':
        where.add("i.status!='paid'");
        where.add('i.due_date >= ? AND i.due_date < ?');
        args..add(todayKey)..add(dueSoonEndKey);
        break;
      default:
        throw ArgumentError.value(status, 'status', 'فیلتر اقساط نامعتبر است');
    }
    if (loanId != null) {
      where.add('l.id = ?');
      args.add(loanId);
    }
    return db.rawQuery('''
      SELECT i.*, l.id AS loan_id, l.title AS loan_title,
        i.principal_due-i.paid_principal AS remaining_principal,
        i.interest_due-i.paid_interest AS remaining_interest,
        i.principal_due-i.paid_principal+i.interest_due-i.paid_interest AS remaining_amount
      FROM loan_installments i JOIN loans l ON l.id=i.loan_id
      WHERE ${where.join(' AND ')}
      ORDER BY i.due_date,l.title,i.installment_no
    ''', args);
  }

  Future<int> payLoanInstallment(
      {required int installmentId,
      required int financialAccountId,
      required int principalAmount,
      required int interestAmount,
      int feeAmount = 0,
      DateTime? paidAt}) async {
    if (principalAmount < 0 ||
        interestAmount < 0 ||
        feeAmount < 0 ||
        principalAmount + interestAmount <= 0) {
      throw ArgumentError('مبلغ پرداخت نامعتبر است');
    }
    final db = await database;
    return db.transaction((txn) async {
      await _validateAssetAccounts(txn, [financialAccountId]);
      final financial = await txn.query('accounts',
          columns: ['name', 'account_kind'],
          where: 'id = ?',
          whereArgs: [financialAccountId],
          limit: 1);
      if (financial.isEmpty ||
          (financial.first['account_kind'] == null &&
              financial.first['name'] != 'کیف پول نقدی')) {
        throw StateError('حساب پرداخت‌کننده باید بانکی، نقدی یا کیف پول باشد');
      }
      final rows = await txn.rawQuery(
          "SELECT i.*,l.id AS loan_id,l.title AS loan_title,l.account_id FROM loan_installments i JOIN loans l ON l.id=i.loan_id WHERE i.id=? AND l.status='active' LIMIT 1",
          [installmentId]);
      if (rows.isEmpty) throw StateError('قسط موردنظر پیدا نشد');
      final r = rows.first;
      final pLeft = (r['principal_due'] as int) - (r['paid_principal'] as int);
      final iLeft = (r['interest_due'] as int) - (r['paid_interest'] as int);
      if (principalAmount > pLeft || interestAmount > iLeft) {
        throw StateError('مبلغ پرداختی از مانده اصل یا سود قسط بیشتر است');
      }
      final date = (paidAt ?? DateTime.now()).toIso8601String();
      final feeId = feeAmount > 0 ? await _bankFeeAccountId(txn) : null;
      int? interestId;
      if (interestAmount > 0) {
        final root = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT id FROM accounts WHERE type='expense' AND parent_id IS NULL LIMIT 1"));
        if (root == null) throw StateError('سرفصل هزینه‌ها یافت نشد');
        interestId = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT id FROM accounts WHERE name='سود تسهیلات' AND type='expense' AND parent_id=? LIMIT 1",
            [root]));
        interestId ??= await txn.insert('accounts', {
          'name': 'سود تسهیلات',
          'type': 'expense',
          'parent_id': root,
          'is_system': 1,
          'created_at': date
        });
      }
      final total = principalAmount + interestAmount;
      final tx = await txn.insert('journal_transactions', {
        'title':
            'پرداخت قسط ${r['loan_title'] as String} - ${r['installment_no'] as int}',
        'amount': total,
        'fee': feeAmount,
        'kind': 'expense',
        'transaction_type': 'loan_installment_payment',
        'created_at': date
      });
      await _insertJournalEntries(txn, tx, [
        if (principalAmount > 0)
          LedgerEntry(
              accountId: r['account_id'] as int, debit: principalAmount),
        if (interestAmount > 0)
          LedgerEntry(accountId: interestId!, debit: interestAmount),
        if (feeAmount > 0) LedgerEntry(accountId: feeId!, debit: feeAmount),
        LedgerEntry(accountId: financialAccountId, credit: total + feeAmount)
      ]);
      await _assertBalanced(txn, tx);
      final p = (r['paid_principal'] as int) + principalAmount,
          i = (r['paid_interest'] as int) + interestAmount;
      final done =
          p == (r['principal_due'] as int) && i == (r['interest_due'] as int);
      await txn.update(
          'loan_installments',
          {
            'paid_principal': p,
            'paid_interest': i,
            'status': done ? 'paid' : 'partial'
          },
          where: 'id=?',
          whereArgs: [installmentId]);
      final paymentId = await txn.insert('loan_payments', {
        'loan_id': r['loan_id'],
        'installment_id': installmentId,
        'transaction_id': tx,
        'principal_amount': principalAmount,
        'interest_amount': interestAmount,
        'fee_amount': feeAmount,
        'paid_at': date
      });
      final left = Sqflite.firstIntValue(await txn.rawQuery(
              "SELECT COUNT(*) FROM loan_installments WHERE loan_id=? AND status!='paid'",
              [r['loan_id']])) ??
          0;
      await txn.update(
          'loans',
          {
            'last_payment_date': date,
            'status': left == 0 ? 'closed' : 'active'
          },
          where: 'id=?',
          whereArgs: [r['loan_id']]);
      return paymentId;
    });
  }

  /// Settles all remaining installments atomically. Remaining contractual
  /// interest is included; no unconfigured early-settlement discount is assumed.
  Future<int> settleLoanFull({
    required int loanId,
    required int financialAccountId,
    int feeAmount = 0,
    int interestDiscountAmount = 0,
    DateTime? paidAt,
  }) async {
    if (feeAmount < 0 || interestDiscountAmount < 0) {
      throw ArgumentError('مبالغ کارمزد و تخفیف نمی‌توانند منفی باشند');
    }
    final db = await database;
    return db.transaction((txn) async {
      await _validateAssetAccounts(txn, [financialAccountId]);
      final financial = await txn.query('accounts',
          columns: ['name', 'account_kind'],
          where: 'id = ?',
          whereArgs: [financialAccountId],
          limit: 1);
      if (financial.isEmpty ||
          (financial.first['account_kind'] == null &&
              financial.first['name'] != 'کیف پول نقدی')) {
        throw StateError('حساب پرداخت‌کننده باید بانکی، نقدی یا کیف پول باشد');
      }
      final loans = await txn.query('loans',
          where: "id = ? AND status = 'active'", whereArgs: [loanId], limit: 1);
      if (loans.isEmpty) throw StateError('وام فعال موردنظر پیدا نشد');
      final loan = loans.first;
      final installments = await txn.query('loan_installments',
          where: "loan_id = ? AND status != 'paid'",
          whereArgs: [loanId],
          orderBy: 'installment_no');
      if (installments.isEmpty) throw StateError('این وام قبلاً تسویه شده است');

      final date = (paidAt ?? DateTime.now()).toIso8601String();
      final totalPrincipal = installments.fold<int>(
          0,
          (sum, row) =>
              sum +
              (row['principal_due'] as int) -
              (row['paid_principal'] as int));
      final totalInterest = installments.fold<int>(
          0,
          (sum, row) =>
              sum +
              (row['interest_due'] as int) -
              (row['paid_interest'] as int));
      if (totalPrincipal + totalInterest <= 0) {
        throw StateError('مانده قابل پرداختی برای این وام وجود ندارد');
      }
      if (interestDiscountAmount > totalInterest) {
        throw StateError('تخفیف سود نمی‌تواند از سود باقیمانده بیشتر باشد');
      }
      final netInterest = totalInterest - interestDiscountAmount;
      int? feeId;
      if (feeAmount > 0) feeId = await _bankFeeAccountId(txn);
      int? interestId;
      if (netInterest > 0) {
        final root = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT id FROM accounts WHERE type='expense' AND parent_id IS NULL LIMIT 1"));
        if (root == null) throw StateError('سرفصل هزینه‌ها یافت نشد');
        interestId = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT id FROM accounts WHERE name='سود تسهیلات' AND type='expense' AND parent_id=? LIMIT 1",
            [root]));
        interestId ??= await txn.insert('accounts', {
          'name': 'سود تسهیلات',
          'type': 'expense',
          'parent_id': root,
          'is_system': 1,
          'created_at': date,
        });
      }
      var firstPaymentId = 0;
      var discountRemaining = interestDiscountAmount;
      for (var index = 0; index < installments.length; index++) {
        final row = installments[index];
        final principal =
            (row['principal_due'] as int) - (row['paid_principal'] as int);
        final contractualInterest =
            (row['interest_due'] as int) - (row['paid_interest'] as int);
        final discount = discountRemaining < contractualInterest
            ? discountRemaining
            : contractualInterest;
        discountRemaining -= discount;
        final interest = contractualInterest - discount;
        final fee = index == 0 ? feeAmount : 0;
        final no = row['installment_no'] as int;
        final amount = principal + interest;
        final tx = await txn.insert('journal_transactions', {
          'title': 'تسویه زودهنگام وام ${loan['title']} - قسط $no',
          'amount': amount,
          'fee': fee,
          'kind': 'expense',
          'transaction_type': 'loan_installment_payment',
          'created_at': date,
        });
        await _insertJournalEntries(txn, tx, [
          if (principal > 0)
            LedgerEntry(accountId: loan['account_id'] as int, debit: principal),
          if (interest > 0)
            LedgerEntry(accountId: interestId!, debit: interest),
          if (fee > 0) LedgerEntry(accountId: feeId!, debit: fee),
          LedgerEntry(accountId: financialAccountId, credit: amount + fee),
        ]);
        await _assertBalanced(txn, tx);
        await txn.update(
            'loan_installments',
            {
              'paid_principal': row['principal_due'],
              'paid_interest': row['interest_due'],
              'status': 'paid',
            },
            where: 'id = ?',
            whereArgs: [row['id']]);
        final paymentId = await txn.insert('loan_payments', {
          'loan_id': loanId,
          'installment_id': row['id'],
          'transaction_id': tx,
          'principal_amount': principal,
          'interest_amount': interest,
          'fee_amount': fee,
          'interest_discount_amount': discount,
          'paid_at': date,
        });
        if (firstPaymentId == 0) firstPaymentId = paymentId;
      }
      await txn.update(
          'loans',
          {
            'last_payment_date': date,
            'status': 'closed',
            'paid_installments': loan['installment_count'],
          },
          where: 'id = ?',
          whereArgs: [loanId]);
      return firstPaymentId;
    });
  }

  Future<void> addLoanPaymentAttachment(
      {required int paymentId,
      required String fileName,
      required String filePath,
      String? mimeType}) async {
    if (fileName.trim().isEmpty || filePath.trim().isEmpty) {
      throw ArgumentError('مشخصات پیوست نامعتبر است');
    }
    final db = await database;
    await db.insert('loan_payment_attachments', {
      'payment_id': paymentId,
      'file_name': fileName.trim(),
      'file_path': filePath.trim(),
      'mime_type': mimeType,
      'created_at': DateTime.now().toIso8601String()
    });
  }

  Future<List<Map<String, Object?>>> getLoanPaymentAttachments(
      int paymentId) async {
    final db = await database;
    return db.query('loan_payment_attachments',
        where: 'payment_id=?', whereArgs: [paymentId], orderBy: 'id');
  }

  Future<void> deleteLoanPayment(int paymentId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'loan_payments',
        where: 'id = ?',
        whereArgs: [paymentId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('پرداخت قسط پیدا نشد');
      final payment = rows.first;
      final transactionId = payment['transaction_id'] as int;
      final documents = await txn.query(
        'journal_transactions',
        where: "id = ? AND transaction_type = 'loan_installment_payment'",
        whereArgs: [transactionId],
        limit: 1,
      );
      if (documents.isEmpty) {
        throw StateError('سند حسابداری این پرداخت قابل شناسایی نیست');
      }
      await _assertBalanced(txn, transactionId);

      final installmentId = payment['installment_id'] as int;
      final installments = await txn.query(
        'loan_installments',
        where: 'id = ? AND loan_id = ?',
        whereArgs: [installmentId, payment['loan_id']],
        limit: 1,
      );
      if (installments.isEmpty) {
        throw StateError('قسط مرتبط با پرداخت پیدا نشد');
      }
      final installment = installments.first;
      final principal = (installment['paid_principal'] as num).toInt() -
          (payment['principal_amount'] as num).toInt();
      final interest = (installment['paid_interest'] as num).toInt() -
          (payment['interest_amount'] as num).toInt();
      if (principal < 0 || interest < 0) {
        throw StateError('سوابق پرداخت با مانده قسط سازگار نیست؛ حذف متوقف شد');
      }
      final principalDue = (installment['principal_due'] as num).toInt();
      final interestDue = (installment['interest_due'] as num).toInt();
      final status = principal == principalDue && interest == interestDue
          ? 'paid'
          : principal == 0 && interest == 0
              ? 'pending'
              : 'partial';

      // Delete the payment first so its attachment rows are cascaded safely.
      await txn
          .delete('loan_payments', where: 'id = ?', whereArgs: [paymentId]);
      await txn.update(
          'loan_installments',
          {
            'paid_principal': principal,
            'paid_interest': interest,
            'status': status,
          },
          where: 'id = ?',
          whereArgs: [installmentId]);
      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);
      await txn.delete('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId]);

      final loanId = payment['loan_id'] as int;
      final unpaidCount = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT COUNT(*) FROM loan_installments WHERE loan_id = ? AND status != 'paid'",
            [loanId],
          )) ??
          0;
      final paidCount = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT COUNT(*) FROM loan_installments WHERE loan_id = ? AND status = 'paid'",
            [loanId],
          )) ??
          0;
      final lastPayment = (await txn.rawQuery(
        'SELECT MAX(paid_at) AS last_payment_date FROM loan_payments WHERE loan_id = ?',
        [loanId],
      ))
          .first['last_payment_date'];
      await txn.update(
          'loans',
          {
            'paid_installments': paidCount,
            'last_payment_date': lastPayment,
            'status': unpaidCount == 0 ? 'closed' : 'active',
          },
          where: 'id = ?',
          whereArgs: [loanId]);
    });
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
    if (rows.isEmpty) throw StateError('حساب موردنظر پیدا نشد');
    final used = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM journal_entries WHERE account_id = ?',
      [id],
    ));
    final children = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM accounts WHERE parent_id = ?',
      [id],
    ));
    final reconciliations = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM bank_reconciliations WHERE account_id = ?',
          [id],
        )) ??
        0;
    final linkedGoals = Sqflite.firstIntValue(await db.rawQuery(
          "SELECT COUNT(*) FROM financial_goals WHERE account_id = ?",
          [id],
        )) ??
        0;
    if ((used ?? 0) > 0 ||
        (children ?? 0) > 0 ||
        reconciliations > 0 ||
        linkedGoals > 0) {
      throw StateError(
          'این حساب سابقه مالی، مغایرت، هدف متصل یا زیرحساب دارد و قابل حذف نیست');
    }
    await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> createCreditPlatform({required String name, int initialCreditLimit = 0}) async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError('نام پلتفرم الزامی است');
    if (initialCreditLimit < 0) throw ArgumentError('اعتبار اولیه نمی‌تواند منفی باشد');
    final db = await database;
    return db.transaction((txn) async {
      final duplicate = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM credit_platforms WHERE name = ?',
              [normalized])) ??
          0;
      if (duplicate > 0) throw StateError('این پلتفرم قبلاً ثبت شده است');
      var parentId = Sqflite.firstIntValue(await txn.rawQuery(
          "SELECT id FROM accounts WHERE type='liability' AND name='خرید اعتباری' AND parent_id IS NOT NULL LIMIT 1"));
      if (parentId == null) {
        final rootId = Sqflite.firstIntValue(await txn.rawQuery(
            "SELECT id FROM accounts WHERE type='liability' AND parent_id IS NULL LIMIT 1"));
        if (rootId == null) throw StateError('سرفصل بدهی‌ها پیدا نشد');
        parentId = await txn.insert('accounts', {
          'name': 'خرید اعتباری',
          'type': 'liability',
          'parent_id': rootId,
          'created_at': DateTime.now().toIso8601String()
        });
      }
      final now = DateTime.now().toIso8601String();
      final accountId = await txn.insert('accounts', {
        'name': normalized,
        'type': 'liability',
        'parent_id': parentId,
        'created_at': now
      });
      return txn.insert('credit_platforms', {
        'name': normalized,
        'liability_account_id': accountId,
        'credit_limit': initialCreditLimit,
        'is_active': 1,
        'created_at': now,
        'updated_at': now
      });
    });
  }

  Future<List<Map<String, Object?>>> getCreditPlatforms(
      {bool activeOnly = false}) async {
    final db = await database;
    final where = activeOnly ? 'WHERE p.is_active=1' : '';
    return db.rawQuery('''SELECT p.id,p.name,p.is_active,p.liability_account_id,p.credit_limit,
      COALESCE((SELECT SUM(i.amount-i.paid_amount) FROM credit_purchase_installments i JOIN credit_purchases c ON c.id=i.purchase_id WHERE c.platform_id=p.id),0) AS remaining_amount,
      CASE WHEN p.credit_limit <= 0 THEN NULL ELSE p.credit_limit - COALESCE((SELECT SUM(i.amount-i.paid_amount) FROM credit_purchase_installments i JOIN credit_purchases c ON c.id=i.purchase_id WHERE c.platform_id=p.id),0) END AS available_credit,
      (SELECT COUNT(*) FROM credit_purchases c WHERE c.platform_id=p.id AND c.status!='settled') AS open_purchase_count
      FROM credit_platforms p $where ORDER BY p.is_active DESC,p.name COLLATE NOCASE''');
  }

  Future<void> updateCreditPlatform(
      {required int platformId,
      required String name,
      required bool isActive,
      int? creditLimit}) async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError('نام پلتفرم الزامی است');
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('credit_platforms',
          where: 'id=?', whereArgs: [platformId], limit: 1);
      if (rows.isEmpty) throw StateError('پلتفرم پیدا نشد');
      final duplicate = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM credit_platforms WHERE name=? AND id<>?',
              [normalized, platformId])) ??
          0;
      if (duplicate > 0) {
        throw StateError('نام این پلتفرم قبلاً استفاده شده است');
      }
      if (creditLimit != null && creditLimit < 0) {
        throw ArgumentError('سقف اعتبار نمی‌تواند منفی باشد');
      }
      if (creditLimit != null) {
        final outstanding = Sqflite.firstIntValue(await txn.rawQuery('''
          SELECT COALESCE(SUM(i.amount - i.paid_amount), 0)
          FROM credit_purchase_installments i
          JOIN credit_purchases c ON c.id = i.purchase_id
          WHERE c.platform_id = ?
        ''', [platformId])) ?? 0;
        if (creditLimit < outstanding) {
          throw StateError('سقف اعتبار جدید نمی‌تواند از بدهی باز پلتفرم کمتر باشد.');
        }
      }
      final now = DateTime.now().toIso8601String();
      await txn.update(
          'credit_platforms',
          {
            'name': normalized,
            if (creditLimit != null) 'credit_limit': creditLimit,
            'is_active': isActive ? 1 : 0,
            'updated_at': now
          },
          where: 'id=?',
          whereArgs: [platformId]);
      await txn.update('accounts', {'name': normalized},
          where: 'id=?', whereArgs: [rows.first['liability_account_id']]);
    });
  }

  DateTime _creditPurchaseNextDate(
      DateTime date, String period, int interval) {
    if (period == 'weekly') {
      return date.add(Duration(days: interval));
    }
    final monthIndex = date.year * 12 + date.month - 1 + interval;
    final year = monthIndex ~/ 12;
    final month = monthIndex % 12 + 1;
    final nextMonth = month == 12
        ? DateTime(year + 1, 1, 1)
        : DateTime(year, month + 1, 1);
    final lastDay = nextMonth.subtract(const Duration(days: 1)).day;
    return DateTime(year, month, date.day > lastDay ? lastDay : date.day,
        date.hour, date.minute, date.second);
  }

  List<Map<String, Object?>> _validateCreditInstallmentPlan(
    int purchaseAmount,
    int installmentCount,
    DateTime firstDueDate,
    String period,
    int periodInterval,
    List<Map<String, Object?>>? requestedPlan,
  ) {
    final plan = requestedPlan ??
        (() {
          final base = purchaseAmount ~/ installmentCount;
          var due = firstDueDate;
          return List.generate(installmentCount, (i) {
            final amount = i == installmentCount - 1
                ? purchaseAmount - base * (installmentCount - 1)
                : base;
            final row = <String, Object?>{'amount': amount, 'due_date': due};
            due = _creditPurchaseNextDate(
                firstDueDate, period, periodInterval * (i + 1));
            return row;
          });
        })();
    if (plan.length != installmentCount) {
      throw ArgumentError(
          'تعداد ردیف‌های برنامه اقساط با تعداد اقساط برابر نیست');
    }
    var total = 0;
    final normalized = <Map<String, Object?>>[];
    for (final row in plan) {
      final amount = (row['amount'] as num?)?.toInt() ?? 0;
      final rawDate = row['due_date'];
      final due = rawDate is DateTime
          ? rawDate
          : DateTime.tryParse(rawDate?.toString() ?? '');
      if (amount <= 0 || due == null) {
        throw ArgumentError('مبلغ و تاریخ هر قسط باید معتبر باشد');
      }
      total += amount;
      normalized.add({'amount': amount, 'due_date': due});
    }
    if (total != purchaseAmount) {
      throw ArgumentError('مجموع اقساط باید دقیقاً برابر مبلغ خرید باشد');
    }
    return normalized;
  }

  Future<int> createCreditPurchase({
    required int platformId,
    required String title,
    required int purchaseAmount,
    required int categoryAccountId,
    required int installmentCount,
    required String period,
    int periodInterval = 1,
    required DateTime purchasedAt,
    required DateTime firstDueDate,
    List<Map<String, Object?>>? installmentPlan,
  }) async {
    final name = title.trim();
    if (name.isEmpty) throw ArgumentError('شرح خرید الزامی است');
    if (purchaseAmount <= 0 ||
        installmentCount <= 0 ||
        purchaseAmount < installmentCount) {
      throw ArgumentError('مبلغ و تعداد اقساط باید معتبر باشند');
    }
    if ((period != 'monthly' && period != 'weekly') ||
        periodInterval < 1 ||
        periodInterval > 365) {
      throw ArgumentError('دوره یا فاصله اقساط نامعتبر است');
    }
    final db = await database;
    return db.transaction((txn) async {
      final platforms = await txn.query('credit_platforms',
          where: 'id=? AND is_active=1', whereArgs: [platformId], limit: 1);
      if (platforms.isEmpty) throw StateError('پلتفرم فعال پیدا نشد');
      final categories = await txn.query('accounts',
          where: "id=? AND type='expense' AND parent_id IS NOT NULL",
          whereArgs: [categoryAccountId],
          limit: 1);
      if (categories.isEmpty) throw StateError('دسته هزینه معتبر نیست');
      final children = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM accounts WHERE parent_id=?',
              [categoryAccountId])) ??
          0;
      if (children > 0) {
        throw StateError('برای خرید، حساب تفصیلی هزینه را انتخاب کنید');
      }
      final platform = platforms.first;
      final creditLimit = (platform['credit_limit'] as num?)?.toInt() ?? 0;
      if (creditLimit > 0) {
        final outstanding = Sqflite.firstIntValue(await txn.rawQuery('''
          SELECT COALESCE(SUM(i.amount - i.paid_amount), 0)
          FROM credit_purchase_installments i
          JOIN credit_purchases c ON c.id = i.purchase_id
          WHERE c.platform_id = ?
        ''', [platformId])) ?? 0;
        if (purchaseAmount > creditLimit - outstanding) {
          throw StateError(
            'مبلغ خرید از اعتبار قابل استفاده این پلتفرم بیشتر است. اعتبار قابل استفاده: ${(creditLimit - outstanding).clamp(0, creditLimit)} ریال',
          );
        }
      }
      final date = purchasedAt.toIso8601String();
      final txId = await txn.insert('journal_transactions', {
        'title': 'خرید اعتباری: $name',
        'amount': purchaseAmount,
        'fee': 0,
        'kind': 'expense',
        'transaction_type': 'credit_purchase',
        'created_at': date,
      });
      await _insertJournalEntries(txn, txId, [
        LedgerEntry(accountId: categoryAccountId, debit: purchaseAmount),
        LedgerEntry(
            accountId: platform['liability_account_id'] as int,
            credit: purchaseAmount),
      ]);
      await _assertBalanced(txn, txId);
      final now = DateTime.now().toIso8601String();
      final purchaseId = await txn.insert('credit_purchases', {
        'platform_id': platformId,
        'title': name,
        'purchase_amount': purchaseAmount,
        'category_account_id': categoryAccountId,
        'installment_count': installmentCount,
        'period': period,
        'period_interval': periodInterval,
        'first_due_date': firstDueDate.toIso8601String(),
        'purchased_at': date,
        'transaction_id': txId,
        'status': 'active',
        'created_at': now,
        'updated_at': now,
      });
      final plan = _validateCreditInstallmentPlan(purchaseAmount,
          installmentCount, firstDueDate, period, periodInterval, installmentPlan);
      for (var i = 0; i < plan.length; i++) {
        await txn.insert('credit_purchase_installments', {
          'purchase_id': purchaseId,
          'installment_no': i + 1,
          'due_date': (plan[i]['due_date'] as DateTime).toIso8601String(),
          'amount': plan[i]['amount'],
          'paid_amount': 0,
          'status': 'pending',
        });
      }
      return purchaseId;
    });
  }

  Future<List<Map<String, Object?>>> getCreditPurchases(
      {String status = 'all', int? platformId}) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];
    if (status != 'all') {
      where.add('c.status = ?');
      args.add(status);
    }
    if (platformId != null) {
      where.add('c.platform_id = ?');
      args.add(platformId);
    }
    return db.rawQuery('''
      SELECT c.*,p.name AS platform_name,p.liability_account_id,
        COALESCE(a.paid_amount,0) AS paid_amount,
        COALESCE(a.remaining_amount,0) AS remaining_amount,
        COALESCE(a.remaining_installments,0) AS remaining_installments
      FROM credit_purchases c JOIN credit_platforms p ON p.id=c.platform_id
      LEFT JOIN (
        SELECT purchase_id,SUM(paid_amount) AS paid_amount,
          SUM(amount-paid_amount) AS remaining_amount,
          SUM(CASE WHEN paid_amount<amount THEN 1 ELSE 0 END) AS remaining_installments
        FROM credit_purchase_installments GROUP BY purchase_id
      ) a ON a.purchase_id=c.id
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY c.purchased_at DESC,c.id DESC
    ''', args);
  }

  Future<List<Map<String, Object?>>> getCreditPurchaseInstallments(
      {String status = 'all', int? purchaseId, int? platformId}) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];
    if (status != 'all') {
      where.add('i.status = ?');
      args.add(status);
    }
    if (purchaseId != null) {
      where.add('c.id = ?');
      args.add(purchaseId);
    }
    if (platformId != null) {
      where.add('c.platform_id = ?');
      args.add(platformId);
    }
    return db.rawQuery('''
      SELECT i.*,c.title AS purchase_title,c.platform_id,p.name AS platform_name,
        c.purchase_amount,c.status AS purchase_status,
        (i.amount-i.paid_amount) AS remaining_amount
      FROM credit_purchase_installments i
      JOIN credit_purchases c ON c.id=i.purchase_id
      JOIN credit_platforms p ON p.id=c.platform_id
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY i.due_date,p.name,c.title,i.installment_no
    ''', args);
  }

  Future<int> payCreditPurchase({
    required int purchaseId,
    required int amount,
    required int financialAccountId,
    int feeAmount = 0,
    DateTime? paidAt,
  }) async {
    if (amount <= 0 || feeAmount < 0) {
      throw ArgumentError('مبلغ پرداخت یا کارمزد نامعتبر است');
    }
    final db = await database;
    return db.transaction((txn) async {
      await _validateAssetAccounts(txn, [financialAccountId]);
      final purchases = await txn.rawQuery('''SELECT c.*,p.liability_account_id
        FROM credit_purchases c JOIN credit_platforms p ON p.id=c.platform_id WHERE c.id=?''',
          [purchaseId]);
      if (purchases.isEmpty) throw StateError('خرید اعتباری پیدا نشد');
      final purchase = purchases.first;
      final installments = await txn.query('credit_purchase_installments',
          where: 'purchase_id=? AND paid_amount<amount',
          whereArgs: [purchaseId],
          orderBy: 'due_date,installment_no');
      final remaining = installments.fold<int>(
          0,
          (sum, row) =>
              sum + (row['amount'] as int) - (row['paid_amount'] as int));
      if (amount > remaining) {
        throw StateError('مبلغ پرداخت از مانده خرید بیشتر است');
      }
      final financial = await txn.query('accounts',
          columns: ['id', 'name', 'account_kind'],
          where: 'id=?',
          whereArgs: [financialAccountId],
          limit: 1);
      if (financial.isEmpty ||
          (financial.first['account_kind'] == null &&
              financial.first['name'] != 'کیف پول نقدی')) {
        throw StateError('حساب انتخابی باید بانکی، نقدی یا کیف پول باشد');
      }
      final date = (paidAt ?? DateTime.now()).toIso8601String();
      final txId = await txn.insert('journal_transactions', {
        'title': 'پرداخت خرید اعتباری: ${purchase['title'] as String}',
        'amount': amount,
        'fee': feeAmount,
        'kind': 'transfer',
        'transaction_type': 'credit_purchase_payment',
        'created_at': date,
      });
      final entries = <LedgerEntry>[
        LedgerEntry(
            accountId: purchase['liability_account_id'] as int, debit: amount),
        if (feeAmount > 0)
          LedgerEntry(
              accountId: await _bankFeeAccountId(txn), debit: feeAmount),
        LedgerEntry(accountId: financialAccountId, credit: amount + feeAmount),
      ];
      await _insertJournalEntries(txn, txId, entries);
      await _assertBalanced(txn, txId);
      final paymentId = await txn.insert('credit_purchase_payments', {
        'purchase_id': purchaseId,
        'transaction_id': txId,
        'amount': amount,
        'fee_amount': feeAmount,
        'paid_at': date,
      });
      var left = amount;
      for (final installment in installments) {
        if (left <= 0) break;
        final due = (installment['amount'] as int) -
            (installment['paid_amount'] as int);
        final allocated = left < due ? left : due;
        await txn.insert('credit_purchase_payment_allocations', {
          'payment_id': paymentId,
          'installment_id': installment['id'],
          'amount': allocated,
        });
        final newPaid = (installment['paid_amount'] as int) + allocated;
        await txn.update(
            'credit_purchase_installments',
            {
              'paid_amount': newPaid,
              'status': newPaid == (installment['amount'] as int)
                  ? 'paid'
                  : 'partial',
            },
            where: 'id=?',
            whereArgs: [installment['id']]);
        left -= allocated;
      }
      await txn.update(
          'credit_purchases',
          {
            'status': remaining - amount == 0 ? 'settled' : 'partial',
            'updated_at': date,
          },
          where: 'id=?',
          whereArgs: [purchaseId]);
      return paymentId;
    });
  }

  /// Atomically pays the outstanding balances of selected installments.
  /// A separate payment/journal document is created per purchase, while every
  /// document uses the same selected financial account and payment date.
  Future<int> payCreditPurchaseInstallments({
    required List<int> installmentIds,
    required int financialAccountId,
    DateTime? paidAt,
  }) async {
    final ids = installmentIds.toSet().toList();
    if (ids.isEmpty) throw ArgumentError('حداقل یک قسط را انتخاب کنید');
    final db = await database;
    return db.transaction((txn) async {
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
        throw StateError('حساب انتخابی باید بانکی، نقدی یا کیف پول باشد');
      }

      final placeholders = List.filled(ids.length, '?').join(',');
      final rows = await txn.rawQuery('''
        SELECT i.*, c.id AS purchase_id, c.title AS purchase_title,
          c.platform_id, p.liability_account_id
        FROM credit_purchase_installments i
        JOIN credit_purchases c ON c.id = i.purchase_id
        JOIN credit_platforms p ON p.id = c.platform_id
        WHERE i.id IN ($placeholders)
        ORDER BY i.due_date, i.installment_no
      ''', ids);
      if (rows.length != ids.length) {
        throw StateError('یک یا چند قسط انتخاب‌شده پیدا نشد');
      }
      final platformIds = rows.map((row) => row['platform_id'] as int).toSet();
      if (platformIds.length != 1) {
        throw StateError(
            'پرداخت گروهی فقط برای اقساط یک پلتفرم اعتباری مجاز است');
      }
      for (final row in rows) {
        final amount = (row['amount'] as num).toInt();
        final paid = (row['paid_amount'] as num).toInt();
        if (paid >= amount) {
          throw StateError('یکی از اقساط انتخاب‌شده قبلاً تسویه شده است');
        }
      }

      final date = (paidAt ?? DateTime.now()).toIso8601String();
      final byPurchase = <int, List<Map<String, Object?>>>{};
      for (final row in rows) {
        final purchaseId = row['purchase_id'] as int;
        byPurchase.putIfAbsent(purchaseId, () => []).add(row);
      }

      for (final entry in byPurchase.entries) {
        final selected = entry.value;
        final purchase = selected.first;
        final purchaseId = entry.key;
        final paymentAmount = selected.fold<int>(0, (sum, row) {
          return sum +
              (row['amount'] as num).toInt() -
              (row['paid_amount'] as num).toInt();
        });
        final txId = await txn.insert('journal_transactions', {
          'title': 'پرداخت اقساط خرید اعتباری: ${purchase['purchase_title']}',
          'amount': paymentAmount,
          'fee': 0,
          'kind': 'transfer',
          'transaction_type': 'credit_purchase_payment',
          'created_at': date,
        });
        await _insertJournalEntries(txn, txId, [
          LedgerEntry(
            accountId: purchase['liability_account_id'] as int,
            debit: paymentAmount,
          ),
          LedgerEntry(
            accountId: financialAccountId,
            credit: paymentAmount,
          ),
        ]);
        await _assertBalanced(txn, txId);
        final paymentId = await txn.insert('credit_purchase_payments', {
          'purchase_id': purchaseId,
          'transaction_id': txId,
          'amount': paymentAmount,
          'fee_amount': 0,
          'paid_at': date,
        });

        for (final installment in selected) {
          final due = (installment['amount'] as num).toInt();
          final paid = (installment['paid_amount'] as num).toInt();
          final remaining = due - paid;
          await txn.insert('credit_purchase_payment_allocations', {
            'payment_id': paymentId,
            'installment_id': installment['id'],
            'amount': remaining,
          });
          await txn.update(
            'credit_purchase_installments',
            {'paid_amount': due, 'status': 'paid'},
            where: 'id = ?',
            whereArgs: [installment['id']],
          );
        }

        final remaining = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COALESCE(SUM(amount - paid_amount), 0) FROM credit_purchase_installments WHERE purchase_id = ?',
              [purchaseId],
            )) ??
            0;
        final paidTotal = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COALESCE(SUM(paid_amount), 0) FROM credit_purchase_installments WHERE purchase_id = ?',
              [purchaseId],
            )) ??
            0;
        await txn.update(
          'credit_purchases',
          {
            'status': remaining == 0
                ? 'settled'
                : paidTotal > 0
                    ? 'partial'
                    : 'active',
            'updated_at': date,
          },
          where: 'id = ?',
          whereArgs: [purchaseId],
        );
      }
      return byPurchase.length;
    });
  }

  Future<List<Map<String, Object?>>> getCreditPurchasePayments(
      int purchaseId) async {
    final db = await database;
    return db.rawQuery('''SELECT p.*,t.title AS transaction_title,
      (SELECT COUNT(*) FROM credit_purchase_payment_allocations a WHERE a.payment_id=p.id) AS allocated_installment_count
      FROM credit_purchase_payments p JOIN journal_transactions t ON t.id=p.transaction_id
      WHERE p.purchase_id=? ORDER BY p.paid_at DESC,p.id DESC''', [purchaseId]);
  }

  Future<void> deleteCreditPurchasePayment(int paymentId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'credit_purchase_payments',
        where: 'id = ?',
        whereArgs: [paymentId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('پرداخت خرید اعتباری پیدا نشد');
      final payment = rows.first;
      final transactionId = payment['transaction_id'] as int;
      final documents = await txn.query(
        'journal_transactions',
        where: "id = ? AND transaction_type = 'credit_purchase_payment'",
        whereArgs: [transactionId],
        limit: 1,
      );
      if (documents.isEmpty) {
        throw StateError('سند حسابداری پرداخت قابل شناسایی نیست');
      }
      await _assertBalanced(txn, transactionId);

      final allocations = await txn.query(
        'credit_purchase_payment_allocations',
        where: 'payment_id = ?',
        whereArgs: [paymentId],
      );
      for (final allocation in allocations) {
        final installmentId = allocation['installment_id'] as int;
        final amount = (allocation['amount'] as num).toInt();
        final installmentRows = await txn.query(
          'credit_purchase_installments',
          where: 'id = ?',
          whereArgs: [installmentId],
          limit: 1,
        );
        if (installmentRows.isEmpty) {
          throw StateError('قسط تخصیص‌یافته پیدا نشد؛ حذف پرداخت متوقف شد');
        }
        final installment = installmentRows.first;
        final paid = (installment['paid_amount'] as num).toInt() - amount;
        if (paid < 0) throw StateError('تخصیص پرداخت با مانده قسط سازگار نیست');
        final due = (installment['amount'] as num).toInt();
        await txn.update(
            'credit_purchase_installments',
            {
              'paid_amount': paid,
              'status': paid == 0
                  ? 'pending'
                  : paid == due
                      ? 'paid'
                      : 'partial',
            },
            where: 'id = ?',
            whereArgs: [installmentId]);
      }

      // Removing the payment cascades its allocations and attachment metadata.
      await txn.delete('credit_purchase_payments',
          where: 'id = ?', whereArgs: [paymentId]);
      await txn.delete('journal_entries',
          where: 'transaction_id = ?', whereArgs: [transactionId]);
      await txn.delete('journal_transactions',
          where: 'id = ?', whereArgs: [transactionId]);

      final purchaseId = payment['purchase_id'] as int;
      final totals = (await txn.rawQuery('''
        SELECT COALESCE(SUM(amount - paid_amount), 0) AS remaining,
          COALESCE(SUM(paid_amount), 0) AS paid
        FROM credit_purchase_installments WHERE purchase_id = ?
      ''', [purchaseId])).first;
      final remaining = (totals['remaining'] as num).toInt();
      final paid = (totals['paid'] as num).toInt();
      final status = remaining == 0
          ? 'settled'
          : paid > 0
              ? 'partial'
              : 'active';
      await txn.update(
          'credit_purchases',
          {
            'status': status,
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [purchaseId]);
    });
  }

  Future<void> addCreditPurchasePaymentAttachment(
      {required int paymentId,
      required String fileName,
      required String filePath,
      String? mimeType}) async {
    if (fileName.trim().isEmpty || filePath.trim().isEmpty) {
      throw ArgumentError('مشخصات پیوست نامعتبر است');
    }
    final db = await database;
    await db.insert('credit_purchase_payment_attachments', {
      'payment_id': paymentId,
      'file_name': fileName.trim(),
      'file_path': filePath.trim(),
      'mime_type': mimeType,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> getCreditPurchasePaymentAttachments(
      int paymentId) async {
    final db = await database;
    return db.query('credit_purchase_payment_attachments',
        where: 'payment_id=?', whereArgs: [paymentId], orderBy: 'id');
  }

  Future<void> updateCreditPurchase({
    required int purchaseId,
    required int platformId,
    required String title,
    required int purchaseAmount,
    required int categoryAccountId,
    required int installmentCount,
    required String period,
    int periodInterval = 1,
    required DateTime purchasedAt,
    required DateTime firstDueDate,
    List<Map<String, Object?>>? installmentPlan,
  }) async {
    final name = title.trim();
    if (name.isEmpty ||
        purchaseAmount <= 0 ||
        installmentCount <= 0 ||
        purchaseAmount < installmentCount ||
        (period != 'monthly' && period != 'weekly') ||
        periodInterval < 1 ||
        periodInterval > 365) {
      throw ArgumentError('اطلاعات خرید معتبر نیست');
    }
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('credit_purchases',
          where: 'id=?', whereArgs: [purchaseId], limit: 1);
      if (rows.isEmpty) throw StateError('خرید اعتباری پیدا نشد');
      final purchase = rows.first;
      final paymentCount = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM credit_purchase_payments WHERE purchase_id=?',
              [purchaseId])) ??
          0;
      if (paymentCount > 0) {
        throw StateError(
            'خرید دارای سابقه پرداخت است؛ تغییر مبلغ یا برنامه اقساط مجاز نیست');
      }
      final category = await txn.query('accounts',
          where: "id=? AND type='expense' AND parent_id IS NOT NULL",
          whereArgs: [categoryAccountId],
          limit: 1);
      if (category.isEmpty) throw StateError('دسته هزینه معتبر نیست');
      final childCount = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM accounts WHERE parent_id=?',
              [categoryAccountId])) ??
          0;
      if (childCount > 0) throw StateError('حساب تفصیلی هزینه را انتخاب کنید');
      final platform = await txn.query('credit_platforms',
          where: 'id=?', whereArgs: [platformId], limit: 1);
      if (platform.isEmpty) throw StateError('پلتفرم خرید پیدا نشد');
      final creditLimit =
          (platform.first['credit_limit'] as num?)?.toInt() ?? 0;
      if (creditLimit > 0) {
        final outstandingOther = Sqflite.firstIntValue(await txn.rawQuery('''
          SELECT COALESCE(SUM(i.amount - i.paid_amount), 0)
          FROM credit_purchase_installments i
          JOIN credit_purchases c ON c.id = i.purchase_id
          WHERE c.platform_id = ? AND c.id <> ?
        ''', [platformId, purchaseId])) ?? 0;
        if (purchaseAmount > creditLimit - outstandingOther) {
          throw StateError('مبلغ خرید از اعتبار قابل استفاده این پلتفرم بیشتر است.');
        }
      }
      final txId = purchase['transaction_id'] as int;
      await txn.update(
          'journal_transactions',
          {
            'title': 'خرید اعتباری: $name',
            'amount': purchaseAmount,
            'created_at': purchasedAt.toIso8601String(),
          },
          where: 'id=?',
          whereArgs: [txId]);
      await txn.delete('journal_entries',
          where: 'transaction_id=?', whereArgs: [txId]);
      await _insertJournalEntries(txn, txId, [
        LedgerEntry(accountId: categoryAccountId, debit: purchaseAmount),
        LedgerEntry(
            accountId: platform.first['liability_account_id'] as int,
            credit: purchaseAmount),
      ]);
      await _assertBalanced(txn, txId);
      await txn.delete('credit_purchase_installments',
          where: 'purchase_id=?', whereArgs: [purchaseId]);
      final plan = _validateCreditInstallmentPlan(purchaseAmount,
          installmentCount, firstDueDate, period, periodInterval, installmentPlan);
      for (var i = 0; i < plan.length; i++) {
        await txn.insert('credit_purchase_installments', {
          'purchase_id': purchaseId,
          'installment_no': i + 1,
          'due_date': (plan[i]['due_date'] as DateTime).toIso8601String(),
          'amount': plan[i]['amount'],
          'paid_amount': 0,
          'status': 'pending',
        });
      }
      await txn.update(
          'credit_purchases',
          {
            'title': name,
            'purchase_amount': purchaseAmount,
            'category_account_id': categoryAccountId,
            'installment_count': installmentCount,
            'period': period,
            'period_interval': periodInterval,
            'first_due_date': firstDueDate.toIso8601String(),
            'purchased_at': purchasedAt.toIso8601String(),
            'platform_id': platformId,
            'status': 'active',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id=?',
          whereArgs: [purchaseId]);
    });
  }

  Future<void> deleteCreditPurchase(int purchaseId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('credit_purchases',
          where: 'id=?', whereArgs: [purchaseId], limit: 1);
      if (rows.isEmpty) throw StateError('خرید اعتباری پیدا نشد');
      final payments = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM credit_purchase_payments WHERE purchase_id=?',
              [purchaseId])) ??
          0;
      if (payments > 0) {
        throw StateError(
            'این خرید سابقه پرداخت دارد و برای حفظ اسناد حسابداری قابل حذف نیست');
      }
      final txId = rows.first['transaction_id'] as int;
      await txn
          .delete('credit_purchases', where: 'id=?', whereArgs: [purchaseId]);
      await txn.delete('journal_entries',
          where: 'transaction_id=?', whereArgs: [txId]);
      await txn
          .delete('journal_transactions', where: 'id=?', whereArgs: [txId]);
    });
  }

  Future<Map<String, Object?>> getCreditPurchaseSummary() async {
    final db = await database;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueSoonEnd = today.add(const Duration(days: 8));
    final todayKey = today.toIso8601String().substring(0, 10);
    final dueSoonEndKey = dueSoonEnd.toIso8601String().substring(0, 10);
    final rows = await db.rawQuery('''
      SELECT COALESCE(SUM(i.amount-i.paid_amount),0) AS remaining_amount,
        COALESCE(SUM(i.paid_amount),0) AS paid_amount,
        COALESCE(SUM(CASE WHEN i.paid_amount<i.amount AND i.due_date<? THEN 1 ELSE 0 END),0) AS overdue_count,
        COALESCE(SUM(CASE WHEN i.paid_amount<i.amount AND i.due_date>=? AND i.due_date<? THEN 1 ELSE 0 END),0) AS due_soon_count
      FROM credit_purchase_installments i
      JOIN credit_purchases c ON c.id=i.purchase_id
      WHERE c.status!='cancelled'
    ''', [todayKey, todayKey, dueSoonEndKey]);
    return rows.isEmpty ? <String, Object?>{} : rows.first;
  }

  Future<List<Map<String, Object?>>> getBudgetAccounts(String type) async {
    if (type != 'expense' && type != 'income') {
      throw ArgumentError('نوع بودجه نامعتبر است');
    }
    final db = await database;
    return db.rawQuery('''
      SELECT a.id, a.name, a.parent_id,
        CASE WHEN a.parent_id IS NULL THEN 0 WHEN p.parent_id IS NULL THEN 1 ELSE 2 END AS level
      FROM accounts a LEFT JOIN accounts p ON p.id = a.parent_id
      WHERE a.type = ? ORDER BY level, COALESCE(a.parent_id, a.id), a.id
    ''', [type]);
  }

  DateTime _budgetMonthStart(String key) {
    final parts = key.split('-');
    return Jalali(int.parse(parts[0]), int.parse(parts[1]), 1).toDateTime();
  }

  DateTime _budgetNextMonthStart(String key) {
    final parts = key.split('-');
    var year = int.parse(parts[0]), month = int.parse(parts[1]) + 1;
    if (month > 12) {
      month = 1;
      year++;
    }
    return Jalali(year, month, 1).toDateTime();
  }

  Future<List<Map<String, Object?>>> getMonthlyBudgets(String monthKey) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT b.id, b.month_key, b.account_id, b.amount, b.created_at, b.updated_at,
        a.name AS account_name, a.type AS account_type, a.parent_id
      FROM budgets b JOIN accounts a ON a.id = b.account_id
      WHERE b.month_key = ? ORDER BY a.type, a.parent_id, a.id
    ''', [monthKey]);
    final start = _budgetMonthStart(monthKey).toIso8601String();
    final end = _budgetNextMonthStart(monthKey).toIso8601String();
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      final actual = await db.rawQuery('''
        WITH RECURSIVE descendants(id) AS (
          SELECT id FROM accounts WHERE id = ?
          UNION ALL SELECT a.id FROM accounts a JOIN descendants d ON a.parent_id = d.id
        )
        SELECT COALESCE(SUM(CASE WHEN ? = 'expense' THEN e.debit-e.credit ELSE e.credit-e.debit END),0) AS actual
        FROM descendants d JOIN journal_entries e ON e.account_id=d.id
        JOIN journal_transactions t ON t.id=e.transaction_id
        WHERE t.created_at >= ? AND t.created_at < ?
      ''', [row['account_id'], row['account_type'], start, end]);
      result.add(
          {...row, 'actual': (actual.first['actual'] as num?)?.toInt() ?? 0});
    }
    return result;
  }

  Future<void> saveMonthlyBudget(
      {required String monthKey,
      required int accountId,
      required int amount,
      String? note}) async {
    if (amount <= 0) throw ArgumentError('مبلغ بودجه باید بیشتر از صفر باشد');
    final db = await database;
    await db.transaction((txn) async {
      final account = await txn.query('accounts',
          where: "id=? AND type IN ('expense','income')",
          whereArgs: [accountId],
          limit: 1);
      if (account.isEmpty) throw StateError('سرفصل انتخاب‌شده معتبر نیست');
      final overlap = Sqflite.firstIntValue(await txn.rawQuery('''
        WITH RECURSIVE descendants(id) AS (
          SELECT id FROM accounts WHERE id = ?
          UNION ALL SELECT a.id FROM accounts a JOIN descendants d ON a.parent_id = d.id
        ), ancestors(id) AS (
          SELECT parent_id FROM accounts WHERE id = ?
          UNION ALL SELECT a.parent_id FROM accounts a JOIN ancestors p ON a.id = p.id WHERE a.parent_id IS NOT NULL
        )
        SELECT COUNT(*) FROM budgets b
        WHERE b.month_key = ? AND b.account_id != ?
          AND b.account_id IN (SELECT id FROM descendants UNION SELECT id FROM ancestors WHERE id IS NOT NULL)
      ''', [accountId, accountId, monthKey, accountId])) ?? 0;
      if (overlap > 0) {
        throw StateError(
            'برای جلوگیری از دوباره‌شماری، بودجه سرفصل والد و زیرمجموعه آن را هم‌زمان ثبت نکنید');
      }
      final rows = await txn.query('budgets',
          where: 'month_key=? AND account_id=?',
          whereArgs: [monthKey, accountId],
          limit: 1);
      final now = DateTime.now().toIso8601String();
      if (rows.isEmpty) {
        await txn.insert('budgets', {
          'month_key': monthKey,
          'account_id': accountId,
          'amount': amount,
          'created_at': now,
          'updated_at': now
        });
      } else {
        await txn.update('budgets', {'amount': amount, 'updated_at': now},
            where: 'id=?', whereArgs: [rows.first['id']]);
      }
      await txn.insert('budget_history', {
        'month_key': monthKey,
        'account_id': accountId,
        'action': rows.isEmpty ? 'create' : 'update',
        'amount': amount,
        'old_amount': rows.isEmpty ? null : rows.first['amount'],
        'new_amount': amount,
        'note': note,
        'created_at': now,
      });
    });
  }

  Future<void> deleteMonthlyBudget(int budgetId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('budgets',
          where: 'id=?', whereArgs: [budgetId], limit: 1);
      if (rows.isEmpty) return;
      final row = rows.first, now = DateTime.now().toIso8601String();
      await txn.insert('budget_history', {
        'month_key': row['month_key'],
        'account_id': row['account_id'],
        'action': 'delete',
        'amount': row['amount'],
        'old_amount': row['amount'],
        'new_amount': 0,
        'created_at': now
      });
      await txn.delete('budgets', where: 'id=?', whereArgs: [budgetId]);
    });
  }

  Future<void> transferMonthlyBudget(
      {required String monthKey,
      required int fromAccountId,
      required int toAccountId,
      required int amount}) async {
    if (fromAccountId == toAccountId || amount <= 0) {
      throw ArgumentError('مبدأ، مقصد و مبلغ انتقال را بررسی کنید');
    }
    final db = await database;
    await db.transaction((txn) async {
      final sourceRows = await txn.query('budgets',
          where: 'month_key=? AND account_id=?',
          whereArgs: [monthKey, fromAccountId],
          limit: 1);
      if (sourceRows.isEmpty) {
        throw StateError('برای سرفصل مبدأ بودجه‌ای ثبت نشده است');
      }
      final source = sourceRows.first, sourceAmount = source['amount'] as int;
      if (amount > sourceAmount) {
        throw StateError('مبلغ انتقال از بودجه مبدأ بیشتر است');
      }
      final accounts = await txn.query('accounts',
          where: 'id IN (?,?)', whereArgs: [fromAccountId, toAccountId]);
      if (accounts.length != 2 || accounts[0]['type'] != accounts[1]['type']) {
        throw StateError('انتقال فقط بین سرفصل‌های هم‌نوع مجاز است');
      }
      final hierarchyOverlap = Sqflite.firstIntValue(await txn.rawQuery('''
        WITH RECURSIVE descendants(id) AS (
          SELECT id FROM accounts WHERE id = ?
          UNION ALL SELECT a.id FROM accounts a JOIN descendants d ON a.parent_id = d.id
        ), ancestors(id) AS (
          SELECT parent_id FROM accounts WHERE id = ?
          UNION ALL SELECT a.parent_id FROM accounts a JOIN ancestors p ON a.id = p.id WHERE a.parent_id IS NOT NULL
        )
        SELECT COUNT(*) FROM (
          SELECT id FROM descendants UNION SELECT id FROM ancestors WHERE id IS NOT NULL
        ) WHERE id = ?
      ''', [fromAccountId, fromAccountId, toAccountId])) ?? 0;
      if (hierarchyOverlap > 0) {
        throw StateError('انتقال بین سرفصل والد و زیرمجموعه مجاز نیست');
      }
      final targets = await txn.query('budgets',
          where: 'month_key=? AND account_id=?',
          whereArgs: [monthKey, toAccountId],
          limit: 1);
      final targetOld = targets.isEmpty ? 0 : targets.first['amount'] as int;
      final sourceNew = sourceAmount - amount,
          now = DateTime.now().toIso8601String();
      if (sourceNew == 0) {
        await txn.delete('budgets', where: 'id=?', whereArgs: [source['id']]);
      } else {
        await txn.update('budgets', {'amount': sourceNew, 'updated_at': now},
            where: 'id=?', whereArgs: [source['id']]);
      }
      if (targets.isEmpty) {
        await txn.insert('budgets', {
          'month_key': monthKey,
          'account_id': toAccountId,
          'amount': targetOld + amount,
          'created_at': now,
          'updated_at': now
        });
      } else {
        await txn.update(
            'budgets', {'amount': targetOld + amount, 'updated_at': now},
            where: 'id=?', whereArgs: [targets.first['id']]);
      }
      await txn.insert('budget_history', {
        'month_key': monthKey,
        'account_id': fromAccountId,
        'action': 'transfer_out',
        'amount': amount,
        'old_amount': sourceAmount,
        'new_amount': sourceNew,
        'created_at': now
      });
      await txn.insert('budget_history', {
        'month_key': monthKey,
        'account_id': toAccountId,
        'action': 'transfer_in',
        'amount': amount,
        'old_amount': targetOld,
        'new_amount': targetOld + amount,
        'created_at': now
      });
    });
  }

  Future<List<Map<String, Object?>>> getBudgetHistory(String monthKey) async {
    final db = await database;
    return db.rawQuery(
        '''SELECT h.*, a.name AS account_name FROM budget_history h
      LEFT JOIN accounts a ON a.id=h.account_id WHERE h.month_key=? ORDER BY h.id DESC''',
        [monthKey]);
  }

  Future<int> createFinancialGoal({
    required String title,
    required int targetAmount,
    DateTime? targetDate,
    int? accountId,
    int manualProgress = 0,
    String? note,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty ||
        targetAmount <= 0 ||
        manualProgress != 0 ||
        accountId == null) {
      throw ArgumentError(
          'عنوان، مبلغ هدف و حساب اختصاصی الزامی است؛ پیشرفت دستی پشتیبانی نمی‌شود');
    }
    final db = await database;
    final duplicate = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM financial_goals WHERE account_id=?',
          [accountId],
        )) ??
        0;
    if (duplicate > 0) {
      throw ArgumentError('این حساب قبلاً به یک هدف مالی متصل شده است');
    }
    final rows = await db.rawQuery("""
      SELECT a.id FROM accounts a
      WHERE a.id=? AND a.type='asset' AND a.parent_id IS NOT NULL
        AND a.account_kind IN ('bank','cash','wallet','other')
        AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id=a.id)
    """, [accountId]);
    if (rows.isEmpty) {
      throw ArgumentError(
          'حساب هدف باید یک حساب بانکی، صندوق یا کیف پول نهایی باشد');
    }
    final now = DateTime.now().toIso8601String();
    return db.insert('financial_goals', {
      'title': cleanTitle,
      'target_amount': targetAmount,
      'target_date': targetDate?.toIso8601String(),
      'account_id': accountId,
      'manual_progress': manualProgress,
      'status': 'active',
      'note': note?.trim().isEmpty == true ? null : note?.trim(),
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> updateFinancialGoal({
    required int goalId,
    required String title,
    required int targetAmount,
    DateTime? targetDate,
    int? accountId,
    int manualProgress = 0,
    String? note,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty ||
        targetAmount <= 0 ||
        manualProgress != 0 ||
        accountId == null) {
      throw ArgumentError(
          'عنوان، مبلغ هدف و حساب اختصاصی الزامی است؛ پیشرفت دستی پشتیبانی نمی‌شود');
    }
    final db = await database;
    final oldGoal = await db.query('financial_goals',
        where: 'id=?', whereArgs: [goalId], limit: 1);
    if (oldGoal.isEmpty) throw StateError('هدف مالی پیدا نشد');
    final oldAccountId = oldGoal.first['account_id'] as int?;
    if (oldAccountId != accountId && oldAccountId != null) {
      final oldBalance = Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COALESCE(a.opening_balance,0)+COALESCE((SELECT SUM(e.debit-e.credit) FROM journal_entries e WHERE e.account_id=a.id),0) FROM accounts a WHERE a.id=?',
            [oldAccountId],
          )) ??
          0;
      if (oldBalance != 0) {
        throw StateError(
            'ابتدا موجودی حساب قبلی هدف را به حساب دیگری منتقل کنید');
      }
      final oldEntries = Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM journal_entries WHERE account_id=?',
            [oldAccountId],
          )) ??
          0;
      if (oldEntries > 0) {
        throw StateError(
            'پس از ثبت سابقه مالی، حساب اختصاصی هدف قابل تعویض نیست؛ برای حساب جدید هدف جداگانه بسازید');
      }
    }
    final duplicate = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM financial_goals WHERE account_id=? AND id!=?',
          [accountId, goalId],
        )) ??
        0;
    if (duplicate > 0) {
      throw ArgumentError('این حساب قبلاً به یک هدف مالی متصل شده است');
    }
    final rows = await db.rawQuery("""
      SELECT a.id FROM accounts a
      WHERE a.id=? AND a.type='asset' AND a.parent_id IS NOT NULL
        AND a.account_kind IN ('bank','cash','wallet','other')
        AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id=a.id)
    """, [accountId]);
    if (rows.isEmpty) {
      throw ArgumentError(
          'حساب هدف باید یک حساب بانکی، صندوق یا کیف پول نهایی باشد');
    }
    final changed = await db.update(
        'financial_goals',
        {
          'title': cleanTitle,
          'target_amount': targetAmount,
          'target_date': targetDate?.toIso8601String(),
          'account_id': accountId,
          'manual_progress': manualProgress,
          'note': note?.trim().isEmpty == true ? null : note?.trim(),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id=?',
        whereArgs: [goalId]);
    if (changed == 0) throw StateError('هدف مالی پیدا نشد');
  }

  Future<void> setFinancialGoalStatus(int goalId, String status) async {
    if (!{'active', 'paused', 'completed'}.contains(status)) {
      throw ArgumentError('وضعیت هدف نامعتبر است');
    }
    final db = await database;
    final changed = await db.update(
        'financial_goals',
        {
          'status': status,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id=?',
        whereArgs: [goalId]);
    if (changed == 0) throw StateError('هدف مالی پیدا نشد');
  }

  Future<void> deleteFinancialGoal(int goalId) async {
    final db = await database;
    final rows = await db.query('financial_goals',
        where: 'id=?', whereArgs: [goalId], limit: 1);
    if (rows.isEmpty) return;
    final accountId = rows.first['account_id'] as int?;
    if (accountId != null) {
      final balance = Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COALESCE(a.opening_balance,0)+COALESCE((SELECT SUM(e.debit-e.credit) FROM journal_entries e WHERE e.account_id=a.id),0) FROM accounts a WHERE a.id=?',
            [accountId],
          )) ??
          0;
      if (balance != 0) {
        throw StateError(
            'برای حذف هدف، ابتدا موجودی حساب اختصاصی آن را منتقل کنید');
      }
    }
    await db.delete('financial_goals', where: 'id=?', whereArgs: [goalId]);
  }

  Future<List<Map<String, Object?>>> getFinancialGoals(
      {bool includeInactive = true}) async {
    final db = await database;
    return db.rawQuery("""
      SELECT g.*, a.name AS account_name, g.manual_progress AS legacy_progress,
        CASE WHEN g.account_id IS NULL THEN 0
          ELSE MAX(0, COALESCE(a.opening_balance,0) + COALESCE((
            SELECT SUM(e.debit-e.credit) FROM journal_entries e WHERE e.account_id=a.id
          ),0)) END AS current_progress
      FROM financial_goals g
      LEFT JOIN accounts a ON a.id=g.account_id
      WHERE (?=1 OR g.status='active')
      ORDER BY CASE g.status WHEN 'active' THEN 0 WHEN 'paused' THEN 1 ELSE 2 END,
        CASE WHEN g.target_date IS NULL THEN 1 ELSE 0 END, g.target_date, g.id DESC
    """, [includeInactive ? 1 : 0]);
  }

  Future<List<Map<String, Object?>>> getFinancialCalendarEvents({
    required DateTime startDate,
    required DateTime endDate,
    bool includeOverdue = false,
  }) async {
    if (endDate.isBefore(startDate)) {
      throw ArgumentError('بازه تقویم معتبر نیست');
    }
    final db = await database;
    final from = DateTime(startDate.year, startDate.month, startDate.day)
        .toIso8601String();
    final to = DateTime(endDate.year, endDate.month, endDate.day)
        .add(const Duration(days: 1))
        .toIso8601String();
    final events = <Map<String, Object?>>[];
    final transactions = await db.rawQuery("""
      SELECT id AS source_id, created_at AS event_date, title,
        amount+fee AS amount, fee, kind AS direction, transaction_type,
        'transaction' AS event_type, 'انجام‌شده' AS event_status
      FROM journal_transactions
      WHERE created_at>=? AND created_at<?
      ORDER BY created_at
    """, [from, to]);
    events.addAll(transactions);
    final loans = await db.rawQuery("""
      SELECT i.id AS source_id, i.due_date AS event_date,
        'قسط وام ' || l.title || ' - قسط ' || i.installment_no AS title,
        (i.principal_due-i.paid_principal+i.interest_due-i.paid_interest) AS amount,
        'payable' AS direction, 'loan_installment' AS event_type,
        CASE WHEN date(i.due_date)<date('now','localtime') THEN 'معوق' ELSE 'سررسید' END AS event_status
      FROM loan_installments i JOIN loans l ON l.id=i.loan_id
      WHERE l.status='active' AND i.status!='paid'
        AND i.due_date<? AND (?=1 OR i.due_date>=?)
      ORDER BY i.due_date
    """, [to, includeOverdue ? 1 : 0, from]);
    events.addAll(loans);
    final credit = await db.rawQuery("""
      SELECT i.id AS source_id, i.due_date AS event_date,
        'قسط خرید ' || c.title || ' - ' || p.name AS title,
        (i.amount-i.paid_amount) AS amount,
        'payable' AS direction, 'credit_installment' AS event_type,
        CASE WHEN date(i.due_date)<date('now','localtime') THEN 'معوق' ELSE 'سررسید' END AS event_status
      FROM credit_purchase_installments i
      JOIN credit_purchases c ON c.id=i.purchase_id
      JOIN credit_platforms p ON p.id=c.platform_id
      WHERE c.status NOT IN ('cancelled','settled') AND i.paid_amount<i.amount
        AND i.due_date<? AND (?=1 OR i.due_date>=?)
      ORDER BY i.due_date
    """, [to, includeOverdue ? 1 : 0, from]);
    events.addAll(credit);
    final counterparties = await db.rawQuery("""
      SELECT i.id AS source_id, i.due_date AS event_date,
        i.title || ' - ' || p.full_name AS title,
        i.remaining_amount AS amount, i.direction,
        'counterparty' AS event_type,
        CASE WHEN date(i.due_date)<date('now','localtime') THEN 'معوق' ELSE 'سررسید' END AS event_status
      FROM counterparty_items i JOIN people p ON p.id=i.person_id
      WHERE i.status!='settled' AND i.due_date IS NOT NULL
        AND i.due_date<? AND (?=1 OR i.due_date>=?)
      ORDER BY i.due_date
    """, [to, includeOverdue ? 1 : 0, from]);
    events.addAll(counterparties);
    if (includeOverdue) {
      final startBoundary =
          DateTime(startDate.year, startDate.month, startDate.day);
      for (var index = 0; index < events.length; index++) {
        // sqflite may return immutable QueryRow instances; normalize before editing.
        final event = Map<String, Object?>.from(events[index]);
        final eventDate =
            DateTime.tryParse(event['event_date'] as String? ?? '');
        if (eventDate != null && eventDate.isBefore(startBoundary)) {
          event['event_date'] = from;
        }
        events[index] = event;
      }
    }
    events.sort((a, b) =>
        (a['event_date'] as String).compareTo(b['event_date'] as String));
    return events;
  }

  Future<int> createPlannedFinancialEvent({
    required String title,
    required int amount,
    required String direction,
    required DateTime eventDate,
    String recurrence = 'none',
    bool reminderEnabled = true,
    int reminderDaysBefore = 1,
    String? note,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty ||
        amount <= 0 ||
        !{'income', 'expense'}.contains(direction) ||
        !{'none', 'weekly', 'monthly', 'yearly'}.contains(recurrence) ||
        reminderDaysBefore < 0 ||
        reminderDaysBefore > 365) {
      throw ArgumentError('اطلاعات رویداد مالی معتبر نیست');
    }
    final now = DateTime.now().toIso8601String();
    return (await database).insert('planned_financial_events', {
      'title': cleanTitle,
      'amount': amount,
      'direction': direction,
      'event_date': DateTime(eventDate.year, eventDate.month, eventDate.day)
          .toIso8601String(),
      'recurrence': recurrence,
      'reminder_enabled': reminderEnabled ? 1 : 0,
      'reminder_days_before': reminderDaysBefore,
      'status': 'planned',
      'note': note?.trim().isEmpty == true ? null : note?.trim(),
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> updatePlannedFinancialEvent({
    required int id,
    required String title,
    required int amount,
    required String direction,
    required DateTime eventDate,
    required String recurrence,
    required bool reminderEnabled,
    required int reminderDaysBefore,
    String? note,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty ||
        amount <= 0 ||
        !{'income', 'expense'}.contains(direction) ||
        !{'none', 'weekly', 'monthly', 'yearly'}.contains(recurrence) ||
        reminderDaysBefore < 0 ||
        reminderDaysBefore > 365) {
      throw ArgumentError('اطلاعات رویداد مالی معتبر نیست');
    }
    final changed = await (await database).update(
        'planned_financial_events',
        {
          'title': cleanTitle,
          'amount': amount,
          'direction': direction,
          'event_date': DateTime(eventDate.year, eventDate.month, eventDate.day)
              .toIso8601String(),
          'recurrence': recurrence,
          'reminder_enabled': reminderEnabled ? 1 : 0,
          'reminder_days_before': reminderDaysBefore,
          'note': note?.trim().isEmpty == true ? null : note?.trim(),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id=? AND status != ?',
        whereArgs: [id, 'cancelled']);
    if (changed == 0) throw StateError('رویداد مالی پیدا نشد');
  }

  Future<void> setPlannedFinancialEventStatus(int id, String status) async {
    if (!{'planned', 'completed', 'cancelled'}.contains(status)) {
      throw ArgumentError('وضعیت رویداد معتبر نیست');
    }
    final changed = await (await database).update(
        'planned_financial_events',
        {
          'status': status,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id=?',
        whereArgs: [id]);
    if (changed == 0) throw StateError('رویداد مالی پیدا نشد');
  }

  Future<void> deletePlannedFinancialEvent(int id) async {
    await (await database)
        .delete('planned_financial_events', where: 'id=?', whereArgs: [id]);
  }

  Future<void> setPlannedFinancialEventOccurrenceStatus({
    required int eventId,
    required DateTime occurrenceDate,
    required String status,
  }) async {
    if (!{'completed', 'skipped'}.contains(status)) {
      throw ArgumentError('وضعیت نوبت رویداد معتبر نیست');
    }
    final db = await database;
    final date =
        DateTime(occurrenceDate.year, occurrenceDate.month, occurrenceDate.day)
            .toIso8601String();
    final exists = await db.query('planned_financial_events',
        where: 'id=? AND status=?', whereArgs: [eventId, 'planned'], limit: 1);
    if (exists.isEmpty) throw StateError('برنامه مالی فعال پیدا نشد');
    await db.insert(
        'planned_event_occurrences',
        {
          'event_id': eventId,
          'occurrence_date': date,
          'status': status,
          'updated_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  DateTime _recurrenceDate(DateTime base, int occurrence, String recurrence) {
    if (recurrence == 'weekly') return base.add(Duration(days: occurrence * 7));
    if (recurrence == 'yearly') {
      final year = base.year + occurrence;
      final day =
          base.day.clamp(1, DateTime(year, base.month + 1, 0).day).toInt();
      return DateTime(year, base.month, day);
    }
    if (recurrence == 'monthly') {
      final index = base.year * 12 + base.month - 1 + occurrence;
      final year = index ~/ 12, month = index % 12 + 1;
      final day = base.day.clamp(1, DateTime(year, month + 1, 0).day).toInt();
      return DateTime(year, month, day);
    }
    return base;
  }

  Future<List<Map<String, Object?>>> getPlannedFinancialEvents({
    DateTime? startDate,
    DateTime? endDate,
    bool includeInactive = false,
  }) async {
    final db = await database;
    final rows = await db.query('planned_financial_events',
        where: includeInactive ? null : 'status=?',
        whereArgs: includeInactive ? null : ['planned'],
        orderBy: 'event_date,id');
    final occurrenceRows = await db.query('planned_event_occurrences');
    final occurrenceStatuses = <String, String>{
      for (final item in occurrenceRows)
        '${item['event_id']}:${(item['occurrence_date'] as String).substring(0, 10)}':
            item['status'] as String,
    };
    final start = startDate == null
        ? null
        : DateTime(startDate.year, startDate.month, startDate.day);
    final end = endDate == null
        ? null
        : DateTime(endDate.year, endDate.month, endDate.day);
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      final base = DateTime.tryParse(row['event_date'] as String? ?? '');
      if (base == null) continue;
      final recurrence = row['recurrence'] as String? ?? 'none';
      if (recurrence == 'none') {
        if ((start == null || !base.isBefore(start)) &&
            (end == null || !base.isAfter(end))) {
          result.add({
            ...row,
            'occurrence_date': base.toIso8601String(),
            'occurrence_key':
                '${row['id']}:${base.toIso8601String().substring(0, 10)}',
            'occurrence_status': occurrenceStatuses[
                    '${row['id']}:${base.toIso8601String().substring(0, 10)}'] ??
                row['status']
          });
        }
        continue;
      }
      var occurrence = 0;
      var date = base;
      if (start != null && date.isBefore(start)) {
        if (recurrence == 'weekly') {
          occurrence = start.difference(base).inDays ~/ 7;
        }
        if (recurrence == 'monthly') {
          occurrence =
              ((start.year - base.year) * 12 + start.month - base.month)
                  .clamp(0, 100000)
                  .toInt();
        }
        if (recurrence == 'yearly') {
          occurrence = (start.year - base.year).clamp(0, 100000).toInt();
        }
        date = _recurrenceDate(base, occurrence, recurrence);
        while (date.isBefore(start)) {
          occurrence++;
          date = _recurrenceDate(base, occurrence, recurrence);
        }
      }
      var guard = 0;
      while ((end == null || !date.isAfter(end)) && guard++ < 5000) {
        result.add({
          ...row,
          'occurrence_date': date.toIso8601String(),
          'occurrence_key':
              '${row['id']}:${date.toIso8601String().substring(0, 10)}',
          'occurrence_status': occurrenceStatuses[
                  '${row['id']}:${date.toIso8601String().substring(0, 10)}'] ??
              row['status']
        });
        if (recurrence == 'weekly') {
          occurrence++;
        } else if (recurrence == 'monthly') {
          occurrence++;
        } else {
          occurrence++;
        }
        date = _recurrenceDate(base, occurrence, recurrence);
        if (start != null && date.isBefore(start)) continue;
      }
    }
    result.sort((a, b) => (a['occurrence_date'] as String)
        .compareTo(b['occurrence_date'] as String));
    return result;
  }

  Future<int> addFinancialGoalContribution({
    required int goalId,
    required int amount,
    DateTime? contributionDate,
    String? note,
  }) async {
    if (amount <= 0) throw ArgumentError('مبلغ واریز باید بیشتر از صفر باشد');
    final db = await database;
    final goal = await db.query('financial_goals',
        where: 'id=?', whereArgs: [goalId], limit: 1);
    if (goal.isEmpty) throw StateError('هدف مالی پیدا نشد');
    final date = contributionDate ?? DateTime.now();
    return db.insert('financial_goal_contributions', {
      'goal_id': goalId,
      'amount': amount,
      'contribution_date':
          DateTime(date.year, date.month, date.day).toIso8601String(),
      'note': note?.trim().isEmpty == true ? null : note?.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> getFinancialGoalContributions(
      int goalId) async {
    return (await database).rawQuery("""
      SELECT c.*, s.name AS source_account_name, d.name AS counter_account_name,
        t.title AS transaction_title
      FROM financial_goal_contributions c
      LEFT JOIN accounts s ON s.id=c.source_account_id
      LEFT JOIN accounts d ON d.id=c.counter_account_id
      LEFT JOIN journal_transactions t ON t.id=c.transaction_id
      WHERE c.goal_id=?
      ORDER BY c.contribution_date DESC,c.id DESC
    """, [goalId]);
  }

  Future<void> deleteFinancialGoalContribution(int contributionId) async {
    final db = await database;
    final rows = await db.query('financial_goal_contributions',
        where: 'id=?', whereArgs: [contributionId], limit: 1);
    if (rows.isEmpty) return;
    if (rows.first['transaction_id'] != null) {
      throw StateError(
          'این سابقه به انتقال واقعی متصل است؛ برای اصلاح، خود تراکنش انتقال را ویرایش یا حذف کنید');
    }
    await db.delete('financial_goal_contributions',
        where: 'id=?', whereArgs: [contributionId]);
  }

  Future<Map<String, Object?>> getFinancialCashflowForecast({
    int days = 30,
    DateTime? fromDate,
  }) async {
    if (days < 1 || days > 365) {
      throw ArgumentError('بازه پیش‌بینی باید بین ۱ تا ۳۶۵ روز باشد');
    }
    final from = fromDate ?? DateTime.now();
    final start = DateTime(from.year, from.month, from.day);
    final end = start.add(Duration(days: days - 1));
    final accounts = await getTransactionAccounts('asset');
    final cashAccounts = accounts
        .where((a) =>
            (a['child_count'] as num?)?.toInt() == 0 &&
            a['account_kind'] != null)
        .toList();
    final opening = cashAccounts.fold<int>(
        0, (sum, a) => sum + ((a['balance'] as num?)?.toInt() ?? 0));
    final events = await getFinancialCalendarEvents(
      startDate: start,
      endDate: end,
      includeOverdue: true,
    );
    final planned =
        await getPlannedFinancialEvents(startDate: start, endDate: end);
    final combined = <Map<String, Object?>>[
      ...events.where((e) => e['event_status'] != 'انجام‌شده'),
      ...planned
          .where((e) => e['occurrence_status'] == 'planned')
          .map((e) => <String, Object?>{
                'event_date': e['occurrence_date'],
                'title': e['title'],
                'amount': e['amount'],
                'direction': e['direction'],
                'event_type': 'planned',
                'event_status': 'برنامه‌ریزی‌شده',
              }),
    ];
    combined.sort((a, b) =>
        (a['event_date'] as String).compareTo(b['event_date'] as String));
    var balance = opening;
    final daily = <Map<String, Object?>>[];
    for (var i = 0; i < days; i++) {
      final date = start.add(Duration(days: i));
      var inflow = 0, outflow = 0;
      for (final event in combined) {
        final d = DateTime.tryParse(event['event_date'] as String? ?? '');
        if (d == null ||
            d.year != date.year ||
            d.month != date.month ||
            d.day != date.day) {
          continue;
        }
        final amount = (event['amount'] as num?)?.toInt() ?? 0;
        final direction = event['direction'] as String? ?? '';
        if (direction == 'income' || direction == 'receivable') {
          inflow += amount;
        } else {
          outflow += amount;
        }
      }
      balance += inflow - outflow;
      daily.add({
        'date': date.toIso8601String(),
        'inflow': inflow,
        'outflow': outflow,
        'net_change': inflow - outflow,
        'projected_balance': balance
      });
    }
    return {
      'opening_balance': opening,
      'ending_balance': balance,
      'minimum_balance': daily.fold<int>(opening,
          (m, d) => min(m, (d['projected_balance'] as num).toInt()).toInt()),
      'days': days,
      'daily': daily,
      'events': combined
    };
  }
}
