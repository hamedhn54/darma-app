import 'dart:async';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'presentation/widgets/darma_formatters.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'data/darma_database.dart';
import 'presentation/accounts_page.dart';
import 'presentation/bank_reconciliation_page.dart';
import 'presentation/reports_page.dart';
import 'presentation/accounting_ledger_page.dart';
import 'presentation/people_page.dart';
import 'presentation/loans_page.dart';
import 'presentation/credit_purchases_page.dart';
import 'presentation/budgets_page.dart';
import 'presentation/financial_planning_page.dart';
import 'presentation/widgets/amount_calculator.dart';
import 'presentation/widgets/account_purpose_picker.dart';
import 'presentation/widgets/recent_account_picker.dart';
import 'presentation/notification_settings_page.dart';
import 'presentation/backup_restore_page.dart';
import 'presentation/bank_sms_inbox_page.dart';
import 'services/loan_notification_service.dart';
import 'services/backup_restore_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DarmaApp());
}

const _themes = <String, Color>{
  'Executive Dark': Color(0xFFD6B36A),
  'Executive Light': Color(0xFF173B59),
  'Emerald': Color(0xFF42C6A5),
  'Royal Purple': Color(0xFFB69AF5),
  'Graphite': Color(0xFFE0B36B),
};

Color _surfaceForTheme(String name, bool dark) {
  if (!dark) return const Color(0xFFF5F6F8);
  switch (name) {
    case 'Emerald':
      return const Color(0xFF081B18);
    case 'Royal Purple':
      return const Color(0xFF171225);
    case 'Graphite':
      return const Color(0xFF17191E);
    default:
      return const Color(0xFF0A1220);
  }
}

Color _cardForTheme(String name, bool dark) {
  if (!dark) return Colors.white;
  switch (name) {
    case 'Emerald':
      return const Color(0xFF102923);
    case 'Royal Purple':
      return const Color(0xFF211A32);
    case 'Graphite':
      return const Color(0xFF22252C);
    default:
      return const Color(0xFF131F31);
  }
}

class DarmaApp extends StatefulWidget {
  const DarmaApp({super.key});
  @override
  State<DarmaApp> createState() => _DarmaAppState();
}

class _DarmaAppState extends State<DarmaApp> {
  String _theme = 'Executive Dark';
  late Future<void> _databaseReady;

  @override
  void initState() {
    super.initState();
    _databaseReady = _prepareDatabase();
  }

  Future<void> _prepareDatabase() async {
    await DarmaDatabase.instance.database;
    unawaited(Future<void>(() async {
      try {
        await BackupRestoreService.instance.createAutomaticBackupIfDue();
      } catch (_) {
        // Automatic backup failures must not block access to financial data.
      }
    }));
    unawaited(Future<void>(() async {
      try {
        await LoanNotificationService.instance.initialize();
        await LoanNotificationService.instance.syncAllReminders();
      } catch (_) {
        // Reminder failures must not block access to financial data.
      }
    }));
  }

  @override
  Widget build(BuildContext context) {
    final dark = _theme != 'Executive Light';
    final accent = _themes[_theme]!;
    final surface = _surfaceForTheme(_theme, dark);
    final cardSurface = _cardForTheme(_theme, dark);
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: dark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: accent,
      secondary: dark ? const Color(0xFF35B7B0) : const Color(0xFF267D82),
      surface: cardSurface,
      onSurface: dark ? const Color(0xFFF1F4F8) : const Color(0xFF182333),
      outline: dark ? const Color(0xFF344256) : const Color(0xFFDCE2E9),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'دارما',
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        brightness: dark ? Brightness.dark : Brightness.light,
        colorScheme: scheme,
        scaffoldBackgroundColor: surface,
        fontFamily: 'Roboto',
        appBarTheme: AppBarTheme(
          backgroundColor: surface,
          foregroundColor: scheme.onSurface,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            color: scheme.onSurface,
            fontSize: 19,
            fontWeight: FontWeight.w900,
          ),
        ),
        cardTheme: CardThemeData(
          color: cardSurface,
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: scheme.outline.withValues(alpha: .42)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: dark
              ? Colors.white.withValues(alpha: .035)
              : const Color(0xFFF7F8FA),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide(color: scheme.outline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide:
                BorderSide(color: scheme.outline.withValues(alpha: .65)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide(color: accent, width: 1.6),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: cardSurface,
          indicatorColor: accent.withValues(alpha: .18),
          labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
                fontSize: 11,
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w800
                    : FontWeight.w500,
              )),
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: accent,
          foregroundColor: dark ? const Color(0xFF111827) : Colors.white,
          elevation: 5,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        dividerTheme:
            DividerThemeData(color: scheme.outline.withValues(alpha: .55)),
        dialogTheme: DialogThemeData(
          backgroundColor: cardSurface,
          surfaceTintColor: Colors.transparent,
          elevation: 18,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: BorderSide(color: scheme.outline.withValues(alpha: .55)),
          ),
          titleTextStyle: TextStyle(
            color: scheme.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: cardSurface,
          surfaceTintColor: Colors.transparent,
          modalBackgroundColor: cardSurface,
          showDragHandle: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
        ),
      ),
      home: FutureBuilder<void>(
        future: _databaseReady,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const DarmaStartupScreen();
          }
          if (snapshot.hasError) {
            return DarmaStartupError(onRetry: () {
              setState(() => _databaseReady = _prepareDatabase());
            });
          }
          return DarmaHome(
            themeName: _theme,
            onThemeChanged: (v) => setState(() => _theme = v),
          );
        },
      ),
    );
  }
}

class DarmaStartupScreen extends StatefulWidget {
  const DarmaStartupScreen({super.key});

  @override
  State<DarmaStartupScreen> createState() => _DarmaStartupScreenState();
}

