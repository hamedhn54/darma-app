import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:darma/data/darma_database.dart';
import 'package:darma/services/backup_restore_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('creates one daily backup and retains only the seven newest', () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('darma_auto_backup_');
    final database = DarmaDatabase.forTesting(
      databasePath: p.join(directory.path, 'darma.db'),
    );
    final service = BackupRestoreService.forTesting(database: database);

    addTearDown(() async {
      await database.closeForMaintenance();
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    await database.database;
    final first = await service.createAutomaticBackupIfDue(
      now: DateTime(2026, 12, 1, 10),
    );
    expect(first, isNotNull);
    expect(await first!.exists(), isTrue);

    final duplicate = await service.createAutomaticBackupIfDue(
      now: DateTime(2026, 12, 1, 18),
    );
    expect(duplicate, isNull);

    for (var day = 2; day <= 9; day++) {
      final backup = await service.createAutomaticBackupIfDue(
        now: DateTime(2026, 12, day, 10),
      );
      expect(backup, isNotNull);
      expect(await backup!.exists(), isTrue);
    }

    final backupDirectory =
        Directory(p.join(directory.path, 'automatic_backups'));
    final files = await backupDirectory
        .list()
        .where((entity) => entity is File && entity.path.endsWith('.darma'))
        .toList();
    expect(files, hasLength(7));

    final newest = files.cast<File>().first;
    final summary = await service.inspectBackup(await newest.readAsBytes());
    expect(summary['database_version'], DarmaDatabase.currentVersion);
  });
}
