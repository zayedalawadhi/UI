import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/services/attachment_storage_service.dart';

void main() {
  group('AttachmentStorageService - MIME & Magic Bytes Detection', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('attachment_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('detects PNG magic bytes', () async {
      final file = File('${tempDir.path}/test_image.png');
      await file.writeAsBytes([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
      ]);
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'image/png');
    });

    test('detects JPEG magic bytes', () async {
      final file = File('${tempDir.path}/test_photo.jpg');
      await file.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46]);
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'image/jpeg');
    });

    test('detects GIF89a magic bytes', () async {
      final file = File('${tempDir.path}/test_anim.gif');
      await file.writeAsBytes([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00]);
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'image/gif');
    });

    test('detects WebP magic bytes', () async {
      final file = File('${tempDir.path}/test_image.webp');
      // RIFF header with WEBP at byte offset 8
      await file.writeAsBytes([
        0x52, 0x49, 0x46, 0x46, // RIFF
        0x20, 0x00, 0x00, 0x00, // size
        0x57, 0x45, 0x42, 0x50, // WEBP
        0x56, 0x50, 0x38, 0x20, // VP8
      ]);
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'image/webp');
    });

    test('detects PDF magic bytes (%PDF-)', () async {
      final file = File('${tempDir.path}/test_document.pdf');
      await file.writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x35]);
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'application/pdf');
    });

    test('detects plain text file with valid UTF-8', () async {
      final file = File('${tempDir.path}/notes.txt');
      await file.writeAsString('Hello, world! AI Core attachment test.');
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'text/plain');
    });

    test('detects JSON document', () async {
      final file = File('${tempDir.path}/config.json');
      await file.writeAsString('{"key": "value", "count": 42}');
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'application/json');
    });

    test('detects CSV document', () async {
      final file = File('${tempDir.path}/data.csv');
      await file.writeAsString('name,age\nAlice,30\nBob,25');
      final mime = await AttachmentStorageService.detectMimeType(file);
      expect(mime, 'text/csv');
    });

    test('rejects empty (0 byte) file', () async {
      final file = File('${tempDir.path}/empty.txt');
      await file.writeAsBytes([]);
      expect(
        () => AttachmentStorageService.detectMimeType(file),
        throwsA(isA<AttachmentValidationException>()),
      );
    });

    test('rejects text file with invalid non-UTF-8 binary bytes', () async {
      final file = File('${tempDir.path}/corrupt.txt');
      await file.writeAsBytes([0xFF, 0xFE, 0xC0, 0xAF]); // Invalid UTF-8
      expect(
        () => AttachmentStorageService.detectMimeType(file),
        throwsA(isA<AttachmentValidationException>()),
      );
    });

    test('rejects unsupported file extension with unknown bytes', () async {
      final file = File('${tempDir.path}/program.exe');
      await file.writeAsBytes([0x4D, 0x5A, 0x90, 0x00]); // MZ header
      expect(
        () => AttachmentStorageService.detectMimeType(file),
        throwsA(isA<AttachmentValidationException>()),
      );
    });
  });

  group('AttachmentStorageService - File Size & Storage Validation', () {
    late Directory tempDir;
    late AttachmentStorageService service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('storage_test_');
      service = AttachmentStorageService(
        customStorageDir: tempDir,
        maxFileSizeBytes: 100 * 1024, // 100 KB limit for test
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'throws AttachmentValidationException when file exceeds max size limit',
      () async {
        final bigFile = File('${tempDir.path}/big.txt');
        // Write 150 KB
        await bigFile.writeAsBytes(List.filled(150 * 1024, 0x61));

        expect(
          () => service.validateFile(bigFile),
          throwsA(isA<AttachmentValidationException>()),
        );
      },
    );

    test(
      'sanitizes dangerous characters and directory traversal from file names',
      () {
        expect(
          AttachmentStorageService.sanitizeFileName('../../etc/passwd.png'),
          'passwd.png',
        );
        expect(
          AttachmentStorageService.sanitizeFileName('..\\..\\secret.pdf'),
          'secret.pdf',
        );
        expect(
          AttachmentStorageService.sanitizeFileName('image (1); rm -rf;.jpg'),
          'image _1__ rm -rf_.jpg',
        );
      },
    );

    test(
      'storeAttachment copies file to managed storage with UUID and metadata',
      () async {
        final source = File('${tempDir.path}/sample.png');
        await source.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);

        final attachment = await service.storeAttachment(
          source,
          originalName: 'sample.png',
        );

        expect(attachment.id, isNotEmpty);
        expect(attachment.fileName, 'sample.png');
        expect(attachment.mimeType, 'image/png');
        expect(attachment.fileSize, 8);
        expect(attachment.isImage, isTrue);
        expect(attachment.isPdf, isFalse);
        expect(File(attachment.localPath).existsSync(), isTrue);
      },
    );

    test('deleteAttachmentFile removes file from disk cleanly', () async {
      final source = File('${tempDir.path}/sample.txt');
      await source.writeAsString('Temporary test data');

      final attachment = await service.storeAttachment(source);
      expect(File(attachment.localPath).existsSync(), isTrue);

      await service.deleteAttachmentFile(attachment.localPath);
      expect(File(attachment.localPath).existsSync(), isFalse);
    });

    test(
      'cleanupOrphanFiles deletes files not present in active list',
      () async {
        final sourceDir = await Directory.systemTemp.createTemp(
          'source_files_',
        );
        final file1 = File('${sourceDir.path}/kept.png');
        await file1.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        final att1 = await service.storeAttachment(file1);

        final file2 = File('${sourceDir.path}/orphan.png');
        await file2.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        final att2 = await service.storeAttachment(file2);

        // Keep only att1
        final cleanedCount = await service.cleanupOrphanFiles({att1.localPath});
        expect(cleanedCount, 1);
        expect(File(att1.localPath).existsSync(), isTrue);
        expect(File(att2.localPath).existsSync(), isFalse);

        await sourceDir.delete(recursive: true);
      },
    );

    test(
      'cleanupOrphanFiles canonicalizes paths with mixed slashes and casing',
      () async {
        final source = File(
          '${tempDir.path}/../temp_src_${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await source.writeAsBytes([
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        final att = await service.storeAttachment(source);

        // Create referenced path with altered slashes, redundant segments and altered casing
        final unnormalizedPath = p
            .join(
              p.dirname(att.localPath),
              'sub_folder',
              '..',
              p.basename(att.localPath),
            )
            .replaceAll('/', '\\');

        final uncleanedCount = await service.cleanupOrphanFiles({
          unnormalizedPath,
        });
        expect(uncleanedCount, 0);
        expect(File(att.localPath).existsSync(), isTrue);

        if (await source.exists()) {
          await source.delete();
        }
      },
    );

    test(
      'cleanupOrphanFiles never deletes files outside the managed attachments directory',
      () async {
        final outsideFile = File(
          '${tempDir.path}/../external_file_${DateTime.now().millisecondsSinceEpoch}.txt',
        );
        await outsideFile.writeAsString('Do not delete me!');

        // Run cleanup with empty set (i.e. every managed file would be an orphan)
        await service.cleanupOrphanFiles({});

        expect(outsideFile.existsSync(), isTrue);
        await outsideFile.delete();
      },
    );
  });
}