class _DarmaStartupScreenState extends State<DarmaStartupScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0A1220),
        body: Center(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => Opacity(
              opacity: .78 + (_controller.value * .22),
              child: Transform.scale(
                scale: .96 + (_controller.value * .04),
                child: child,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 82,
                  height: 82,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(25),
                    gradient: const LinearGradient(
                      colors: [Color(0xFFD6B36A), Color(0xFF35B7B0)],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4435B7B0),
                        blurRadius: 28,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Text(
                    'D',
                    style: TextStyle(
                      color: Color(0xFF101827),
                      fontSize: 48,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'دارما',
                  style: TextStyle(
                    color: Color(0xFFF1F4F8),
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'مدیریت هوشمند مالی',
                  style: TextStyle(color: Color(0xFF9AA8B8), fontSize: 12),
                ),
                const SizedBox(height: 26),
                const SizedBox(
                  width: 92,
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    backgroundColor: Color(0xFF263448),
                    color: Color(0xFFD6B36A),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class DarmaStartupError extends StatelessWidget {
  const DarmaStartupError({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0A1220),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: Color(0xFFD6B36A), size: 42),
                const SizedBox(height: 14),
                const Text(
                  'راه‌اندازی پایگاه داده انجام نشد',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                FilledButton(onPressed: onRetry, child: const Text('تلاش دوباره')),
              ],
            ),
          ),
        ),
      );
}

class DarmaHome extends StatefulWidget {
  const DarmaHome(
      {super.key, required this.themeName, required this.onThemeChanged});
  final String themeName;
  final ValueChanged<String> onThemeChanged;

  @override
  State<DarmaHome> createState() => _DarmaHomeState();
}

class _DarmaHomeState extends State<DarmaHome> {
  int _tab = 0;
  bool _showRecentTenTransactions = false;
  int _balance = 0;
  List<Map<String, Object?>> _cashAccounts = [];
  int? _selectedCashAccountId;
  DateTime? _selectedTransactionDate;
  String? _transactionKindFilter;
  int _transactionMonthOffset = 0;
  List<Map<String, Object?>> _transactions = [];
  Map<String, Object?> _loanSummary = {};
  Map<String, Object?> _creditPurchaseSummary = {};
  Map<String, int> _budgetSummary = {'budget': 0, 'actual': 0};
  int _pendingBankSmsCount = 0;
  final _money = NumberFormat('#,###', 'en_US');

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final db = await DarmaDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT a.id, a.name, a.account_kind, a.bank_name,
        COALESCE(a.opening_balance, 0) +
          COALESCE(SUM(e.debit - e.credit), 0) AS raw_balance
      FROM accounts a
      LEFT JOIN journal_entries e ON e.account_id = a.id
      WHERE a.type = 'asset'
        AND a.parent_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM accounts child WHERE child.parent_id = a.id)
        AND (
          a.account_kind IS NOT NULL
          OR a.name IN ('کیف پول نقدی', 'حساب بانکی', 'کیف پول الکترونیکی')
        )
      GROUP BY a.id
      ORDER BY a.parent_id, a.id
    ''');
    final total = rows.fold<int>(
        0, (s, r) => s + ((r['raw_balance'] as num?)?.toInt() ?? 0));
    final transactions = await DarmaDatabase.instance.getTransactions();
    await LoanNotificationService.instance.syncDailyActivityReminder();
    final pendingBankSmsCount =
        await DarmaDatabase.instance.getPendingBankSmsCount();
    final loanSummary = await DarmaDatabase.instance.getLoanDashboard();
    final creditPurchaseSummary =
        await DarmaDatabase.instance.getCreditPurchaseSummary();
    final currentJalali = Jalali.now();
    final currentMonthKey =
        '${currentJalali.year.toString().padLeft(4, '0')}-${currentJalali.month.toString().padLeft(2, '0')}';
    final monthlyBudgets =
        (await DarmaDatabase.instance.getMonthlyBudgets(currentMonthKey))
            .where((row) => row['account_type'] == 'expense');
    final budgetSummary = <String, int>{
      'budget': monthlyBudgets.fold<int>(
          0, (sum, row) => sum + (row['amount'] as int)),
      'actual': monthlyBudgets.fold<int>(
          0, (sum, row) => sum + ((row['actual'] as num?)?.toInt() ?? 0)),
    };
    if (mounted) {
      setState(() {
        _cashAccounts = rows;
        if (_selectedCashAccountId != null &&
            !rows.any((r) => r['id'] == _selectedCashAccountId)) {
          _selectedCashAccountId = null;
        }
        _balance = total;
        _transactions = transactions;
        _pendingBankSmsCount = pendingBankSmsCount;
        _loanSummary = loanSummary;
        _creditPurchaseSummary = creditPurchaseSummary;
        _budgetSummary = budgetSummary;
      });
    }
  }

  String _digits(String s) => s
      .replaceAll('0', '۰')
      .replaceAll('1', '۱')
      .replaceAll('2', '۲')
      .replaceAll('3', '۳')
      .replaceAll('4', '۴')
      .replaceAll('5', '۵')
      .replaceAll('6', '۶')
      .replaceAll('7', '۷')
      .replaceAll('8', '۸')
      .replaceAll('9', '۹');

  String _moneyText(int v) => _digits(_money.format(v));

  int get _displayBalance {
    if (_selectedCashAccountId == null) return _balance;
    final account = _cashAccounts.firstWhere(
      (a) => a['id'] == _selectedCashAccountId,
      orElse: () => const <String, Object?>{},
    );
    return (account['raw_balance'] as num?)?.toInt() ?? 0;
  }

  List<Map<String, Object?>> get _visibleTransactions {
    return _transactions.where((transaction) {
      final selected = _selectedTransactionDate;
      if (selected != null) {
        final raw = transaction['created_at'] as String?;
        if (raw == null) return false;
        final date = DateTime.tryParse(raw)?.toLocal();
        if (date == null ||
            date.year != selected.year ||
            date.month != selected.month ||
            date.day != selected.day) {
          return false;
        }
      }
      final kind = _transactionKindFilter;
      return kind == null || transaction['kind'] == kind;
    }).toList();
  }

  String _jalaliDateLabel(DateTime date) {
    final j = Jalali.fromDateTime(date);
    return '${_digits(j.year.toString())}/${_digits(j.month.toString().padLeft(2, '0'))}/${_digits(j.day.toString().padLeft(2, '0'))}';
  }

  String _transactionDateText(Object? rawDate) {
    if (rawDate is! String) return '';
    final date = DateTime.tryParse(rawDate)?.toLocal();
    return date == null ? '' : _jalaliDateLabel(date);
  }

  int _parseAmount(String value) {
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var normalized = value;
    for (var i = 0; i < 10; i++) {
      normalized = normalized.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
    }
    normalized =
        normalized.replaceAll(',', '').replaceAll('٬', '').replaceAll(' ', '');
    return int.tryParse(normalized) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _dashboard(),
      _transactionsPage(),
      const ReportsPage(),
      _morePage(),
    ];
    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Theme.of(context).colorScheme.primary,
                      Theme.of(context).colorScheme.secondary
                    ],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: .22),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text('D',
                    style: TextStyle(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF101827)
                          : Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    )),
              ),
              const SizedBox(width: 11),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('دارما',
                      textDirection: ui.TextDirection.rtl,
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                        height: 1.05,
                        letterSpacing: -.55,
                        shadows: [
                          Shadow(color: Color(0x332D8C83), blurRadius: 10),
                        ],
                      )),
                  SizedBox(height: 4),
                  Text('مدیریت هوشمند مالی',
                      style: TextStyle(
                          fontSize: 9,
                          letterSpacing: .15,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey)),
                ],
              ),
            ],
          ),
          actions: [
            IconButton(
                tooltip: 'صندوق پیامک‌های بانکی',
                onPressed: _openBankSmsInbox,
                icon: Badge(
                  isLabelVisible: _pendingBankSmsCount > 0,
                  label: Text(_pendingBankSmsCount > 99
                      ? '99+'
                      : '$_pendingBankSmsCount'),
                  child: const Icon(Icons.sms_outlined),
                )),
            IconButton(
                onPressed: _showThemes,
                icon: const Icon(Icons.palette_outlined)),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: KeyedSubtree(
            key: ValueKey<int>(_tab),
            child: pages[_tab],
          ),
        ),
        floatingActionButton: _tab == 0 || _tab == 1
            ? FloatingActionButton(
                shape: _tab == 0
                    ? const CircleBorder()
                    : RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                onPressed: _showTransactionActions,
                tooltip: 'ثبت عملیات مالی',
                child: const Icon(Icons.add_rounded, size: 29),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          height: 72,
          elevation: 0,
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF101D2B)
              : Theme.of(context).colorScheme.surface,
          indicatorColor:
              Theme.of(context).colorScheme.primary.withValues(alpha: .18),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
          selectedIndex: _tab,
          onDestinationSelected: (index) => setState(() => _tab = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'خانه',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'تراکنش‌ها',
            ),
            NavigationDestination(
              icon: Icon(Icons.query_stats_outlined),
              selectedIcon: Icon(Icons.query_stats_rounded),
              label: 'گزارش‌ها',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label: 'بیشتر',
            ),
          ],
        ),
      ),
    );
  }

  Widget _dashboard() {
    final now = DateTime.now();
    final jalaliNow = Jalali.fromDateTime(now);
    final monthTransactions = _transactions.where((transaction) {
      final raw = transaction['created_at'] as String?;
      if (raw == null) return false;
      final date = DateTime.tryParse(raw)?.toLocal();
      if (date == null) return false;
      final jalaliDate = Jalali.fromDateTime(date);
      return jalaliDate.year == jalaliNow.year &&
          jalaliDate.month == jalaliNow.month;
    });
    final monthlyIncome = monthTransactions
        .where((transaction) => transaction['kind'] == 'income')
        .fold<int>(
            0,
            (sum, transaction) =>
                sum + ((transaction['amount'] as num?)?.toInt() ?? 0));
    final monthlyExpense = monthTransactions
        .where((transaction) =>
            transaction['kind'] == 'expense' ||
            transaction['transaction_type'] == 'credit_purchase')
        .fold<int>(
            0,
            (sum, transaction) =>
                sum +
                ((transaction['amount'] as num?)?.toInt() ?? 0) +
                ((transaction['fee'] as num?)?.toInt() ?? 0));
    final accent = Theme.of(context).colorScheme.primary;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final monthNames = const [
      'فروردین',
      'اردیبهشت',
      'خرداد',
      'تیر',
      'مرداد',
      'شهریور',
      'مهر',
      'آبان',
      'آذر',
      'دی',
      'بهمن',
      'اسفند'
    ];

    return RefreshIndicator(
      onRefresh: _refresh,
      color: accent,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 116),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('داشبورد مالی',
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -.4,
                                )),
                    const SizedBox(height: 4),
                    Text(
                      '${monthNames[jalaliNow.month - 1]} ${_digits(jalaliNow.year.toString())}  •  نمای کلی امور مالی',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: accent.withValues(alpha: .22)),
                ),
                child: Icon(Icons.insights_rounded, color: accent, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF101C2D),
                  Color(0xFF1B3448),
                  Color(0xFF142536)
                ],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                stops: [0, .58, 1],
              ),
              border: Border.all(
                  color: const Color(0xFFD6B36A).withValues(alpha: .28)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x24101C2D),
                  blurRadius: 25,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: CustomPaint(
              painter: _DarmaCardPainter(),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFFD6B36A).withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.account_balance_wallet_rounded,
                            color: Color(0xFFE3C783),
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 9),
                        const Expanded(
                          child: Text(
                            'موجودی خالص حساب‌های نقدی',
                            style: TextStyle(
                              color: Color(0xFFE8EDF3),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.verified_user_outlined,
                          color: Color(0xFF8DA4B7),
                          size: 17,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      initialValue: _selectedCashAccountId,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF1B3043),
                      iconEnabledColor: const Color(0xFFE3C783),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        labelText: 'حساب موردنظر',
                        labelStyle: const TextStyle(
                          color: Color(0xFFB6C3CF),
                          fontSize: 11,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: .07),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 2,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: Colors.white.withValues(alpha: .13),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFD6B36A),
                            width: 1.2,
                          ),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('مجموع همه حساب‌ها'),
                        ),
                        ..._cashAccounts.map(
                          (account) => DropdownMenuItem<int?>(
                            value: account['id'] as int,
                            child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  account['name'].toString(),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _moneyText((account['raw_balance'] as num?)?.toInt() ?? 0),
                                style: const TextStyle(
                                  color: Color(0xFFD6B36A),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _selectedCashAccountId = value),
                    ),
                    const SizedBox(height: 11),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        _moneyText(_displayBalance),
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 27,
                          height: 1.18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -.6,
                          fontFeatures: [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'ریال',
                      style: TextStyle(
                        color: Color(0xFFD6B36A),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 11),
                    Container(
                      height: 1,
                      color: Colors.white.withValues(alpha: .12),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(
                          Icons.lock_outline_rounded,
                          color: Color(0xFF8DA4B7),
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'اطلاعات شما فقط روی همین دستگاه ذخیره می‌شود',
                            style: TextStyle(
                              color: Color(0xFFB6C3CF),
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.refresh_rounded,
                          color: const Color(0xFFD6B36A).withValues(alpha: .9),
                          size: 16,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() {
                    _transactionKindFilter = 'income';
                    _selectedTransactionDate = null;
                    _tab = 1;
                  }),
                  child: _dashboardMetric(
                    title: 'دریافت این ماه',
                    amount: monthlyIncome,
                    icon: Icons.south_west_rounded,
                    color: const Color(0xFF35B78A),
                    dark: dark,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() {
                    _transactionKindFilter = 'expense';
                    _selectedTransactionDate = null;
                    _tab = 1;
                  }),
                  child: _dashboardMetric(
                    title: 'پرداخت این ماه',
                    amount: monthlyExpense,
                    icon: Icons.north_east_rounded,
                    color: const Color(0xFFE16B70),
                    dark: dark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _loanHomeCard(),
          const SizedBox(height: 12),
          _creditPurchaseHomeCard(),
          const SizedBox(height: 12),
          _budgetHomeCard(),
        ],
      ),
    );
  }

  Widget _budgetHomeCard() {
    final scheme = Theme.of(context).colorScheme;
    final budget = _budgetSummary['budget'] ?? 0;
    final actual = _budgetSummary['actual'] ?? 0;
    final remaining = budget - actual;
    final ratio = budget <= 0 ? 0.0 : actual / budget;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _openBudgets,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.pie_chart_outline_rounded, color: scheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                  child: Text('بودجه ماهانه',
                      style: TextStyle(fontWeight: FontWeight.w900))),
              Icon(Icons.chevron_left, color: scheme.onSurfaceVariant),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: _dashboardMetric(
                      title: 'بودجه مصوب',
                      amount: budget,
                      icon: Icons.account_balance_wallet_outlined,
                      color: scheme.primary,
                      dark: Theme.of(context).brightness == Brightness.dark)),
              const SizedBox(width: 9),
              Expanded(
                  child: _dashboardMetric(
                      title: 'هزینه واقعی',
                      amount: actual,
                      icon: Icons.receipt_long_outlined,
                      color: const Color(0xFF35B78A),
                      dark: Theme.of(context).brightness == Brightness.dark)),
            ]),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0).toDouble(),
              minHeight: 6,
              color: ratio > 1 ? scheme.error : scheme.primary,
            ),
            const SizedBox(height: 6),
            Text(
              budget == 0
                  ? 'برای این ماه هنوز بودجه‌ای تعریف نشده است'
                  : '${remaining >= 0 ? 'مانده بودجه: ' : 'بیش‌مصرفی: '}${_money.format(remaining.abs())} ریال',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color:
                      remaining < 0 ? scheme.error : scheme.onSurfaceVariant),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _openBankSmsInbox() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BankSmsInboxPage()),
    );
    await _refresh();
  }

  Future<void> _openLoans({bool openRegistration = false}) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LoansPage(openRegistration: openRegistration),
    ));
    await _refresh();
  }

  Future<void> _openCreditPurchases({bool openRegistration = false}) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CreditPurchasesPage(openRegistration: openRegistration),
    ));
    await _refresh();
  }

  Future<void> _openBudgets() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const BudgetsPage()));
    await _refresh();
  }

  Future<void> _openFinancialCalendar() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const FinancialCalendarPage()));
    await _refresh();
  }

  Future<void> _openFinancialGoals() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const FinancialGoalsPage()));
    await _refresh();
  }

  Widget _loanHomeCard() {
    final next = _loanSummary['next_installment'] as Map<String, Object?>?;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _openLoans,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.account_balance_outlined, color: scheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                  child: Text('وام‌ها و تعهدات',
                      style: TextStyle(fontWeight: FontWeight.w900))),
              Icon(Icons.chevron_left, color: scheme.onSurfaceVariant),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: _loanCardMetric('وام فعال',
                      _digits((_loanSummary['active_count'] ?? 0).toString()))),
              Expanded(
                  child: _loanCardMetric('تعداد اقساط این ماه',
                      _digits((_loanSummary['month_count'] ?? 0).toString()))),
            ]),
            const SizedBox(height: 8),
            _loanCardMetric('مبلغ اقساط باقی‌مانده ماه جاری',
                '${_moneyText((_loanSummary['month_amount'] as num?)?.toInt() ?? 0)} ریال'),
            const Divider(height: 20),
            Text('اولین قسط پیش‌رو',
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            if (next == null)
              const Text('قسط پرداخت‌نشده‌ای وجود ندارد',
                  style: TextStyle(fontWeight: FontWeight.w700))
            else
              Row(children: [
                Expanded(
                    child: Text(next['loan_title'] as String,
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                Text(
                    '${_moneyText((next['remaining_amount'] as num?)?.toInt() ?? 0)} ریال',
                    style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(width: 8),
                Text(_transactionDateText(next['due_date']),
                    style: TextStyle(color: scheme.primary, fontSize: 10)),
              ]),
            const SizedBox(height: 8),
            Align(
                alignment: Alignment.centerLeft,
                child: Text('مشاهده جزئیات و مدیریت وام‌ها',
                    style: TextStyle(
                        color: scheme.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800))),
          ]),
        ),
      ),
    );
  }

  Widget _creditPurchaseHomeCard() {
    final scheme = Theme.of(context).colorScheme;
    final remaining =
        (_creditPurchaseSummary['remaining_amount'] as num?)?.toInt() ?? 0;
    final paid = (_creditPurchaseSummary['paid_amount'] as num?)?.toInt() ?? 0;
    final overdue =
        (_creditPurchaseSummary['overdue_count'] as num?)?.toInt() ?? 0;
    final dueSoon =
        (_creditPurchaseSummary['due_soon_count'] as num?)?.toInt() ?? 0;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _openCreditPurchases,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.credit_score_rounded, color: scheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                  child: Text('خریدهای اعتباری',
                      style: TextStyle(fontWeight: FontWeight.w900))),
              Icon(Icons.chevron_left, color: scheme.onSurfaceVariant),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: _loanCardMetric(
                      'مانده بدهی', '${_moneyText(remaining)} ریال')),
              Expanded(
                  child: _loanCardMetric(
                      'پرداخت‌شده', '${_moneyText(paid)} ریال')),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: _loanCardMetric(
                      'اقساط معوق', _digits(overdue.toString()))),
              Expanded(
                  child: _loanCardMetric(
                      'سررسید ۷ روز آینده', _digits(dueSoon.toString()))),
            ]),
            const Divider(height: 18),
            Align(
                alignment: Alignment.centerLeft,
                child: Text('مشاهده خریدها، اقساط و پرداخت‌ها',
                    style: TextStyle(
                        color: scheme.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800))),
          ]),
        ),
      ),
    );
  }

  Widget _loanCardMetric(String title, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 3),
          Text(value,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
        ]),
      );

  Widget _dashboardMetric({
    required String title,
    required int amount,
    required IconData icon,
    required Color color,
    required bool dark,
  }) {
    final surface = Theme.of(context).colorScheme.surface;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            surface.withValues(alpha: dark ? .98 : 1),
            color.withValues(alpha: dark ? .13 : .055),
            surface,
          ],
        ),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: color.withValues(alpha: .22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .10 : .035),
            blurRadius: 11,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 25,
                height: 25,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: color, size: 15),
              ),
              const Spacer(),
              Icon(Icons.more_horiz_rounded,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 18),
            ],
          ),
          const SizedBox(height: 8),
          Text(title,
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              )),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(_moneyText(amount),
                maxLines: 1,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -.3,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                )),
          ),
          const SizedBox(height: 3),
          Text('ریال',
              style: TextStyle(
                  fontSize: 9, color: color, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _recentTile(Map<String, Object?> r) {
    final kind = r['kind'] as String;
    final special =
        (r['transaction_type'] as String? ?? 'standard') != 'standard';
    final transfer = kind == 'transfer';
    final income = kind == 'income';
    final specialLabel = kind == 'receivable'
        ? 'ثبت طلب'
        : kind == 'payable'
            ? 'ثبت بدهی'
            : kind == 'receivable_settlement'
                ? 'دریافت طلب'
                : kind == 'payable_settlement'
                    ? 'پرداخت بدهی'
                    : kind == 'person_receipt'
                        ? 'دریافت از شخص'
                        : kind == 'person_payment'
                            ? 'پرداخت به شخص'
                            : kind == 'person_opening'
                                ? 'مانده افتتاحیه شخص'
                                : kind == 'credit_purchase'
                                    ? 'ثبت خرید اعتباری'
                                    : kind == 'credit_purchase_payment'
                                        ? 'پرداخت خرید اعتباری'
                                        : 'عملیات طرف‌حساب';
    final fee = (r['fee'] as num?)?.toInt() ?? 0;
    final date = _transactionDateText(r['created_at']);
    return Card(
      child: ListTile(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => TransactionDetailPage(transactionId: r['id'] as int),
        )),
        leading: CircleAvatar(
          backgroundColor: (special || transfer
                  ? Colors.orange
                  : income
                      ? Colors.green
                      : Colors.red)
              .withValues(alpha: 0.14),
          child: Icon(
            special
                ? Icons.receipt_long_rounded
                : transfer
                    ? Icons.sync_alt
                    : income
                        ? Icons.south_west
                        : Icons.north_east,
            color: special || transfer
                ? Colors.orange
                : income
                    ? Colors.green
                    : Colors.red,
          ),
        ),
        title: Text(r['title'] as String),
        subtitle: Text(
          '${special ? specialLabel : transfer ? 'انتقال وجه' : income ? 'دریافت' : 'پرداخت'}'
          '${date.isNotEmpty ? ' • $date' : ''}'
          '${fee > 0 ? ' • کارمزد: ${_moneyText(fee)} ریال' : ''}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${_moneyText((r['amount'] as num).toInt())} ریال',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            PopupMenuButton<String>(
                tooltip: 'عملیات تراکنش',
                onSelected: (value) async {
                  if (value == 'edit') {
                    if (special) {
                      _notice(
                        'ویرایش این نوع تراکنش باید از پرونده مرتبط انجام شود؛ برای جلوگیری از مغایرت مانده و سوابق، ویرایش عمومی غیرفعال است.',
                      );
                    } else if (transfer) {
                      await _newTransfer(existing: r);
                    } else {
                      await _newTransaction(existing: r);
                    }
                  } else if (value == 'delete') {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('حذف تراکنش'),
                        content: Text('تراکنش «${r['title']}» حذف شود؟'),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            child: const Text('انصراف'),
                          ),
                          FilledButton.tonal(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('حذف'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      try {
                        await DarmaDatabase.instance
                            .deleteTransaction(r['id'] as int);
                        await _refresh();
                      } catch (error) {
                        _notice(error.toString());
                      }
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('ویرایش')),
                  PopupMenuItem(value: 'delete', child: Text('حذف')),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openBalanceReconciliation() async {
    final banks = _cashAccounts
        .where((account) => account['account_kind'] == 'bank')
        .toList();
    if (banks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('ابتدا یک حساب بانکی در تب حساب‌ها تعریف کنید.')),
      );
      return;
    }
    final selected = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Directionality(
          textDirection: ui.TextDirection.rtl,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 8, 8, 12),
                child: Text('انتخاب حساب بانکی',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              ),
              for (final bank in banks)
                ListTile(
                  leading: const CircleAvatar(
                      child: Icon(Icons.account_balance_rounded)),
                  title: Text(bank['name'] as String),
                  subtitle: Text(
                      '${_moneyText((bank['raw_balance'] as num?)?.toInt() ?? 0)} ریال'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.pop(sheetContext, bank),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BankReconciliationPage(
        accountId: selected['id'] as int,
        accountName: selected['name'] as String,
      ),
    ));
    if (mounted) await _refresh();
  }

  Widget _transactionsPage() => RefreshIndicator(
        onRefresh: _refresh,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 112),
          itemCount: _visibleTransactions.isEmpty
              ? 4
              : _visibleTransactions.length + 3,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -1),
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.compare_arrows_rounded,
                        color: Theme.of(context).colorScheme.primary),
                  ),
                  title: const Text('مغایرت موجودی',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                  subtitle: const Text('ثبت افزایش یا کاهش موجودی حساب بانکی',
                      style: TextStyle(fontSize: 10)),
                  trailing: const Icon(Icons.chevron_left_rounded, size: 19),
                  onTap: _openBalanceReconciliation,
                ),
              );
            }
            if (index == 1) {
              final base = Jalali.now();
              final monthDate = base.addMonths(_transactionMonthOffset);
              const monthNames = [
                'فروردین',
                'اردیبهشت',
                'خرداد',
                'تیر',
                'مرداد',
                'شهریور',
                'مهر',
                'آبان',
                'آذر',
                'دی',
                'بهمن',
                'اسفند'
              ];
              final monthLength =
                  Jalali(monthDate.year, monthDate.month, 1).monthLength;
              final activeDate = _selectedTransactionDate == null
                  ? null
                  : Jalali.fromDateTime(_selectedTransactionDate!);
              final weekDays = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                  child: Column(
                    children: [
                      Row(children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              setState(() => _transactionMonthOffset--),
                          icon: const Icon(Icons.chevron_right, size: 20),
                        ),
                        Expanded(
                            child: Center(
                                child: Text(
                          '${monthNames[monthDate.month - 1]} ${_digits(monthDate.year.toString())}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800),
                        ))),
                        if (_selectedTransactionDate != null)
                          IconButton(
                            tooltip: 'حذف فیلتر',
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                setState(() => _selectedTransactionDate = null),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              setState(() => _transactionMonthOffset++),
                          icon: const Icon(Icons.chevron_left, size: 20),
                        ),
                      ]),
                      if (_transactionKindFilter != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Text(
                                _transactionKindFilter == 'income'
                                    ? 'فیلتر: دریافت‌ها'
                                    : 'فیلتر: پرداخت‌ها',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () => setState(
                                    () => _transactionKindFilter = null),
                                child: const Text('حذف فیلتر'),
                              ),
                            ],
                          ),
                        ),
                      SizedBox(
                        height: 66,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: monthLength + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 5),
                          itemBuilder: (context, dayIndex) {
                            if (dayIndex == 0) {
                              final selected = _selectedTransactionDate == null;
                              return InkWell(
                                borderRadius: BorderRadius.circular(13),
                                onTap: () => setState(
                                    () => _selectedTransactionDate = null),
                                child: Container(
                                  width: 48,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: .18)
                                        : null,
                                    borderRadius: BorderRadius.circular(13),
                                    border: Border.all(
                                        color: selected
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Theme.of(context)
                                                .colorScheme
                                                .outline
                                                .withValues(alpha: .35)),
                                  ),
                                  child: const Center(
                                      child: Text('همه',
                                          style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700))),
                                ),
                              );
                            }
                            final day = dayIndex;
                            final date =
                                Jalali(monthDate.year, monthDate.month, day);
                            final selected = activeDate != null &&
                                activeDate.year == date.year &&
                                activeDate.month == date.month &&
                                activeDate.day == day;
                            final weekday = date.toDateTime().weekday;
                            return InkWell(
                              borderRadius: BorderRadius.circular(13),
                              onTap: () => setState(() =>
                                  _selectedTransactionDate = date.toDateTime()),
                              child: Container(
                                width: 42,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                      color: selected
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : Theme.of(context)
                                              .colorScheme
                                              .outline
                                              .withValues(alpha: .35)),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(weekDays[weekday % 7],
                                        style: TextStyle(
                                            fontSize: 9,
                                            color: selected
                                                ? Theme.of(context)
                                                    .colorScheme
                                                    .onPrimary
                                                : Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant)),
                                    const SizedBox(height: 5),
                                    Text(_digits(day.toString()),
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: selected
                                                ? Theme.of(context)
                                                    .colorScheme
                                                    .onPrimary
                                                : null)),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (_selectedTransactionDate != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                              'تراکنش‌های روز ${_jalaliDateLabel(_selectedTransactionDate!)}',
                              style: TextStyle(
                                  fontSize: 9,
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700)),
                        ),
                    ],
                  ),
                ),
              );
            }
            if (index == 2) {
              final latest = [..._transactions]..sort((a, b) {
                  final ad =
                      DateTime.tryParse(a['created_at']?.toString() ?? '') ??
                          DateTime(1970);
                  final bd =
                      DateTime.tryParse(b['created_at']?.toString() ?? '') ??
                          DateTime(1970);
                  final byDate = bd.compareTo(ad);
                  return byDate != 0
                      ? byDate
                      : ((b['id'] as num?)?.toInt() ?? 0)
                          .compareTo((a['id'] as num?)?.toInt() ?? 0);
                });
              final latestTen = latest.take(10).toList();
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.history_rounded),
                      title: const Text('۱۰ تراکنش اخیر',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                      trailing: Icon(_showRecentTenTransactions
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded),
                      onTap: () => setState(() => _showRecentTenTransactions =
                          !_showRecentTenTransactions),
                    ),
                    if (_showRecentTenTransactions)
                      ...latestTen.map(_recentTile),
                  ],
                ),
              );
            }
            if (_visibleTransactions.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 110),
                child: _EmptyState(
                  text: _selectedTransactionDate == null
                      ? 'هنوز تراکنشی ثبت نشده است'
                      : 'در این روز تراکنشی ثبت نشده است',
                ),
              );
            }
            final transaction = _visibleTransactions[index - 3];
            final kind = transaction['kind'] as String;
            final special =
                (transaction['transaction_type'] as String? ?? 'standard') !=
                    'standard';
            final income = kind == 'income';
            final transfer = kind == 'transfer';
            final specialLabel = kind == 'bank_reconciliation'
                ? ((transaction['bank_difference'] as num?)?.toInt() ?? 0) > 0
                    ? 'اضافه موجودی'
                    : 'کسر موجودی'
                : kind == 'receivable'
                    ? 'ثبت طلب'
                    : kind == 'payable'
                        ? 'ثبت بدهی'
                        : kind == 'receivable_settlement'
                            ? 'دریافت طلب'
                            : kind == 'payable_settlement'
                                ? 'پرداخت بدهی'
                                : kind == 'person_receipt'
                                    ? 'دریافت از شخص'
                                    : kind == 'person_payment'
                                        ? 'پرداخت به شخص'
                                        : kind == 'person_opening'
                                            ? 'مانده افتتاحیه شخص'
                                            : kind == 'credit_purchase'
                                                ? 'ثبت خرید اعتباری'
                                                : kind ==
                                                        'credit_purchase_payment'
                                                    ? 'پرداخت خرید اعتباری'
                                                    : 'عملیات طرف‌حساب';
            final fee = (transaction['fee'] as num?)?.toInt() ?? 0;
            final date = _transactionDateText(transaction['created_at']);
            final dateLabel = date.isNotEmpty ? ' • $date' : '';
            final subtitle = kind == 'bank_reconciliation'
                ? '$specialLabel$dateLabel • ${transaction['bank_account_name'] ?? 'حساب بانکی'}\n'
                    'اختلاف: ${_moneyText((transaction['amount'] as num).toInt())} ریال • '
                    'موجودی واقعی: ${_moneyText((transaction['bank_actual_balance'] as num?)?.toInt() ?? 0)} ریال'
                : special
                    ? '$specialLabel$dateLabel\n${_moneyText((transaction['amount'] as num).toInt())} ریال'
                    : transfer
                        ? 'انتقال وجه$dateLabel\n'
                            '${transaction['from_account_name'] ?? 'مبدأ'} ← ${transaction['to_account_name'] ?? 'مقصد'}\n'
                            '${_moneyText((transaction['amount'] as num).toInt())} ریال'
                            '${fee > 0 ? ' • کارمزد: ${_moneyText(fee)} ریال' : ''}'
                        : '${income ? 'دریافت' : 'پرداخت'}$dateLabel • '
                            '${transaction['parent_name'] ?? transaction['category_name']}\n'
                            'حساب: ${transaction['financial_account_name'] ?? 'کیف پول نقدی'}\n'
                            '${_moneyText((transaction['amount'] as num).toInt())} ریال'
                            '${fee > 0 ? ' • کارمزد: ${_moneyText(fee)} ریال' : ''}';
            final transactionColor = kind == 'bank_reconciliation'
                ? ((transaction['bank_difference'] as num?)?.toInt() ?? 0) > 0
                    ? const Color(0xFF35B78A)
                    : const Color(0xFFE16B70)
                : special || transfer
                    ? const Color(0xFFD69B45)
                    : income
                        ? const Color(0xFF35B78A)
                        : const Color(0xFFE16B70);
            return Card(
              clipBehavior: Clip.antiAlias,
              margin: const EdgeInsets.only(bottom: 7),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side:
                    BorderSide(color: transactionColor.withValues(alpha: .25)),
              ),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                      right: BorderSide(color: transactionColor, width: 4)),
                ),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TransactionDetailPage(
                        transactionId: transaction['id'] as int,
                      ),
                    ),
                  ),
                  leading: CircleAvatar(
                    radius: 17,
                    backgroundColor: transactionColor.withValues(alpha: 0.14),
                    child: Icon(
                      kind == 'bank_reconciliation'
                          ? Icons.compare_arrows_rounded
                          : special
                              ? Icons.receipt_long_rounded
                              : transfer
                                  ? Icons.sync_alt
                                  : income
                                      ? Icons.south_west
                                      : Icons.north_east,
                      color: transactionColor,
                    ),
                  ),
                  title: Text(
                    kind == 'bank_reconciliation'
                        ? '$specialLabel • ${transaction['bank_account_name'] ?? 'حساب بانکی'}'
                        : transaction['title'] as String,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                  subtitle: Text(subtitle,
                      style: const TextStyle(fontSize: 10, height: 1.25)),
                  trailing: PopupMenuButton<String>(
                          onSelected: (value) async {
                            if (value == 'edit') {
                              if (special) {
                                _notice(
                                  'ویرایش این نوع تراکنش باید از پرونده مرتبط انجام شود؛ ویرایش عمومی برای جلوگیری از مغایرت مالی غیرفعال است.',
                                );
                              } else if (transfer) {
                                await _newTransfer(existing: transaction);
                              } else {
                                await _newTransaction(existing: transaction);
                              }
                            } else if (value == 'delete') {
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder: (dialogContext) => AlertDialog(
                                  title: const Text('حذف تراکنش'),
                                  content: Text(
                                      'تراکنش «${transaction['title']}» حذف شود؟ این عملیات قابل بازگشت نیست.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, false),
                                        child: const Text('انصراف')),
                                    FilledButton.tonal(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, true),
                                        child: const Text('حذف')),
                                  ],
                                ),
                              );
                              if (confirm == true) {
                                try {
                                  await DarmaDatabase.instance
                                      .deleteTransaction(
                                          transaction['id'] as int);
                                  await _refresh();
                                } catch (error) {
                                  _notice(error.toString());
                                }
                              }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('ویرایش')),
                            PopupMenuItem(value: 'delete', child: Text('حذف')),
                          ],
                        ),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            );
          },
        ),
      );

  Widget _morePage() {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 112),
      children: [
        Container(
          padding: const EdgeInsets.all(21),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                scheme.primary.withValues(alpha: dark ? .24 : .15),
                scheme.secondary.withValues(alpha: dark ? .13 : .07),
                scheme.surface,
              ],
            ),
            border: Border.all(color: scheme.primary.withValues(alpha: .28)),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: dark ? .08 : .045),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Icon(Icons.grid_view_rounded,
                        color: scheme.primary, size: 24),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('DARMA • TOOLS',
                        style: TextStyle(
                            color: scheme.primary,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .7)),
                  ),
                ],
              ),
              const SizedBox(height: 17),
              const Text('همه ابزارهای دارما',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(
                  'مدیریت حساب‌ها، برنامه‌ریزی مالی و تنظیمات را از این بخش دنبال کنید.',
                  style: TextStyle(
                      fontSize: 11,
                      height: 1.8,
                      color: scheme.onSurfaceVariant)),
              const SizedBox(height: 15),
              Row(
                children: [
                  _moreSummaryChip(
                      Icons.account_balance_wallet_outlined, 'مدیریت مالی'),
                  const SizedBox(width: 8),
                  _moreSummaryChip(Icons.tune_rounded, 'شخصی‌سازی'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 25),
        _moreSectionTitle('گزارش‌های حسابداری', 'دفاتر رسمی مبتنی بر ثبت دوطرفه'),
        const SizedBox(height: 10),
        _moreMenuGroup(
          icon: Icons.menu_book_rounded,
          color: const Color(0xFF35B7B0),
          title: 'دفاتر حسابداری',
          subtitle: 'دفتر روزنامه، دفتر کل و دفتر معین',
          initiallyExpanded: true,
          children: [
            _moreMenuItem(
              'مشاهده دفاتر حسابداری',
              'گردش بدهکار و بستانکار و مانده حساب‌ها',
              Icons.receipt_long_rounded,
              true,
              () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AccountingLedgerPage()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _moreSectionTitle('مدیریت مالی', 'ساختار حساب‌ها و اطلاعات پایه'),
        const SizedBox(height: 10),
        _moreMenuGroup(
          icon: Icons.account_tree_rounded,
          color: const Color(0xFF4C9BCE),
          title: 'تعاریف و حساب‌ها',
          subtitle: 'حساب‌های بانکی، صندوق و سرفصل‌ها',
          initiallyExpanded: true,
          children: [
            _moreMenuItem(
                'سرفصل‌های اصلی و معین',
                'ساختار دارایی، بدهی، درآمد و هزینه',
                Icons.account_tree_outlined,
                true,
                () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AccountsPage()))),
            _moreMenuItem(
                'حساب‌های بانکی و صندوق',
                'مشاهده و ویرایش حساب‌های مالی',
                Icons.account_balance_outlined,
                true,
                () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AccountsPage()))),
          ],
        ),
        const SizedBox(height: 20),
        _moreSectionTitle(
            'تعهدات و اعتبار', 'مدیریت روابط مالی و پرداخت‌های آتی'),
        const SizedBox(height: 10),
        _moreMenuGroup(
          icon: Icons.handshake_outlined,
          color: const Color(0xFFB58B55),
          title: 'وام‌ها و تعهدات',
          subtitle: 'وام‌های دریافتی و پرداخت‌های اقساطی',
          children: [
            _moreMenuItem('وام‌های دریافتی', 'اصل بدهی، مانده و اقساط',
                Icons.savings_outlined, true, _openLoans),
            _moreMenuItem('اقساط و سررسیدها', 'برنامه پرداخت و یادآوری سررسید',
                Icons.event_repeat_rounded, true, _openLoans),
          ],
        ),
        _moreMenuGroup(
          icon: Icons.credit_card_rounded,
          color: const Color(0xFF8D79C7),
          title: 'خریدهای اعتباری',
          subtitle: 'خرید اقساطی و بدهی پلتفرم‌ها',
          children: [
            _moreMenuItem(
                'ثبت و مدیریت خریدها',
                'ثبت خرید، مبلغ، دسته هزینه و برنامه اقساط',
                Icons.add_shopping_cart_outlined,
                true,
                _openCreditPurchases),
            _moreMenuItem('پلتفرم‌های اعتباری', 'تارا، دیجی‌پی و سایر سرویس‌ها',
                Icons.credit_score_outlined, true, _openCreditPurchases),
            _moreMenuItem('اقساط خریدها', 'مبالغ پرداخت‌شده، مانده و سررسیدها',
                Icons.receipt_long_outlined, true, _openCreditPurchases),
          ],
        ),
        _moreMenuGroup(
          icon: Icons.people_alt_outlined,
          color: const Color(0xFF3DAD91),
          title: 'اشخاص',
          subtitle: 'ثبت اشخاص حقیقی و مشاهده مانده و گردش حساب',
          children: [
            _moreMenuItem('فهرست اشخاص', 'مدیریت افراد و طرف‌حساب‌ها',
                Icons.people_outline_rounded, true, _openPeople),
            _moreMenuItem('مانده طلب و بدهی', 'نمای خالص و جزئیات گردش اشخاص',
                Icons.compare_arrows_rounded, true, _openPeople),
          ],
        ),
        const SizedBox(height: 20),
        _moreSectionTitle('برنامه‌ریزی مالی', 'برای کنترل بهتر مسیر مالی'),
        const SizedBox(height: 10),
        _moreMenuGroup(
          icon: Icons.pie_chart_outline_rounded,
          color: const Color(0xFF36A99B),
          title: 'بودجه‌بندی',
          subtitle: 'تعیین سقف هزینه برای سرفصل‌ها',
          children: [
            _moreMenuItem(
                'بودجه ماهانه',
                'تخصیص بودجه در سطح کل، معین و تفصیلی',
                Icons.calendar_view_month_rounded,
                true,
                _openBudgets),
            _moreMenuItem('عملکرد بودجه', 'مقایسه هزینه واقعی با بودجه',
                Icons.query_stats_rounded, true, _openBudgets),
          ],
        ),
        _moreMenuGroup(
          icon: Icons.flag_outlined,
          color: const Color(0xFFD69B45),
          title: 'اهداف مالی',
          subtitle: 'پس‌انداز و پیگیری هدف‌های شخصی',
          children: [
            _moreMenuItem('هدف جدید', 'تعریف مبلغ، مهلت و حساب پس‌انداز',
                Icons.add_task_rounded, true, _openFinancialGoals),
            _moreMenuItem('پیشرفت اهداف', 'مشاهده درصد تحقق و مانده هر هدف',
                Icons.track_changes_rounded, true, _openFinancialGoals),
          ],
        ),
        const SizedBox(height: 20),
        _moreSectionTitle('ابزارها و شخصی‌سازی', 'تنظیم تجربه کار با دارما'),
        const SizedBox(height: 10),
        _moreMenuGroup(
          icon: Icons.calendar_month_outlined,
          color: const Color(0xFF4D91C7),
          title: 'تقویم مالی',
          subtitle: 'نمایش رویدادها و تراکنش‌ها در تقویم شمسی',
          children: [
            _moreMenuItem(
                'نمای ماهانه',
                'مرور تراکنش‌ها و رویدادهای مالی در تقویم شمسی',
                Icons.calendar_view_month_outlined,
                true,
                _openFinancialCalendar),
            _moreMenuItem(
                'سررسیدهای پیش‌رو',
                'مشاهده اقساط و طلب‌ها و بدهی‌های سررسیدشده',
                Icons.notifications_active_outlined,
                true,
                _openFinancialCalendar),
          ],
        ),
        _moreMenuGroup(
          icon: Icons.palette_outlined,
          color: scheme.primary,
          title: 'تنظیمات و ظاهر برنامه',
          subtitle: 'انتخاب پوسته و شخصی‌سازی محیط',
          children: [
            _moreMenuItem(
                'صندوق پیامک‌های بانکی',
                'بررسی پیامک‌های بانکی و ثبت تراکنش پس از تأیید',
                Icons.sms_outlined,
                true,
                _openBankSmsInbox),
            _moreMenuItem('انتخاب پوسته', 'تم‌های روشن، تیره و رنگی دارما',
                Icons.color_lens_outlined, true, _showThemes),
            _moreMenuItem(
                'اعلان‌ها و یادآوری‌ها',
                'تنظیم یادآوری اقساط و سررسیدهای مالی',
                Icons.notifications_active_outlined,
                true,
                () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const NotificationSettingsPage()))),
          ],
        ),
        _moreMenuGroup(
          icon: Icons.backup_outlined,
          color: scheme.tertiary,
          title: 'پشتیبانی و بازیابی',
          subtitle: 'مدیریت نسخه‌های پشتیبان و پاک‌سازی اطلاعات',
          children: [
            _moreMenuItem(
                'پشتیبان‌گیری و بازیابی',
                'ذخیره امن اطلاعات و بازیابی نسخه پشتیبان',
                Icons.backup_outlined,
                true, () async {
              await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BackupRestorePage()));
              await _refresh();
            }),
          ],
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: scheme.outline.withValues(alpha: .4)),
          ),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, color: scheme.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                      'اطلاعات مالی شما به‌صورت محلی روی همین دستگاه نگهداری می‌شود.',
                      style: TextStyle(
                          fontSize: 10,
                          height: 1.7,
                          color: scheme.onSurfaceVariant))),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Center(
            child: Text('DARMA  •  Hamed.hn',
                style: TextStyle(
                    fontSize: 10,
                    letterSpacing: .6,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurfaceVariant))),
      ],
    );
  }

  Widget _moreSummaryChip(IconData icon, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outline.withValues(alpha: .35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: scheme.primary),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _moreSectionTitle(String title, String subtitle) => Row(
        children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Text(subtitle,
                    style: TextStyle(
                        fontSize: 10,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ])),
          Container(
              width: 5,
              height: 29,
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(5))),
        ],
      );

  Widget _moreMenuGroup({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required List<Widget> children,
    bool initiallyExpanded = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outline.withValues(alpha: .38)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          leading: Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
                color: color.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color, size: 22),
          ),
          title: Text(title,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(subtitle,
                style: TextStyle(
                    fontSize: 10, color: scheme.onSurfaceVariant, height: 1.5)),
          ),
          trailing: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: scheme.onSurfaceVariant,
            size: 20,
          ),
          children: children,
        ),
      ),
    );
  }

  Widget _moreMenuItem(String title, String subtitle, IconData icon,
      bool enabled, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Material(
        color: scheme.onSurface.withValues(alpha: .025),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
            child: Row(children: [
              Icon(icon,
                  size: 18,
                  color: enabled ? scheme.primary : scheme.onSurfaceVariant),
              const SizedBox(width: 11),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 9, color: scheme.onSurfaceVariant)),
                  ])),
              Icon(
                  enabled
                      ? Icons.arrow_back_ios_new_rounded
                      : Icons.lock_clock_outlined,
                  size: 13,
                  color: scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _openPeople() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const PeoplePage(),
      ),
    );
  }

  void _showThemes() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (sheetContext) {
          final scheme = Theme.of(sheetContext).colorScheme;
          return Directionality(
            textDirection: ui.TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('شخصی‌سازی ظاهر دارما',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 5),
                    Text('پوسته دلخواه خود را انتخاب کنید.',
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 17),
                    for (final entry in _themes.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            widget.onThemeChanged(entry.key);
                            Navigator.pop(sheetContext);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 13, vertical: 12),
                            decoration: BoxDecoration(
                              color: widget.themeName == entry.key
                                  ? entry.value.withValues(alpha: .10)
                                  : scheme.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: widget.themeName == entry.key
                                    ? entry.value.withValues(alpha: .65)
                                    : scheme.outline.withValues(alpha: .38),
                                width: widget.themeName == entry.key ? 1.4 : 1,
                              ),
                            ),
                            child: Row(children: [
                              Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: entry.value,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(Icons.palette_outlined,
                                      color: Colors.white, size: 18)),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Text(entry.key,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800))),
                              if (widget.themeName == entry.key)
                                Icon(Icons.check_circle_rounded,
                                    color: entry.value, size: 21)
                              else
                                Icon(Icons.chevron_left_rounded,
                                    color: scheme.onSurfaceVariant, size: 20),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );

  Future<DateTime?> _showJalaliDatePicker(DateTime initialDate) {
    return showDarmaJalaliDatePicker(context, initialDate: initialDate);
  }

  Widget _transactionFormHero({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(23),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            color.withValues(alpha: .19),
            scheme.surface,
          ],
        ),
        border: Border.all(color: color.withValues(alpha: .32)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(icon, color: color, size: 27),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    )),
                const SizedBox(height: 5),
                Text(subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    )),
              ],
            ),
          ),
          Icon(Icons.verified_user_outlined,
              color: color.withValues(alpha: .85), size: 21),
        ],
      ),
    );
  }

  Widget _transactionDateField(DateTime date, VoidCallback onTap) {
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        leading: const Icon(Icons.calendar_month_rounded),
        title: const Text('تاریخ تراکنش'),
        subtitle: Text(_jalaliDateLabel(date)),
        trailing: const Icon(Icons.edit_calendar_outlined),
      ),
    );
  }

  Future<void> _showTransactionActions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .28),
      elevation: 0,
      showDragHandle: false,
      builder: (sheetContext) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(sheetContext).colorScheme.surface.withValues(alpha: .62),
              border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .16))),
            ),
            child: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('ثبت تراکنش جدید',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.north_east_rounded,
                        color: Color(0xFFE16B70)),
                  ),
                  title: const Text('پرداخت'),
                  onTap: () => Navigator.pop(sheetContext, 'expense'),
                ),
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.south_west_rounded,
                        color: Color(0xFF35B78A)),
                  ),
                  title: const Text('دریافت'),
                  onTap: () => Navigator.pop(sheetContext, 'income'),
                ),
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.account_balance_rounded),
                  ),
                  title: const Text('دریافت وام'),
                  onTap: () => Navigator.pop(sheetContext, 'loan'),
                ),
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.credit_card_rounded),
                  ),
                  title: const Text('خرید اعتباری'),
                  onTap: () => Navigator.pop(sheetContext, 'credit'),
                ),
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.swap_horiz_rounded,
                        color: Color(0xFFD69B45)),
                  ),
                  title: const Text('انتقال موجودی'),
                  onTap: () => Navigator.pop(sheetContext, 'transfer'),
                ),
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.compare_arrows_rounded),
                  ),
                  title: const Text('مغایرت موجودی'),
                  onTap: () => Navigator.pop(sheetContext, 'reconciliation'),
                ),
              ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'transfer':
        await _newTransfer();
        break;
      case 'loan':
        await _openLoans(openRegistration: true);
        break;
      case 'credit':
        await _openCreditPurchases(openRegistration: true);
        break;
      case 'reconciliation':
        await _openBalanceReconciliation();
        break;
      default:
        await _newTransaction(kind: action);
    }
  }

  Future<void> _newTransfer({Map<String, Object?>? existing}) async {
    final allAssets =
        await DarmaDatabase.instance.getTransactionAccounts('asset');
    final assets =
        allAssets.where((a) => (a['child_count'] as num).toInt() == 0).toList();
    if (assets.length < 2) {
      _notice('برای انتقال، حداقل دو حساب دارایی تعریف کنید.');
      return;
    }

    int fromId =
        existing?['from_account_id'] as int? ?? assets.first['id'] as int;
    int toId = existing?['to_account_id'] as int? ??
        assets.firstWhere((a) => a['id'] != fromId)['id'] as int;
    if (toId == fromId) {
      toId = assets.firstWhere((a) => a['id'] != fromId)['id'] as int;
    }

    final title = TextEditingController(
        text: existing?['title'] as String? ?? 'انتقال وجه');
    final amount = TextEditingController(
      text: existing == null ? '' : formatPersianNumber(existing['amount']),
    );
    final fee = TextEditingController(
      text: existing == null
          ? ''
          : formatPersianNumber((existing['fee'] as num?)?.toInt() ?? 0),
    );
    final formKey = GlobalKey<FormState>();
    var transactionDate =
        DateTime.tryParse(existing?['created_at'] as String? ?? '')
                ?.toLocal() ??
            DateTime.now();
    transactionDate = DateTime(
        transactionDate.year, transactionDate.month, transactionDate.day, 12);
    var isSaving = false;

    if (!mounted) return;
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: ui.TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 8, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _transactionFormHero(
                      title: existing == null
                          ? 'انتقال بین حساب‌ها'
                          : 'ویرایش انتقال',
                      subtitle: 'جابجایی امن وجه میان حساب‌های شما',
                      icon: Icons.swap_horiz_rounded,
                      color: const Color(0xFFE5A443),
                    ),
                    const SizedBox(height: 18),
                    _transactionDateField(transactionDate, () async {
                      final picked =
                          await _showJalaliDatePicker(transactionDate);
                      if (picked != null) {
                        setSheet(() => transactionDate = DateTime(
                            picked.year, picked.month, picked.day, 12));
                      }
                    }),
                    const SizedBox(height: 12),
                    RecentAccountPicker(
                      key: const ValueKey('transfer-source-account'),
                      accounts: assets,
                      selectedId: fromId,
                      label: 'حساب مبدأ (برداشت از)',
                      onChanged: (value) {
                        setSheet(() {
                          fromId = value;
                          if (toId == fromId) {
                            toId = assets.firstWhere(
                              (a) => a['id'] != fromId,
                            )['id'] as int;
                          }
                        });
                      },
                    ),
                    if (assets.firstWhere(
                            (a) => a['id'] == fromId)['linked_goal_title'] !=
                        null)
                      Card(
                        color: Theme.of(ctx)
                            .colorScheme
                            .errorContainer
                            .withValues(alpha: .35),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(children: [
                            Icon(Icons.shield_outlined,
                                color: Theme.of(ctx).colorScheme.error),
                            const SizedBox(width: 9),
                            Expanded(
                                child: Text(
                              'این حساب به هدف «${assets.firstWhere((a) => a['id'] == fromId)['linked_goal_title']}» متصل است. انتقال از آن، برداشت از هدف محسوب و در تاریخچه ثبت می‌شود.',
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w700),
                            )),
                          ]),
                        ),
                      ),
                    const SizedBox(height: 12),
                    RecentAccountPicker(
                      key: ValueKey('transfer-destination-$fromId-$toId'),
                      accounts: assets.where((a) => a['id'] != fromId).toList(),
                      selectedId: toId,
                      label: 'حساب مقصد (واریز به)',
                      onChanged: (value) => setSheet(() => toId = value),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: title,
                      decoration: const InputDecoration(
                        labelText: 'شرح انتقال (اختیاری)',
                        border: OutlineInputBorder(),
                      ),
                      validator: (_) => null,
                    ),
                    const SizedBox(height: 12),
                    AmountCalculatorField(
                      controller: amount,
                      label: 'مبلغ انتقال به ریال',
                      validator: (v) => _parseAmount(v ?? '') <= 0
                          ? 'مبلغ معتبر وارد کنید'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    AmountCalculatorField(
                      controller: fee,
                      label: 'کارمزد بانکی (اختیاری)',
                      validator: (v) {
                        final value = _parseAmount(v ?? '');
                        if (value < 0) return 'کارمزد معتبر وارد کنید';
                        return null;
                      },
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: isSaving
                          ? null
                          : () async {
                              if (isSaving ||
                                  !formKey.currentState!.validate()) {
                                return;
                              }
                              final linkedGoalTitle = await DarmaDatabase
                                  .instance
                                  .getFinancialGoalTitleForAccount(fromId);
                              if (!ctx.mounted) return;
                              if (linkedGoalTitle != null) {
                                final approved = await showDialog<bool>(
                                  context: ctx,
                                  builder: (dialogContext) => AlertDialog(
                                    title: const Text('تأیید برداشت از هدف'),
                                    content: Text(
                                      'حساب مبدأ به هدف «$linkedGoalTitle» متصل است. این انتقال مانده هدف را کاهش می‌دهد و در تاریخچه برداشت ثبت می‌شود. ادامه می‌دهید؟',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, false),
                                        child: const Text('انصراف'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, true),
                                        child:
                                            const Text('تأیید برداشت و انتقال'),
                                      ),
                                    ],
                                  ),
                                );
                                if (approved != true) return;
                              }
                              setSheet(() => isSaving = true);
                              try {
                                final feeValue = _parseAmount(fee.text);
                                if (existing == null) {
                                  await DarmaDatabase.instance.addTransfer(
                                    title: title.text.trim().isEmpty ? 'انتقال وجه' : title.text.trim(),
                                    amount: _parseAmount(amount.text),
                                    fromAccountId: fromId,
                                    toAccountId: toId,
                                    fee: feeValue,
                                    transactionDate: transactionDate,
                                  );
                                } else {
                                  await DarmaDatabase.instance.updateTransfer(
                                    transactionId: existing['id'] as int,
                                    title: title.text.trim().isEmpty ? 'انتقال وجه' : title.text.trim(),
                                    amount: _parseAmount(amount.text),
                                    fromAccountId: fromId,
                                    toAccountId: toId,
                                    fee: feeValue,
                                    transactionDate: transactionDate,
                                  );
                                }
                                if (ctx.mounted) Navigator.pop(ctx, true);
                              } catch (error) {
                                if (ctx.mounted) {
                                  setSheet(() => isSaving = false);
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                      content: Text(error
                                          .toString()
                                          .replaceFirst('Exception: ', '')),
                                    ),
                                  );
                                }
                              }
                            },
                      icon: const Icon(Icons.sync_alt),
                      label: isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(existing == null
                              ? 'ثبت انتقال'
                              : 'ذخیره تغییرات'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    title.dispose();
    amount.dispose();
    fee.dispose();
    if (result == true) await _refresh();
  }

  Future<void> _newTransaction(
      {String? kind, Map<String, Object?>? existing}) async {
    String selected = kind ?? (existing?['kind'] as String? ?? 'expense');
    if (selected == 'transfer') selected = 'expense';
    final accounts = await DarmaDatabase.instance.getAccountSummaries();
    final financialAccounts =
        (await DarmaDatabase.instance.getTransactionAccounts('asset'))
            .where((a) {
      final isLeaf = (a['child_count'] as num).toInt() == 0;
      final kind = a['account_kind'] as String?;
      final legacyFinancial = const {
        'کیف پول نقدی',
        'حساب بانکی',
        'کیف پول الکترونیکی',
      }.contains(a['name']);
      return isLeaf && (kind != null || legacyFinancial);
    }).toList();
    if (financialAccounts.isEmpty) {
      _notice(
          'ابتدا یک حساب بانکی، صندوق یا کیف پول در بخش تعاریف ایجاد کنید.');
      return;
    }
    int selectedFinancialAccountId =
        existing?['financial_account_id'] as int? ??
            financialAccounts.first['id'] as int;
    if (!financialAccounts.any((a) => a['id'] == selectedFinancialAccountId)) {
      selectedFinancialAccountId = financialAccounts.first['id'] as int;
    }
    List<Map<String, Object?>> categoryAccounts(String type) => accounts
        .where((a) => a['type'] == type && a['parent_id'] == a['root_id'])
        .toList();
    final initialMains = categoryAccounts(selected);
    if (initialMains.isEmpty) {
      _notice('ابتدا برای این سرفصل یک حساب معین تعریف کنید.');
      return;
    }

    final oldCategoryId = existing?['category_account_id'] as int?;
    final oldCategoryMatches = oldCategoryId == null
        ? <Map<String, Object?>>[]
        : accounts.where((a) => a['id'] == oldCategoryId).toList();
    final oldCategory =
        oldCategoryMatches.isEmpty ? null : oldCategoryMatches.first;

    int selectedMainId = oldCategory == null
        ? initialMains.first['id'] as int
        : (oldCategory['parent_id'] == oldCategory['root_id']
            ? oldCategory['id'] as int
            : oldCategory['parent_id'] as int);

    List<Map<String, Object?>> detailsFor(int mainId) => accounts
        .where((a) => a['type'] == selected && a['parent_id'] == mainId)
        .toList();

    int? selectedDetailId = oldCategory != null &&
            oldCategory['parent_id'] != oldCategory['root_id']
        ? oldCategoryId
        : (detailsFor(selectedMainId).isEmpty
            ? null
            : detailsFor(selectedMainId).first['id'] as int);

    final title =
        TextEditingController(text: existing?['title'] as String? ?? '');
    final amount = TextEditingController(
      text: existing == null ? '' : formatPersianNumber(existing['amount']),
    );
    final fee = TextEditingController(
      text: existing == null
          ? ''
          : formatPersianNumber((existing['fee'] as num?)?.toInt() ?? 0),
    );
    final formKey = GlobalKey<FormState>();
    var transactionDate =
        DateTime.tryParse(existing?['created_at'] as String? ?? '')
                ?.toLocal() ??
            DateTime.now();
    transactionDate = DateTime(
        transactionDate.year, transactionDate.month, transactionDate.day, 12);
    var isSaving = false;
    var entryMode = 'standard';
    final people = await DarmaDatabase.instance.getPeople();
    int? selectedPersonId = people.isEmpty ? null : people.first['id'] as int;
    if (!mounted) return;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final selectedCategoryId = selectedDetailId ?? selectedMainId;
          return Directionality(
            textDirection: ui.TextDirection.rtl,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  20, 8, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _transactionFormHero(
                        title: existing == null
                            ? (selected == 'income'
                                ? 'ثبت دریافت'
                                : 'ثبت پرداخت')
                            : (selected == 'income'
                                ? 'ویرایش دریافت'
                                : 'ویرایش پرداخت'),
                        subtitle: selected == 'income'
                            ? 'ثبت دقیق ورودی‌های مالی شما'
                            : 'مدیریت پرداخت‌ها و هزینه‌ها',
                        icon: selected == 'income'
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                        color: selected == 'income'
                            ? const Color(0xFF2EAD83)
                            : const Color(0xFFE16B70),
                      ),
                      const SizedBox(height: 18),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                              value: 'income',
                              label: Text('دریافت'),
                              icon: Icon(Icons.south_west)),
                          ButtonSegment(
                              value: 'expense',
                              label: Text('پرداخت'),
                              icon: Icon(Icons.north_east)),
                        ],
                        selected: {selected},
                        onSelectionChanged: (v) {
                          setSheet(() {
                            selected = v.first;
                            final nextMains = categoryAccounts(selected);
                            selectedMainId = nextMains.first['id'] as int;
                            final nextDetails = detailsFor(selectedMainId);
                            selectedDetailId = nextDetails.isEmpty
                                ? null
                                : nextDetails.first['id'] as int;
                          });
                        },
                      ),
                      if (existing == null) ...[
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          key: ValueKey('entry-mode-$selected-$entryMode'),
                          initialValue: entryMode,
                          decoration: InputDecoration(
                            labelText: selected == 'income'
                                ? 'نوع دریافت'
                                : 'نوع پرداخت',
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'standard',
                              child: Text(selected == 'income'
                                  ? 'دریافت عادی'
                                  : 'پرداخت عادی'),
                            ),
                            DropdownMenuItem(
                              value: 'person',
                              child: Text(selected == 'income'
                                  ? 'قرض گرفتن'
                                  : 'قرض دادن'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value == 'person' && people.isEmpty) {
                              _notice(
                                  'ابتدا از بخش اشخاص، یک شخص فعال تعریف کنید.');
                              return;
                            }
                            setSheet(() => entryMode = value ?? 'standard');
                          },
                        ),
                      ],
                      const SizedBox(height: 14),
                      _transactionDateField(transactionDate, () async {
                        final picked =
                            await _showJalaliDatePicker(transactionDate);
                        if (picked != null) {
                          setSheet(() => transactionDate = DateTime(
                              picked.year, picked.month, picked.day, 12));
                        }
                      }),
                      const SizedBox(height: 14),
                      RecentAccountPicker(
                        accounts: financialAccounts,
                        selectedId: selectedFinancialAccountId,
                        label: selected == 'income'
                            ? 'واریز به حساب'
                            : 'پرداخت از حساب',
                        onChanged: (value) =>
                            setSheet(() => selectedFinancialAccountId = value),
                      ),
                      if (entryMode == 'person') ...[
                        const SizedBox(height: 14),
                        DropdownButtonFormField<int>(
                          key: ValueKey('person-$selectedPersonId'),
                          initialValue: selectedPersonId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'شخص',
                            helperText: selected == 'income'
                                ? 'قرض گرفتن از این شخص ثبت می‌شود.'
                                : 'قرض دادن به این شخص ثبت می‌شود.',
                            border: const OutlineInputBorder(),
                          ),
                          items: people
                              .map((person) => DropdownMenuItem<int>(
                                    value: person['id'] as int,
                                    child: Text(person['full_name'] as String,
                                        overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (value) =>
                              setSheet(() => selectedPersonId = value),
                          validator: (value) =>
                              entryMode == 'person' && value == null
                                  ? 'شخص را انتخاب کنید'
                                  : null,
                        ),
                      ],
                      if (entryMode == 'standard') ...[
                        const SizedBox(height: 14),
                        AccountPurposePicker(
                          key: ValueKey('purpose-$selectedMainId-$selectedDetailId'),
                          accounts: accounts
                              .where((a) => a['type'] == selected && a['parent_id'] != null && a['parent_id'] != a['id'])
                              .toList(),
                          selectedId: selectedCategoryId,
                          label: 'بابت',
                          onChanged: (accountId) {
                            final account = accounts.firstWhere(
                              (a) => a['id'] == accountId,
                            );
                            setSheet(() {
                              if (account['parent_id'] == account['root_id']) {
                                selectedMainId = accountId;
                                selectedDetailId = null;
                              } else {
                                selectedMainId = account['parent_id'] as int;
                                selectedDetailId = accountId;
                              }
                            });
                          },
                        ),
                      ],
                      AmountCalculatorField(
                        controller: amount,
                        label: 'مبلغ به ریال',
                        validator: (v) => _parseAmount(v ?? '') <= 0
                            ? 'مبلغ معتبر وارد کنید'
                            : null,
                      ),
                      if (selected == 'expense' && entryMode == 'standard') ...[
                        const SizedBox(height: 12),
                        AmountCalculatorField(
                          controller: fee,
                          label: 'کارمزد بانکی (اختیاری)',
                          validator: (v) {
                            final value = _parseAmount(v ?? '');
                            if (value < 0) return 'کارمزد معتبر وارد کنید';
                            return null;
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: title,
                        decoration: InputDecoration(
                          labelText: entryMode == 'person'
                              ? 'شرح یا یادداشت (اختیاری)'
                              : 'شرح تراکنش (اختیاری)',
                          border: const OutlineInputBorder(),
                        ),
                        validator: (_) => null,
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                if (isSaving ||
                                    !formKey.currentState!.validate() ||
                                    (entryMode == 'person' &&
                                        selectedPersonId == null)) {
                                  return;
                                }
                                if (selected == 'expense') {
                                  final linkedGoalTitle = await DarmaDatabase
                                      .instance
                                      .getFinancialGoalTitleForAccount(
                                          selectedFinancialAccountId);
                                  if (!ctx.mounted) return;
                                  if (linkedGoalTitle != null) {
                                    final approved = await showDialog<bool>(
                                      context: ctx,
                                      builder: (dialogContext) => AlertDialog(
                                        title:
                                            const Text('تأیید برداشت از هدف'),
                                        content: Text(
                                          'حساب انتخاب‌شده به هدف «$linkedGoalTitle» متصل است. این پرداخت از موجودی هدف کم می‌کند و در تاریخچه برداشت ثبت می‌شود. ادامه می‌دهید؟',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                                dialogContext, false),
                                            child: const Text('انصراف'),
                                          ),
                                          FilledButton(
                                            onPressed: () => Navigator.pop(
                                                dialogContext, true),
                                            child: const Text('تأیید برداشت'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (approved != true) return;
                                  }
                                }
                                setSheet(() => isSaving = true);
                                try {
                                  if (entryMode == 'person') {
                                    final personId = selectedPersonId;
                                    if (personId == null) {
                                      throw StateError('شخص را انتخاب کنید');
                                    }
                                    await DarmaDatabase.instance
                                        .addPersonCashTransaction(
                                      personId: personId,
                                      direction: selected == 'income'
                                          ? 'receipt'
                                          : 'payment',
                                      amount: _parseAmount(amount.text),
                                      financialAccountId:
                                          selectedFinancialAccountId,
                                      transactionDate: transactionDate,
                                      note: title.text.trim().isEmpty
                                          ? null
                                          : title.text.trim(),
                                    );
                                  } else {
                                    final feeValue = selected == 'expense'
                                        ? _parseAmount(fee.text)
                                        : 0;
                                    if (existing == null) {
                                      await DarmaDatabase.instance
                                          .addSimpleTransaction(
                                        title: title.text.trim().isEmpty ? (selected == 'income' ? 'دریافت' : 'پرداخت') : title.text.trim(),
                                        amount: _parseAmount(amount.text),
                                        kind: selected,
                                        categoryAccountId: selectedCategoryId,
                                        financialAccountId:
                                            selectedFinancialAccountId,
                                        fee: feeValue,
                                        transactionDate: transactionDate,
                                      );
                                    } else {
                                      await DarmaDatabase.instance
                                          .updateSimpleTransaction(
                                        transactionId: existing['id'] as int,
                                        title: title.text.trim().isEmpty ? (selected == 'income' ? 'دریافت' : 'پرداخت') : title.text.trim(),
                                        amount: _parseAmount(amount.text),
                                        kind: selected,
                                        categoryAccountId: selectedCategoryId,
                                        financialAccountId:
                                            selectedFinancialAccountId,
                                        fee: feeValue,
                                        transactionDate: transactionDate,
                                      );
                                    }
                                  }
                                  if (ctx.mounted) Navigator.pop(ctx, true);
                                } catch (error) {
                                  if (ctx.mounted) {
                                    setSheet(() => isSaving = false);
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(
                                        content: Text(error
                                            .toString()
                                            .replaceFirst('Exception: ', '')),
                                      ),
                                    );
                                  }
                                }
                              },
                        child: isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(entryMode == 'person'
                                ? (selected == 'income'
                                    ? 'ثبت دریافت از شخص'
                                    : 'ثبت پرداخت به شخص')
                                : existing == null
                                    ? 'ثبت تراکنش'
                                    : 'ذخیره تغییرات'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    title.dispose();
    amount.dispose();
    fee.dispose();
    if (result == true) await _refresh();
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class _DarmaCardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(24),
      ),
    );
    final gold = const Color(0xFFD6B36A);
    final teal = const Color(0xFF35B7B0);
    final softGold = Paint()
      ..color = gold.withValues(alpha: .13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;
    final softTeal = Paint()
      ..color = teal.withValues(alpha: .10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final fillGold = Paint()..color = gold.withValues(alpha: .075);

    // Interlocking orbital arcs create a subtle, bespoke financial motif.
    canvas.drawCircle(
      Offset(size.width * .10, size.height * .05),
      size.height * .82,
      softGold,
    );
    canvas.drawCircle(
      Offset(size.width * .10, size.height * .05),
      size.height * .62,
      softTeal,
    );
    canvas.drawCircle(
      Offset(size.width * .91, size.height * .94),
      size.height * .72,
      softGold,
    );
    canvas.drawCircle(
      Offset(size.width * .91, size.height * .94),
      size.height * .49,
      softTeal,
    );

    final path = Path()
      ..moveTo(size.width * .47, 0)
      ..cubicTo(
        size.width * .66,
        size.height * .20,
        size.width * .36,
        size.height * .58,
        size.width * .58,
        size.height,
      );
    canvas.drawPath(path, softTeal);

    final diagonal = Path()
      ..moveTo(size.width * .70, 0)
      ..lineTo(size.width, size.height * .34)
      ..moveTo(size.width * .77, 0)
      ..lineTo(size.width, size.height * .25);
    canvas.drawPath(diagonal, softGold);

    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(
        Offset(size.width * (.70 + i * .045), size.height * (.68 - i * .055)),
        i.isEven ? 2.1 : 1.35,
        fillGold,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DarmaCardPainter oldDelegate) => false;
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(text,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      );
}
