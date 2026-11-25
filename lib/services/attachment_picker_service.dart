import 'dart:io';
import 'package:file_selector/file_selector.dart';

/// Abstract contract for picking files and images across platforms.
abstract class AttachmentPickerService {
  /// Prompts the user to pick one or more image files.
  Future<List<File>> pickImages();

  /// Prompts the user to pick one or more document or code files.
  Future<List<File>> pickFiles({List<String>? allowedExtensions});
}

/// Production implementation using Flutter's official `file_selector` plugin.
class FileSelectorAttachmentPicker implements AttachmentPickerService {
  const FileSelectorAttachmentPicker();

  @override
  Future<List<File>> pickImages() async {
    const typeGroup = XTypeGroup(
      label: 'Images',
      extensions: <String>['jpg', 'jpeg', 'png', 'webp', 'gif'],
    );
    final files = await openFiles(
      acceptedTypeGroups: const <XTypeGroup>[typeGroup],
    );
    return files.map((x) => File(x.path)).toList();
  }

  @override
  Future<List<File>> pickFiles({List<String>? allowedExtensions}) async {
    final typeGroup = XTypeGroup(
      label: 'Documents & Code',
      extensions:
          allowedExtensions ??
          const <String>[
            'pdf',
            'txt',
            'csv',
            'json',
            'md',
            'dart',
            'py',
            'js',
            'ts',
            'html',
            'xml',
            'yaml',
            'yml',
          ],
    );
    final files = await openFiles(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
    return files.map((x) => File(x.path)).toList();
  }
}
