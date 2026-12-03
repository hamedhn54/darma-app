import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/backup_restore_service.dart';

class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({super.key});

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  bool _busy = false;
  String? _lastBackup;

  @override
  void initState() {
    super.initState();
    _loadLastBackup();
  }

  Future<void> _loadLastBackup() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() => _lastBackup = prefs.getString('last_backup_at'));
    }
  }

  String _dateLabel(String? raw) {
    if (raw == null) return 'هنوز پشتیبانی تهیه نشده است';
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return 'نامشخص';
    return DateFormat('yyyy/MM/dd  HH:mm').format(date);
  }

  String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes بایت';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} کیلوبایت';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} مگابایت';
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createBackup() async {
    setState(() => _busy = true);
    try {
      final bytes = await BackupRestoreService.instance.createBackup();
      final now = DateTime.now();
      final stamp = DateFormat('yyyyMMdd_HHmm').format(now);
      final saved = await FilePicker.saveFile(
        dialogTitle: 'ذخیره نسخه پشتیبان دارما',
        fileName: 'DARMA_Backup_$stamp.darma',
        bytes: bytes,
      );
      if (saved == null) {
        _notice('ذخیره فایل پشتیبان لغو شد');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_backup_at', now.toIso8601String());
      if (mounted) setState(() => _lastBackup = now.toIso8601String());
      _notice('فایل پشتیبان با موفقیت ذخیره شد • ${_sizeLabel(bytes.length)}');
    } catch (error) {
      _notice('تهیه پشتیبان ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    try {
      final result = await FilePicker.pickFile(
        dialogTitle: 'انتخاب فایل پشتیبان دارما',
        type: FileType.custom,
        allowedExtensions: const ['darma'],
      );
      if (result == null) return;
      final bytes = await result.readAsBytes();
      if (bytes.isEmpty) {
        _notice('خواندن فایل انتخاب‌شده ممکن نشد');
        return;
      }
      setState(() => _busy = true);
      final summary = await BackupRestoreService.instance.inspectBackup(bytes);
      if (!mounted) return;
      final createdAt = _dateLabel(summary['created_at'] as String?);
      final fileCount = summary['file_count'] as int? ?? 0;
      final attachmentCount = summary['attachment_count'] as int? ?? 0;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تأیید بازیابی اطلاعات'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'با ادامه، اطلاعات فعلی برنامه با محتوای نسخه پشتیبان جایگزین می‌شود.'),
              const SizedBox(height: 14),
              _detail('تاریخ پشتیبان', createdAt),
              _detail('تعداد فایل‌ها', fileCount.toString()),
              _detail('پیوست‌ها و رسیدها', attachmentCount.toString()),
              _detail('حجم فایل', _sizeLabel(summary['size'] as int? ?? 0)),
              const SizedBox(height: 10),
              Text(
                'قبل از ادامه، مطمئن شوید این نسخه پشتیبان متعلق به اطلاعات موردنظر شماست.',
                style: TextStyle(
                    color: Theme.of(dialogContext).colorScheme.error,
                    fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('جایگزینی و بازیابی'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await BackupRestoreService.instance.restoreBackup(bytes);
      _notice('بازیابی اطلاعات با موفقیت انجام شد');
    } catch (error) {
      _notice('بازیابی انجام نشد و اطلاعات قبلی حفظ شد: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetUserData() async {
    final confirmation = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('بازنشانی کامل اطلاعات'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'تمام اطلاعاتی که در دارما وارد کرده‌اید حذف می‌شود؛ از جمله حساب‌های شخصی، تراکنش‌ها، اشخاص، وام‌ها، اقساط، خریدهای اعتباری، بودجه‌ها، اهداف، رویدادها، صندوق پیامک بانکی و پیوست‌ها.',
                style: TextStyle(height: 1.7),
              ),
              const SizedBox(height: 10),
              const Text(
                'حساب‌ها و اطلاعات پیش‌فرض خود برنامه حفظ و دوباره ایجاد می‌شوند. این عملیات قابل بازگشت نیست؛ در صورت نیاز ابتدا پشتیبان بگیرید.',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: confirmation,
                autofocus: true,
                onChanged: (_) => setDialogState(() {}),
                decoration: const InputDecoration(
                  labelText: 'برای تأیید عبارت «حذف اطلاعات» را وارد کنید',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: confirmation.text.trim() == 'حذف اطلاعات'
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('حذف کامل اطلاعات'),
            ),
          ],
        ),
      ),
    );
    confirmation.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await BackupRestoreService.instance.resetUserData();
      if (mounted) {
        setState(() => _lastBackup = null);
        _notice(
            'اطلاعات کاربر پاک شد و داده‌های پیش‌فرض دارما دوباره ایجاد شدند.');
      }
    } catch (error) {
      _notice('بازنشانی کامل نشد: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 112,
                child: Text(label,
                    style: const TextStyle(fontSize: 12, color: Colors.grey))),
            Expanded(
                child: Text(value,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700))),
          ],
        ),
      );

  Widget _feature(IconData icon, String title, String subtitle) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 13)),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 11,
                          height: 1.6,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('پشتیبان‌گیری و بازیابی')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 23,
                            backgroundColor:
                                scheme.primary.withValues(alpha: .13),
                            child: Icon(Icons.shield_outlined,
                                color: scheme.primary, size: 25),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('امنیت اطلاعات مالی',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16)),
                                SizedBox(height: 4),
                                Text(
                                    'نسخه پشتیبان فقط روی دستگاه یا محل ذخیره انتخابی شما نگهداری می‌شود.',
                                    style:
                                        TextStyle(fontSize: 11, height: 1.6)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 25),
                      _feature(Icons.storage_rounded, 'پایگاه داده کامل',
                          'حساب‌ها، اسناد حسابداری، تراکنش‌ها، وام‌ها، خریدهای اعتباری، بودجه‌ها و سوابق مغایرت بانکی'),
                      _feature(Icons.attach_file_rounded, 'پیوست‌ها و رسیدها',
                          'فایل‌های ضمیمه پرداخت اقساط و خریدهای اعتباری نیز همراه اطلاعات ذخیره می‌شوند'),
                      _feature(
                          Icons.verified_user_outlined,
                          'اعتبارسنجی پیش از بازیابی',
                          'ساختار فایل، نسخه پایگاه داده و صحت محتوای فایل‌ها قبل از جایگزینی بررسی می‌شود'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('تهیه نسخه پشتیبان',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 7),
                      const Text(
                          'یک فایل مستقل با پسوند .darma بسازید و در حافظه گوشی یا فضای امن دلخواه ذخیره کنید.',
                          style: TextStyle(fontSize: 12, height: 1.7)),
                      const SizedBox(height: 13),
                      FilledButton.icon(
                        onPressed: _busy ? null : _createBackup,
                        icon: const Icon(Icons.save_alt_rounded),
                        label: const Text('ساخت و ذخیره پشتیبان'),
                      ),
                      const SizedBox(height: 7),
                      Text('آخرین پشتیبان: ${_dateLabel(_lastBackup)}',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('بازیابی نسخه پشتیبان',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 7),
                      const Text(
                          'فایل پشتیبان قبلی را انتخاب کنید. ابتدا محتوا بررسی می‌شود و فقط پس از تأیید شما عملیات جایگزینی آغاز خواهد شد.',
                          style: TextStyle(fontSize: 12, height: 1.7)),
                      const SizedBox(height: 13),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _restoreBackup,
                        icon: const Icon(Icons.settings_backup_restore_rounded),
                        label: const Text('انتخاب فایل و بازیابی'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                color: scheme.errorContainer.withValues(alpha: .28),
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.delete_forever_outlined,
                              color: scheme.error),
                          const SizedBox(width: 9),
                          const Expanded(
                            child: Text('ریست کردن اطلاعات برنامه',
                                style: TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'تمام اطلاعات واردشده توسط شما پاک می‌شود و فقط حساب‌ها و اطلاعات پیش‌فرض دارما باقی می‌ماند.',
                        style: TextStyle(fontSize: 12, height: 1.7),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : _resetUserData,
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: const Text('ریست کامل اطلاعات'),
                        style: FilledButton.styleFrom(
                          foregroundColor: scheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_open_outlined, color: scheme.tertiary),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text(
                          'نکته امنیتی: فایل پشتیبان در این نسخه رمزگذاری با گذرواژه ندارد. آن را در حافظه یا فضای ذخیره‌سازی امن نگهداری کنید و در اختیار افراد غیرمجاز قرار ندهید.',
                          style: TextStyle(fontSize: 11, height: 1.7)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: scheme.error),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text(
                          'بازیابی، اطلاعات فعلی را با اطلاعات فایل انتخابی جایگزین می‌کند. پیش از بازیابی، یک پشتیبان تازه از وضعیت فعلی تهیه کنید.',
                          style: TextStyle(fontSize: 11, height: 1.7)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: .28),
                child: const Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}
