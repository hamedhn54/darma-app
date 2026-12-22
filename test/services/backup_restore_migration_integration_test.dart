import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:darma/data/darma_database.dart';
import 'package:darma/services/backup_restore_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'restores a real version 23 database, migrates it to current schema, and preserves data',
    () async {
      SharedPreferences.setMockInitialValues({});
      final root = await getDatabasesPath();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final testDirectory = Directory(p.join(root, 'backup_restore_$stamp'));
      await testDirectory.create(recursive: true);
      final sourcePath = p.join(testDirectory.path, 'legacy_source.db');
      final targetPath = p.join(testDirectory.path, 'restore_target.db');
      final sourceDatabase =
          DarmaDatabase.forTesting(databasePath: sourcePath);
      final targetDatabase =
          DarmaDatabase.forTesting(databasePath: targetPath);

      addTearDown(() async {
        await sourceDatabase.closeForMaintenance();
        await targetDatabase.closeForMaintenance();
        if (await testDirectory.exists()) {
          await testDirectory.delete(recursive: true);
        }
      });

      final source = await sourceDatabase.database;
      await source.insert('journal_transactions', {
        'title': 'تراکنش بازیابی‌شده نسخه ۲۳',
        'amount': 125000,
        'fee': 0,
        'kind': 'income',
        'transaction_type': 'standard',
        'note': 'legacy backup integration test',
        'created_at': DateTime(2026, 11, 20).toIso8601String(),
      });

      // Reconstruct the relevant v23 schema boundary: v24 introduced
      // credit_platforms.credit_limit and v25 introduced finance indexes.
      await source.execute('ALTER TABLE credit_platforms DROP COLUMN credit_limit');
      await source.execute(
        'DROP INDEX IF EXISTS idx_loan_installments_loan_status_due',
      );
      await source.execute(
        'DROP INDEX IF EXISTS idx_loan_installments_status_due_loan',
      );
      await source.execute(
        'DROP INDEX IF EXISTS idx_credit_installments_purchase_paid',
      );
      await source.execute(
        'DROP INDEX IF EXISTS idx_credit_installments_status_due_purchase',
      );
      await source.execute('PRAGMA user_version = 23');
      await sourceDatabase.closeForMaintenance();

      final target = await targetDatabase.database;
      await target.insert('journal_transactions', {
        'title': 'این رکورد باید با بازیابی جایگزین شود',
        'amount': 99000,
        'fee': 0,
        'kind': 'expense',
        'transaction_type': 'standard',
        'note': 'pre-restore target marker',
        'created_at': DateTime(2026, 12, 1).toIso8601String(),
      });
      await targetDatabase.closeForMaintenance();

      final databaseBytes = await File(sourcePath).readAsBytes();
      final archive = Archive();
      archive.addFile(ArchiveFile(
        'database/darma.db',
        databaseBytes.length,
        databaseBytes,
      ));
      final manifest = <String, Object?>{
        'format': 'DARMA_BACKUP',
        'format_version': BackupArchiveCodec.formatVersion,
        'database_version': 23,
        'created_at': '2026-11-20T00:00:00Z',
        'files': [
          {
            'path': 'database/darma.db',
            'size': databaseBytes.length,
            'sha256': sha256.convert(databaseBytes).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(ArchiveFile(
        'manifest.json',
        manifestBytes.length,
        manifestBytes,
      ));
      final backupBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final service =
          BackupRestoreService.forTesting(database: targetDatabase);

      final mismatchedArchive = Archive();
      mismatchedArchive.addFile(ArchiveFile(
        'database/darma.db',
        databaseBytes.length,
        databaseBytes,
      ));
      final mismatchedManifest = Map<String, Object?>.from(manifest)
        ..['database_version'] = 24;
      final mismatchedManifestBytes =
          utf8.encode(jsonEncode(mismatchedManifest));
      mismatchedArchive.addFile(ArchiveFile(
        'manifest.json',
        mismatchedManifestBytes.length,
        mismatchedManifestBytes,
      ));
      await expectLater(
        service.inspectBackup(
          Uint8List.fromList(ZipEncoder().encode(mismatchedArchive)),
        ),
        throwsFormatException,
      );

      final summary = await service.inspectBackup(backupBytes);
      expect(summary['database_version'], 23);

      await service.restoreBackup(backupBytes);

      final restored = await targetDatabase.database;
      expect(
        Sqflite.firstIntValue(
          await restored.rawQuery('PRAGMA user_version'),
        ),
        DarmaDatabase.currentVersion,
      );

      final restoredRows = await restored.query(
        'journal_transactions',
        where: 'title = ?',
        whereArgs: ['تراکنش بازیابی‌شده نسخه ۲۳'],
      );
      expect(restoredRows, hasLength(1));
      expect(restoredRows.single['amount'], 125000);

      final replacedRows = await restored.query(
        'journal_transactions',
        where: 'title = ?',
        whereArgs: ['این رکورد باید با بازیابی جایگزین شود'],
      );
      expect(replacedRows, isEmpty);

      final platformColumns = await restored.rawQuery(
        'PRAGMA table_info(credit_platforms)',
      );
      expect(
        platformColumns.any((column) => column['name'] == 'credit_limit'),
        isTrue,
      );

      final indexes = await restored.rawQuery(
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

      final integrity = await restored.rawQuery('PRAGMA integrity_check');
      expect(integrity, isNotEmpty);
      expect(integrity.first.values.first, 'ok');
      expect(
        await restored.rawQuery('PRAGMA foreign_key_check'),
        isEmpty,
      );
    },
  );
}
