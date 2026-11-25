import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/models/chat_attachment.dart';
import 'package:ai_core/widgets/attachment_preview_bubble.dart';
import 'package:ai_core/widgets/attachment_tray.dart';

void main() {
  group('Attachment Widgets Tests', () {
    late Directory tempDir;
    late File testImage;
    late File testPdf;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'widget_attachment_test_',
      );

      testImage = File('${tempDir.path}/sample.png');
      await testImage.writeAsBytes([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ]);

      testPdf = File('${tempDir.path}/document.pdf');
      await testPdf.writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'AttachmentTray renders image thumbnail and document card with remove buttons',
      (tester) async {
        final attachments = [
          ChatAttachment(
            id: 'att-1',
            fileName: 'sample.png',
            mimeType: 'image/png',
            fileSize: 8,
            localPath: testImage.path,
          ),
          ChatAttachment(
            id: 'att-2',
            fileName: 'document.pdf',
            mimeType: 'application/pdf',
            fileSize: 6,
            localPath: testPdf.path,
          ),
        ];

        String? removedId;
        var addMoreTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AttachmentTray(
                attachments: attachments,
                onRemove: (id) => removedId = id,
                onAddMore: () => addMoreTapped = true,
                maxAttachments: 5,
              ),
            ),
          ),
        );

        // Verify filename rendered for document
        expect(find.text('document.pdf'), findsOneWidget);
        // Verify image item exists
        expect(find.byType(Image), findsOneWidget);

        // Verify remove buttons exist
        final closeIcons = find.byIcon(Icons.close);
        expect(closeIcons, findsNWidgets(2));

        // Tap remove on first item
        await tester.tap(closeIcons.first);
        await tester.pump();
        expect(removedId, 'att-1');

        // Verify add more button exists and can be tapped
        final addMoreIcon = find.byIcon(Icons.add_photo_alternate_outlined);
        expect(addMoreIcon, findsOneWidget);
        await tester.tap(addMoreIcon);
        await tester.pump();
        expect(addMoreTapped, isTrue);
      },
    );

    testWidgets(
      'AttachmentTray hides add more button when max attachments reached',
      (tester) async {
        final attachments = List.generate(
          5,
          (i) => ChatAttachment(
            id: 'att-$i',
            fileName: 'file_$i.png',
            mimeType: 'image/png',
            fileSize: 8,
            localPath: testImage.path,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AttachmentTray(
                attachments: attachments,
                onRemove: (_) {},
                onAddMore: () {},
                maxAttachments: 5,
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.add_photo_alternate_outlined), findsNothing);
      },
    );

    testWidgets('AttachmentPreviewBubble renders within message bubble', (
      tester,
    ) async {
      final attachments = [
        ChatAttachment(
          id: 'att-img',
          fileName: 'sample.png',
          mimeType: 'image/png',
          fileSize: 8,
          localPath: testImage.path,
        ),
        ChatAttachment(
          id: 'att-pdf',
          fileName: 'document.pdf',
          mimeType: 'application/pdf',
          fileSize: 6,
          localPath: testPdf.path,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AttachmentPreviewBubble(
              attachments: attachments,
              isUser: true,
            ),
          ),
        ),
      );

      expect(find.text('document.pdf'), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets(
      'Tapping image thumbnail in AttachmentPreviewBubble opens full-screen preview dialog',
      (tester) async {
        final attachments = [
          ChatAttachment(
            id: 'att-img-preview',
            fileName: 'sample.png',
            mimeType: 'image/png',
            fileSize: 8,
            localPath: testImage.path,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AttachmentPreviewBubble(
                attachments: attachments,
                isUser: true,
              ),
            ),
          ),
        );

        // Tap on the image thumbnail
        await tester.tap(find.byType(Image));
        await tester.pumpAndSettle();

        // Verify full-screen Dialog with InteractiveViewer is displayed
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(find.byIcon(Icons.close), findsOneWidget);

        // Tap close button to dismiss dialog
        await tester.tap(find.byType(IconButton), warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsNothing);
      },
    );
  });
}
