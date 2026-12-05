import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:darma/data/darma_database.dart';
import 'package:darma/services/backup_restore_service.dart';

void main() {
  group('BackupArchiveCodec', () {
    test('encodes and validates database plus attachments', () {
      final source = <String, Uint8List>{
        'database/darma.db': Uint8List.fromList([1, 2, 3, 4]),
        'attachments/receipt_1.jpg': Uint8List.fromList([9, 8, 7]),
      };
      final encoded = BackupArchiveCodec.encode(source);
      final decoded = BackupArchiveCodec.decode(encoded);
      expect(decoded.files.keys, containsAll(source.keys));
      expect(decoded.files['database/darma.db'], orderedEquals([1, 2, 3, 4]));
      expect(
          decoded.files['attachments/receipt_1.jpg'], orderedEquals([9, 8, 7]));
      expect(decoded.manifest['format'], 'DARMA_BACKUP');
      expect(decoded.manifest['database_version'], DarmaDatabase.currentVersion);
    });


    test('accepts a legacy version 23 archive', () {
      final archive = Archive();
      final payload = <int>[1, 2, 3, 4];
      archive
          .addFile(ArchiveFile('database/darma.db', payload.length, payload));
      final manifest = {
        'format': 'DARMA_BACKUP',
        'format_version': 1,
        'database_version': 23,
        'created_at': '2026-12-01T00:00:00Z',
        'files': [
          {
            'path': 'database/darma.db',
            'size': payload.length,
            'sha256': sha256.convert(payload).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive));
      final decoded = BackupArchiveCodec.decode(encoded);
      expect(decoded.manifest['database_version'], 23);
    });

    test('accepts a legacy version 16 archive', () {
      final archive = Archive();
      final payload = <int>[1, 2, 3, 4];
      archive
          .addFile(ArchiveFile('database/darma.db', payload.length, payload));
      final manifest = {
        'format': 'DARMA_BACKUP',
        'format_version': 1,
        'database_version': 16,
        'created_at': '2026-12-01T00:00:00Z',
        'files': [
          {
            'path': 'database/darma.db',
            'size': payload.length,
            'sha256': sha256.convert(payload).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive));
      final decoded = BackupArchiveCodec.decode(encoded);
      expect(decoded.manifest['database_version'], 16);
    });

    test('accepts a legacy version 15 archive', () {
      final archive = Archive();
      final payload = <int>[1, 2, 3, 4];
      archive
          .addFile(ArchiveFile('database/darma.db', payload.length, payload));
      final manifest = {
        'format': 'DARMA_BACKUP',
        'format_version': 1,
        'database_version': 15,
        'created_at': '2026-12-01T00:00:00Z',
        'files': [
          {
            'path': 'database/darma.db',
            'size': payload.length,
            'sha256': sha256.convert(payload).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive));
      final decoded = BackupArchiveCodec.decode(encoded);
      expect(decoded.manifest['database_version'], 15);
    });

    test('accepts a legacy version 14 archive', () {
      final archive = Archive();
      final payload = <int>[1, 2, 3, 4];
      archive
          .addFile(ArchiveFile('database/darma.db', payload.length, payload));
      final manifest = {
        'format': 'DARMA_BACKUP',
        'format_version': 1,
        'database_version': 14,
        'created_at': '2026-11-30T00:00:00Z',
        'files': [
          {
            'path': 'database/darma.db',
            'size': payload.length,
            'sha256': sha256.convert(payload).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive));
      final decoded = BackupArchiveCodec.decode(encoded);
      expect(decoded.manifest['database_version'], 14);
    });

    test('rejects a payload whose SHA-256 does not match the manifest', () {
      final archive = Archive();
      final payload = <int>[1, 2, 3, 4];
      archive
          .addFile(ArchiveFile('database/darma.db', payload.length, payload));
      final manifest = {
        'format': 'DARMA_BACKUP',
        'format_version': 1,
        'database_version': 14,
        'created_at': '2026-11-30T00:00:00Z',
        'files': [
          {
            'path': 'database/darma.db',
            'size': payload.length,
            'sha256': sha256.convert([4, 3, 2, 1]).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(() => BackupArchiveCodec.decode(encoded), throwsFormatException);
    });

    test('rejects archives without a database', () {
      expect(
        () => BackupArchiveCodec.encode({
          'attachments/receipt.jpg': Uint8List.fromList([1]),
        }),
        throwsFormatException,
      );
    });

    test('rejects unsafe archive paths', () {
      final archive = Archive();
      final payload = <int>[1];
      archive.addFile(ArchiveFile('../outside.db', payload.length, payload));
      final manifest = {
        'format': 'DARMA_BACKUP',
        'format_version': 1,
        'database_version': 14,
        'files': [
          {
            'path': '../outside.db',
            'size': payload.length,
            'sha256': sha256.convert(payload).toString(),
          },
        ],
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(
          ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(() => BackupArchiveCodec.decode(encoded), throwsFormatException);
    });

    test('rejects malformed archive bytes', () {
      expect(
        () => BackupArchiveCodec.decode(
            Uint8List.fromList(utf8.encode('not-a-zip'))),
        throwsFormatException,
      );
    });
  });
}
