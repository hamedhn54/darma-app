import 'package:sqflite/sqflite.dart';
import '../data/darma_database.dart';

/// Read-only accounting queries built directly from the double-entry journal.
class AccountingLedgerService {
  AccountingLedgerService({DarmaDatabase? database})
      : _database = database ?? DarmaDatabase.instance;
  static final AccountingLedgerService instance = AccountingLedgerService();

  final DarmaDatabase _database;
  Future<Database> get _db => _database.database;

  String _date(DateTime value) =>
      DateTime(value.year, value.month, value.day).toIso8601String();

  Future<List<Map<String, Object?>>> getJournal({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await _db;
    return db.rawQuery('''
      SELECT t.id AS transaction_id, t.title, t.kind, t.transaction_type,
        t.amount, t.fee, t.note, t.created_at, t.recorded_at,
        e.id AS entry_id, e.debit, e.credit, e.person_id,
        a.id AS account_id, a.name AS account_name, a.type AS account_type,
        p.full_name AS person_name
      FROM journal_transactions t
      JOIN journal_entries e ON e.transaction_id = t.id
      JOIN accounts a ON a.id = e.account_id
      LEFT JOIN people p ON p.id = COALESCE(e.person_id, a.person_id)
      WHERE t.created_at >= ? AND t.created_at < ?
      ORDER BY datetime(t.created_at), t.id, e.id
    ''', [_date(startDate), _date(endDate)]);
  }

  Future<List<Map<String, Object?>>> getLedgerAccounts() async {
    final db = await _db;
    return db.rawQuery('''
      SELECT id, name, type, parent_id, opening_balance
      FROM accounts
      WHERE parent_id IS NOT NULL
        AND person_id IS NULL
        AND NOT EXISTS (
          SELECT 1 FROM accounts child WHERE child.parent_id = accounts.id
        )
      ORDER BY type, name COLLATE NOCASE
    ''');
  }

  Future<List<Map<String, Object?>>> getPeople() async {
    final db = await _db;
    return db.query('people',
        columns: ['id', 'full_name', 'phone'],
        where: 'is_active = 1',
        orderBy: 'full_name COLLATE NOCASE');
  }

  Future<Map<String, Object?>> getGeneralLedger({
    required int accountId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await _db;
    final accountRows = await db.query('accounts',
        where: 'id = ?', whereArgs: [accountId], limit: 1);
    if (accountRows.isEmpty) throw StateError('حساب انتخاب‌شده پیدا نشد');
    final account = accountRows.single;
    final debitNormal = account['type'] == 'asset' || account['type'] == 'expense';
    final openingRows = await db.rawQuery('''
      SELECT COALESCE(SUM(e.debit), 0) AS debit,
        COALESCE(SUM(e.credit), 0) AS credit
      FROM journal_entries e
      JOIN journal_transactions t ON t.id = e.transaction_id
      WHERE e.account_id = ? AND t.created_at < ?
    ''', [accountId, _date(startDate)]);
    final openingDebit = (openingRows.first['debit'] as num).toInt();
    final openingCredit = (openingRows.first['credit'] as num).toInt();
    final base = (account['opening_balance'] as num? ?? 0).toInt() +
        (debitNormal ? openingDebit - openingCredit : openingCredit - openingDebit);
    final rows = await db.rawQuery('''
      SELECT e.id AS entry_id, t.id AS transaction_id, t.title,
        t.kind, t.transaction_type, t.note, t.created_at,
        e.debit, e.credit, e.person_id, p.full_name AS person_name
      FROM journal_entries e
      JOIN journal_transactions t ON t.id = e.transaction_id
      LEFT JOIN people p ON p.id = e.person_id
      WHERE e.account_id = ? AND t.created_at >= ? AND t.created_at < ?
      ORDER BY datetime(t.created_at), t.id, e.id
    ''', [accountId, _date(startDate), _date(endDate)]);
    var balance = base;
    final movements = <Map<String, Object?>>[];
    for (final row in rows) {
      final debit = (row['debit'] as num).toInt();
      final credit = (row['credit'] as num).toInt();
      balance += debitNormal ? debit - credit : credit - debit;
      movements.add({...row, 'running_balance': balance});
    }
    return {
      'account': account,
      'opening_balance': base,
      'closing_balance': balance,
      'rows': movements,
    };
  }

  Future<Map<String, Object?>> getSubsidiaryLedger({
    required int personId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await _db;
    final people = await db.query('people',
        where: 'id = ?', whereArgs: [personId], limit: 1);
    if (people.isEmpty) throw StateError('شخص انتخاب‌شده پیدا نشد');
    final opening = await db.rawQuery('''
      SELECT COALESCE(SUM(e.debit - e.credit), 0) AS balance
      FROM journal_entries e
      JOIN accounts a ON a.id = e.account_id
      JOIN journal_transactions t ON t.id = e.transaction_id
      WHERE a.person_id = ? AND e.person_id = ? AND t.created_at < ?
    ''', [personId, personId, _date(startDate)]);
    var balance = (opening.first['balance'] as num).toInt();
    final rows = await db.rawQuery('''
      SELECT e.id AS entry_id, t.id AS transaction_id, t.title,
        t.kind, t.transaction_type, t.note, t.created_at,
        e.debit, e.credit, a.id AS account_id, a.name AS account_name,
        a.type AS account_type
      FROM journal_entries e
      JOIN accounts a ON a.id = e.account_id
      JOIN journal_transactions t ON t.id = e.transaction_id
      WHERE a.person_id = ? AND e.person_id = ?
        AND t.created_at >= ? AND t.created_at < ?
      ORDER BY datetime(t.created_at), t.id, e.id
    ''', [personId, personId, _date(startDate), _date(endDate)]);
    final movements = <Map<String, Object?>>[];
    for (final row in rows) {
      final debit = (row['debit'] as num).toInt();
      final credit = (row['credit'] as num).toInt();
      // Person balances are shown as receivable minus payable. Both control
      // account types therefore contribute debit minus credit to the net.
      balance += debit - credit;
      movements.add({...row, 'running_balance': balance});
    }
    return {
      'person': people.single,
      'opening_balance': (opening.first['balance'] as num).toInt(),
      'closing_balance': balance,
      'rows': movements,
    };
  }

  Future<Map<String, Object?>> getTransactionDetail(int transactionId) async {
    final db = await _db;
    final transactions = await db.query('journal_transactions',
        where: 'id = ?', whereArgs: [transactionId], limit: 1);
    if (transactions.isEmpty) throw StateError('تراکنش پیدا نشد');
    final entries = await db.rawQuery('''
      SELECT e.id, e.account_id, a.name AS account_name, a.type AS account_type,
        e.debit, e.credit, e.person_id, p.full_name AS person_name
      FROM journal_entries e
      JOIN accounts a ON a.id = e.account_id
      LEFT JOIN people p ON p.id = COALESCE(e.person_id, a.person_id)
      WHERE e.transaction_id = ?
      ORDER BY e.id
    ''', [transactionId]);
    final debit = entries.fold<int>(0, (s, r) => s + (r['debit'] as num).toInt());
    final credit = entries.fold<int>(0, (s, r) => s + (r['credit'] as num).toInt());
    return {
      'transaction': transactions.single,
      'entries': entries,
      'debit_total': debit,
      'credit_total': credit,
      'is_balanced': debit == credit,
    };
  }
}
