import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/darma_database.dart';
import 'loan_notification_service.dart';
import 'bank_sms_service.dart';

class BackupArchiveData {
  const BackupArchiveData({required this.files, required this.manifest});
  final Map<String, Uint8List> files;
  final Map<String, Object?> manifest;
}

class BackupArchiveCodec {
  static const formatVersion = 1;
  static const databaseVersion = DarmaDatabase.currentVersion;
  static const _manifestPath = 'manifest.json';

  static Uint8List encode(Map<String, Uint8List> files) {
    if (!files.containsKey('database/darma.db')) {
      throw const FormatException('فایل پایگاه داده در پشتیبان وجود ندارد');
    }
    final entries = <Map<String, Object?>>[];
    final archive = Archive();
    final sortedPaths = files.keys.toList()..sort();
    for (final path in sortedPaths) {
      _validatePath(path);
      final bytes = files[path]!;
      entries.add({
        'path': path,
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      });
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }
    final manifest = <String, Object?>{
      'format': 'DARMA_BACKUP',
      'format_version': formatVersion,
      'database_version': databaseVersion,
      'app_version': '0.9.1+10',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'files': entries,
    };
    final manifestBytes = utf8.encode(jsonEncode(manifest));
    archive.addFile(
        ArchiveFile(_manifestPath, manifestBytes.length, manifestBytes));
    final encoded = ZipEncoder().encode(archive);
    if (encoded.isEmpty) {
      throw StateError('ساخت فایل پشتیبان ناموفق بود');
    }
    if (encoded.length > 256 * 1024 * 1024) {
      throw StateError('حجم فایل پشتیبان از حد مجاز ۲۵۶ مگابایت بیشتر است');
    }
    return Uint8List.fromList(encoded);
  }

  static BackupArchiveData decode(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 256 * 1024 * 1024) {
      throw const FormatException('حجم فایل پشتیبان نامعتبر است');
    }
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw FormatException(
          'فایل انتخاب‌شده یک آرشیو پشتیبان معتبر نیست: $error');
    }
    if (archive.files.length > 2005) {
      throw const FormatException('تعداد فایل‌های پشتیبان بیش از حد مجاز است');
    }
    final extracted = <String, Uint8List>{};
    var totalBytes = 0;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      _validatePath(file.name);
      if (file.name != _manifestPath &&
          !(file.name.startsWith('database/') ||
              file.name.startsWith('attachments/') ||
              file.name.startsWith('settings/'))) {
        throw FormatException('نوع فایل ناشناخته در پشتیبان: ${file.name}');
      }
      if (file.size > 512 * 1024 * 1024) {
        throw FormatException('حجم فایل بیش از حد مجاز است: ${file.name}');
      }
      if (extracted.containsKey(file.name)) {
        throw FormatException('مسیر تکراری در فایل پشتیبان: ${file.name}');
      }
      final content = file.readBytes() ?? Uint8List(0);
      totalBytes += content.length;
      if (totalBytes > 512 * 1024 * 1024) {
        throw const FormatException('حجم محتوای پشتیبان بیش از حد مجاز است');
      }
      extracted[file.name] = content;
    }
    final manifestBytes = extracted.remove(_manifestPath);
    if (manifestBytes == null) {
      throw const FormatException('فایل شناسنامه پشتیبان یافت نشد');
    }
    final decoded = jsonDecode(utf8.decode(manifestBytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != 'DARMA_BACKUP') {
      throw const FormatException('ساختار فایل پشتیبان معتبر نیست');
    }
    final formatVersion = decoded['format_version'];
    if (formatVersion != BackupArchiveCodec.formatVersion) {
      throw FormatException(
          'نسخه قالب پشتیبان پشتیبانی نمی‌شود: $formatVersion');
    }
    final dbVersion = decoded['database_version'];
    if (dbVersion is! int || dbVersion > databaseVersion || dbVersion < 14) {
      throw FormatException(
          'نسخه پایگاه داده این پشتیبان پشتیبانی نمی‌شود: $dbVersion');
    }
    final rawEntries = decoded['files'];
    if (rawEntries is! List || rawEntries.length != extracted.length) {
      throw const FormatException(
          'فهرست فایل‌های پشتیبان ناقص یا ناسازگار است');
    }
    final verifiedPaths = <String>{};
    for (final raw in rawEntries) {
      if (raw is! Map<String, dynamic>) {
        throw const FormatException(
            'اطلاعات یکی از فایل‌های پشتیبان نامعتبر است');
      }
      final path = raw['path'];
      final size = raw['size'];
      final digest = raw['sha256'];
      if (path is! String || size is! int || digest is! String) {
        throw const FormatException('مشخصات فایل پشتیبان ناقص است');
      }
      _validatePath(path);
      if (!verifiedPaths.add(path)) {
        throw FormatException('مسیر تکراری در شناسنامه پشتیبان: $path');
      }
      final content = extracted[path];
      if (content == null ||
          content.length != size ||
          sha256.convert(content).toString() != digest) {
        throw FormatException('اعتبارسنجی فایل پشتیبان ناموفق بود: $path');
      }
    }
    if (verifiedPaths.length != extracted.length ||
        !verifiedPaths.containsAll(extracted.keys)) {
      throw const FormatException('فهرست فایل‌ها با محتوای آرشیو مطابقت ندارد');
    }
    if (!extracted.containsKey('database/darma.db')) {
      throw const FormatException('پایگاه داده در فایل پشتیبان وجود ندارد');
    }
    return BackupArchiveData(
      files: extracted,
      manifest: Map<String, Object?>.from(decoded),
    );
  }

  static void _validatePath(String path) {
    if (path.isEmpty ||
        path.startsWith('/') ||
        path.contains(String.fromCharCode(92)) ||
        p.posix.normalize(path) != path ||
        path
            .split('/')
            .any((part) => part == '..' || part == '.' || part.isEmpty)) {
      throw FormatException('مسیر غیرمجاز در فایل پشتیبان: $path');
    }
  }
}

