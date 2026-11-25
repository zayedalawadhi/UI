import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

/// Abstract service interface for sharing files and text via system share sheets.
abstract class ShareService {
  /// Shares a file via the platform's native share sheet.
  /// Returns `true` if the share sheet was invoked successfully.
  Future<bool> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
  });

  /// Shares plain text via the platform's native share sheet.
  Future<bool> shareText(
    String text, {
    String? subject,
    Rect? sharePositionOrigin,
  });
}

/// Production implementation of [ShareService] using `package:share_plus`.
class SharePlusService implements ShareService {
  const SharePlusService();

  @override
  Future<bool> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    try {
      final xFile = XFile(filePath, mimeType: mimeType);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [xFile],
          subject: subject,
          text: text,
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (e) {
      debugPrint('SharePlusService error: $e');
      return false;
    }
  }

  @override
  Future<bool> shareText(
    String text, {
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: subject,
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (e) {
      debugPrint('SharePlusService error: $e');
      return false;
    }
  }
}