class BackupRestoreService {
  BackupRestoreService._({DarmaDatabase? database})
      : _database = database ?? DarmaDatabase.instance;

  static final instance = BackupRestoreService._();

  /// Creates an isolated service for backup/restore integration tests.
  factory BackupRestoreService.forTesting({required DarmaDatabase database}) {
    return BackupRestoreService._(database: database);
  }

  final DarmaDatabase _database;

  Future<Uint8List> createBackup() async {
    final dbPath = await _database.prepareForBackup();
    try {
      final databaseFile = File(dbPath);
      if (!await databaseFile.exists()) {
        throw StateError('فایل پایگاه داده دارما پیدا نشد');
      }
      final files = <String, Uint8List>{
        'database/darma.db': await databaseFile.readAsBytes(),
      };
      final attachmentDirectory = Directory(
        p.join(p.dirname(dbPath), 'loan_attachments'),
      );
      if (await attachmentDirectory.exists()) {
        await for (final entity
            in attachmentDirectory.list(recursive: true, followLinks: false)) {
          if (entity is Link) {
            throw StateError('پشتیبان‌گیری از پیوندهای فایل مجاز نیست');
          }
          if (entity is File) {
            final relative =
                p.relative(entity.path, from: attachmentDirectory.path);
            final archivePath =
                p.posix.join('attachments', p.posix.joinAll(p.split(relative)));
            files[archivePath] = await entity.readAsBytes();
          }
        }
      }
      final preferences = await SharedPreferences.getInstance();
      final settings = <String, Object?>{};
      for (final key in preferences.getKeys()) {
        if (key == 'last_backup_at') continue;
        settings[key] = preferences.get(key);
      }
      files['settings/preferences.json'] =
          Uint8List.fromList(utf8.encode(jsonEncode(settings)));
      return BackupArchiveCodec.encode(files);
    } finally {
      await _database.reopenAfterMaintenance();
    }
  }

  /// Creates at most one private local backup per calendar day.
  /// The seven newest automatic backups are retained.
  Future<File?> createAutomaticBackupIfDue({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final preferences = await SharedPreferences.getInstance();
    final previousRaw = preferences.getString('last_auto_backup_at');
    final previous = previousRaw == null ? null : DateTime.tryParse(previousRaw);
    if (previous != null &&
        previous.year == current.year &&
        previous.month == current.month &&
        previous.day == current.day) {
      return null;
    }

    final database = await _database.database;
    final backupDirectory =
        Directory(p.join(p.dirname(database.path), 'automatic_backups'));
    await backupDirectory.create(recursive: true);

    final bytes = await createBackup();
    final stamp = current.toUtc().toIso8601String().replaceAll(':', '-');
    final destination =
        File(p.join(backupDirectory.path, 'DARMA_Auto_$stamp.darma'));
    final temporary = File('${destination.path}.tmp');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(destination.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }

    await preferences.setString(
        'last_auto_backup_at', current.toIso8601String());
    await preferences.setString('last_backup_at', current.toIso8601String());

    final backups = <File>[];
    await for (final entity in backupDirectory.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.darma')) {
        backups.add(entity);
      }
    }
    backups.sort((a, b) => b.path.compareTo(a.path));
    for (final obsolete in backups.skip(7)) {
      await obsolete.delete();
    }
    return destination;
  }

  Future<Map<String, Object?>> inspectBackup(Uint8List bytes) async {
    final data = BackupArchiveCodec.decode(bytes);
    final actualDatabaseVersion =
        await _validateDatabase(data.files['database/darma.db']!);
    if (actualDatabaseVersion != data.manifest['database_version']) {
      throw const FormatException(
          'نسخه ثبت‌شده در شناسنامه پشتیبان با نسخه واقعی پایگاه داده مطابقت ندارد');
    }
    final attachmentCount =
        data.files.keys.where((path) => path.startsWith('attachments/')).length;
    return {
      'created_at': data.manifest['created_at'],
      'database_version': data.manifest['database_version'],
      'file_count': data.files.length,
      'attachment_count': attachmentCount,
      'size': bytes.length,
    };
  }

  Future<void> restoreBackup(Uint8List bytes) async {
    final data = BackupArchiveCodec.decode(bytes);
    final databaseBytes = data.files['database/darma.db']!;
    final actualDatabaseVersion = await _validateDatabase(databaseBytes);
    if (actualDatabaseVersion != data.manifest['database_version']) {
      throw const FormatException(
          'نسخه ثبت‌شده در شناسنامه پشتیبان با نسخه واقعی پایگاه داده مطابقت ندارد');
    }

    final preferences = await SharedPreferences.getInstance();
    final previousPreferences = <String, Object?>{};
    for (final key in preferences.getKeys()) {
      if (key == 'last_backup_at') continue;
      previousPreferences[key] = preferences.get(key);
    }
    final lastBackupAt = preferences.getString('last_backup_at');
    final settingsBytes = data.files['settings/preferences.json'];
    Map<String, Object?> restoredPreferences = {};
    if (settingsBytes != null) {
      final decodedSettings = jsonDecode(utf8.decode(settingsBytes));
      if (decodedSettings is! Map<String, dynamic>) {
        throw const FormatException('تنظیمات داخل فایل پشتیبان معتبر نیست');
      }
      restoredPreferences = Map<String, Object?>.from(decodedSettings);
    }

    final dbPath = await _database.prepareForBackup();
    final dbDirectory = Directory(p.dirname(dbPath));
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final staging =
        Directory(p.join(dbDirectory.path, '.darma_restore_$stamp'));
    final stagedDb = File(p.join(staging.path, 'darma.db'));
    final stagedAttachments =
        Directory(p.join(staging.path, 'loan_attachments'));
    final currentDb = File(dbPath);
    final currentAttachments =
        Directory(p.join(dbDirectory.path, 'loan_attachments'));
    final rollbackDb =
        File(p.join(dbDirectory.path, '.darma_rollback_$stamp.db'));
    final rollbackAttachments = Directory(
        p.join(dbDirectory.path, '.darma_rollback_attachments_$stamp'));
    var oldDbMoved = false;
    var oldAttachmentsMoved = false;
    var newDbMoved = false;
    var newAttachmentsMoved = false;

    try {
      await staging.create(recursive: true);
      await stagedDb.writeAsBytes(databaseBytes, flush: true);
      await stagedAttachments.create(recursive: true);
      for (final entry in data.files.entries) {
        if (!entry.key.startsWith('attachments/')) continue;
        final relative = entry.key.substring('attachments/'.length);
        final target =
            File(p.joinAll([stagedAttachments.path, ...relative.split('/')]));
        final normalized = p.normalize(target.path);
        if (!p.isWithin(stagedAttachments.path, normalized)) {
          throw const FormatException('مسیر پیوست خارج از پوشه مقصد است');
        }
        await target.parent.create(recursive: true);
        await target.writeAsBytes(entry.value, flush: true);
      }

      await _database.closeForMaintenance();
      if (await currentDb.exists()) {
        await currentDb.rename(rollbackDb.path);
        oldDbMoved = true;
      }
      if (await currentAttachments.exists()) {
        await currentAttachments.rename(rollbackAttachments.path);
        oldAttachmentsMoved = true;
      }
      await stagedDb.rename(dbPath);
      newDbMoved = true;
      if (await stagedAttachments.exists()) {
        await stagedAttachments.rename(currentAttachments.path);
        newAttachmentsMoved = true;
      }
      await _database.reopenAfterMaintenance();
      if (settingsBytes != null) {
        await preferences.clear();
      }
      for (final entry in restoredPreferences.entries) {
        final value = entry.value;
        if (value is String) {
          await preferences.setString(entry.key, value);
        } else if (value is bool) {
          await preferences.setBool(entry.key, value);
        } else if (value is int) {
          await preferences.setInt(entry.key, value);
        } else if (value is double) {
          await preferences.setDouble(entry.key, value);
        } else if (value is List) {
          await preferences.setStringList(entry.key, value.cast<String>());
        }
      }
      if (settingsBytes != null && lastBackupAt != null) {
        await preferences.setString('last_backup_at', lastBackupAt);
      }
      try {
        if (await rollbackDb.exists()) await rollbackDb.delete();
        if (await rollbackAttachments.exists()) {
          await rollbackAttachments.delete(recursive: true);
        }
      } catch (_) {
        // Keep the successful restore even if stale rollback files cannot be cleaned.
      }
    } catch (_) {
      await _database.closeForMaintenance();
      if (newAttachmentsMoved && await currentAttachments.exists()) {
        await currentAttachments.delete(recursive: true);
      }
      if (newDbMoved && await currentDb.exists()) {
        await currentDb.delete();
      }
      if (oldDbMoved && await rollbackDb.exists()) {
        await rollbackDb.rename(dbPath);
      }
      if (oldAttachmentsMoved && await rollbackAttachments.exists()) {
        await rollbackAttachments.rename(currentAttachments.path);
      }
      await _database.reopenAfterMaintenance();
      if (settingsBytes != null) {
        await preferences.clear();
      }
      for (final entry in previousPreferences.entries) {
        final value = entry.value;
        if (value is String) {
          await preferences.setString(entry.key, value);
        } else if (value is bool) {
          await preferences.setBool(entry.key, value);
        } else if (value is int) {
          await preferences.setInt(entry.key, value);
        } else if (value is double) {
          await preferences.setDouble(entry.key, value);
        } else if (value is List) {
          await preferences.setStringList(entry.key, value.cast<String>());
        }
      }
      if (settingsBytes != null && lastBackupAt != null) {
        await preferences.setString('last_backup_at', lastBackupAt);
      }
      rethrow;
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  /// Removes all user-entered financial data, attachments and per-record reminders.
  /// Built-in database schema and default accounts are recreated from the app template.
  Future<void> resetUserData() async {
    // Notification cleanup must never block data reset.
    try {
      await LoanNotificationService.instance.clearUserSchedules();
    } catch (_) {}

    // Clear pending bank SMS messages on a best-effort basis.
    try {
      await BankSmsService.instance.clearPendingMessages();
    } catch (_) {}

    // The database reset is essential and must report its own errors.
    await _database.resetToDefaults();

    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('last_backup_at');
    await preferences.remove('last_auto_backup_at');

    // Rebuild reminders without turning notification errors into reset failures.
    try {
      await LoanNotificationService.instance.syncAllReminders();
    } catch (_) {}
  }

  Future<int> _validateDatabase(Uint8List bytes) async {
    final root = await getDatabasesPath();
    await Directory(root).create(recursive: true);
    final temp = File(p.join(
        root, '.darma_validate_${DateTime.now().microsecondsSinceEpoch}.db'));
    try {
      await temp.writeAsBytes(bytes, flush: true);
      final db = await openDatabase(
        temp.path,
        readOnly: true,
        singleInstance: false,
      );
      try {
        final integrity = await db.rawQuery('PRAGMA integrity_check');
        if (integrity.length != 1 ||
            integrity.first.values.first != 'ok') {
          throw const FormatException('سلامت پایگاه داده پشتیبان تأیید نشد');
        }
        final foreignKeyErrors = await db.rawQuery('PRAGMA foreign_key_check');
        if (foreignKeyErrors.isNotEmpty) {
          throw const FormatException(
              'ارتباط‌های داخلی پایگاه داده پشتیبان معتبر نیستند');
        }
        final requiredTables = await db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('accounts', 'journal_transactions', 'journal_entries')");
        if (requiredTables.length != 3) {
          throw const FormatException(
              'ساختار اصلی پایگاه داده پشتیبان ناقص است');
        }
        final version =
            Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version'));
        if (version == null ||
            version < 14 ||
            version > BackupArchiveCodec.databaseVersion) {
          throw FormatException(
              'نسخه پایگاه داده داخل فایل پشتیبان با نسخه برنامه سازگار نیست: $version');
        }
        return version;
      } finally {
        await db.close();
      }
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
