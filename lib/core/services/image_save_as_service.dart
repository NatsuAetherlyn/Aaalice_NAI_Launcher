import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../data/models/gallery/nai_image_metadata.dart';
import '../save_format/image_save_encoder.dart';
import '../save_format/image_save_format.dart';
import '../save_naming/image_save_naming.dart';
import '../save_naming/save_name_context.dart';
import '../utils/image_file_signature.dart';
import '../utils/image_save_utils.dart';
import 'file_export_service.dart';

/// An image to export. A copy already saved to the gallery is exported as the
/// file itself; the bytes are only loaded when that file is unavailable.
class ImageSaveAsSource {
  ImageSaveAsSource({
    required Uint8List bytes,
    String? filePath,
    NaiImageMetadata? metadata,
    bool preserveOriginalBytes = false,
    DateTime? createdAt,
    String? imageId,
    String fileNameSuffix = '',
  }) : this.deferred(
         loadBytes: () async => bytes,
         filePath: filePath,
         metadata: metadata,
         preserveOriginalBytes: preserveOriginalBytes,
         createdAt: createdAt,
         imageId: imageId,
         fileNameSuffix: fileNameSuffix,
       );

  const ImageSaveAsSource.deferred({
    required this.loadBytes,
    this.filePath,
    this.metadata,
    this.preserveOriginalBytes = false,
    this.createdAt,
    this.imageId,
    this.fileNameSuffix = '',
  });

  final Future<Uint8List> Function() loadBytes;
  final String? filePath;
  final NaiImageMetadata? metadata;
  final bool preserveOriginalBytes;

  /// Generation time used by date fields of the suggested file name; the
  /// export time stands in when unknown.
  final DateTime? createdAt;
  final String? imageId;

  /// Appended to the suggested name like a gallery save of the same image.
  final String fileNameSuffix;
}

/// Exports copies to user-chosen locations without touching the gallery or
/// the image's saved path. Unsaved images are written exactly as the gallery
/// Save would write them, and named by the same [ImageSaveNaming] rule.
class ImageSaveAsService {
  ImageSaveAsService._();

  static const String mimeType = 'image/png';

  /// Returns the saved location, or null when the user cancels the dialog.
  static Future<String?> saveOne(
    ImageSaveAsSource source, {
    required String dialogTitle,
    required ImageSaveNaming naming,
    ImageSaveFormatConfig formatConfig = ImageSaveFormatConfig.standard,
    bool stripMetadata = false,
    bool preventOverwrite = false,
  }) async {
    final sourcePath = await _existingFilePath(source);
    if (sourcePath != null &&
        _canCopyPathDirectly(
          sourcePath,
          formatConfig,
          stripMetadata: stripMetadata,
        )) {
      return FileExportService.saveFileFromPath(
        sourcePath: sourcePath,
        fileName: p.basename(sourcePath),
        dialogTitle: dialogTitle,
        mimeType: formatConfig.mimeType,
        allowedExtensions: formatConfig.allowedExtensions,
        preventOverwrite: preventOverwrite,
      );
    }
    final prepared = await _prepareBytes(
      source,
      naming: naming,
      formatConfig: formatConfig,
      stripMetadata: stripMetadata,
    );
    return FileExportService.saveBytes(
      bytes: prepared.bytes,
      fileName: prepared.fileName,
      dialogTitle: dialogTitle,
      mimeType: formatConfig.mimeType,
      allowedExtensions: formatConfig.allowedExtensions,
      preventOverwrite: preventOverwrite,
    );
  }

  /// Writes into [directory] from [FileExportService.pickExportDirectory];
  /// name conflicts get a `(n)` suffix instead of overwriting.
  ///
  /// [index] is the source's position in a multi-image export.
  static Future<String> writeToDirectory(
    ImageSaveAsSource source, {
    required String directory,
    required ImageSaveNaming naming,
    ImageSaveFormatConfig formatConfig = ImageSaveFormatConfig.standard,
    bool stripMetadata = false,
    int index = 0,
  }) async {
    final sourcePath = await _existingFilePath(source);
    if (sourcePath != null &&
        _canCopyPathDirectly(
          sourcePath,
          formatConfig,
          stripMetadata: stripMetadata,
        )) {
      return FileExportService.writeFileToDirectory(
        directory: directory,
        sourcePath: sourcePath,
        fileName: p.basename(sourcePath),
        mimeType: formatConfig.mimeType,
      );
    }
    final prepared = await _prepareBytes(
      source,
      naming: naming,
      formatConfig: formatConfig,
      stripMetadata: stripMetadata,
      index: index,
    );
    return FileExportService.writeBytesToDirectory(
      directory: directory,
      bytes: prepared.bytes,
      fileName: prepared.fileName,
      mimeType: formatConfig.mimeType,
    );
  }

  // Only PNG -> PNG copies without metadata stripping can bypass decoding.
  static bool _canCopyPathDirectly(
    String sourcePath,
    ImageSaveFormatConfig formatConfig, {
    bool stripMetadata = false,
  }) =>
      !stripMetadata &&
      formatConfig.isPng &&
      p.extension(sourcePath).toLowerCase() == '.png';

  static bool _needsFormatEncoding(
    Uint8List bytes,
    ImageSaveFormatConfig formatConfig, {
    bool stripMetadata = false,
  }) {
    if (stripMetadata) return true;
    if (!formatConfig.isPng) return true;
    final detected = detectImageExtensionFromHeader(bytes);
    return detected != null && detected != '.png';
  }

  // A gallery copy deleted after generation still exports from memory.
  static Future<String?> _existingFilePath(ImageSaveAsSource source) async {
    final filePath = source.filePath;
    if (filePath == null || filePath.isEmpty) return null;
    return await File(filePath).exists() ? filePath : null;
  }

  static Future<({Uint8List bytes, String fileName})> _prepareBytes(
    ImageSaveAsSource source, {
    required ImageSaveNaming naming,
    required ImageSaveFormatConfig formatConfig,
    bool stripMetadata = false,
    int index = 0,
  }) async {
    final original = await source.loadBytes();
    if (original.isEmpty) {
      throw StateError('Image bytes are unavailable for export');
    }
    final prepared = await ImageSaveUtils.prepareResultBytes(
      imageBytes: original,
      preserveOriginalBytes: source.preserveOriginalBytes || stripMetadata,
      metadata: stripMetadata ? null : source.metadata,
    );
    final filePath = source.filePath;
    // Resolve the suggested name from pre-encoding bytes so metadata-based
    // naming templates still work when metadata embedding is turned off.
    final fileName = filePath != null && filePath.isNotEmpty
        ? formatConfig.applyExtension(p.basename(filePath))
        : await ImageSaveUtils.galleryFileName(
            bytes: prepared.bytes,
            naming: naming,
            fileExtension: formatConfig.extension,
            context: prepared.namingContext(
              SaveNameContext(
                createdAt: source.createdAt ?? DateTime.now(),
                imageId: source.imageId,
                index: index,
                fileNameSuffix: source.fileNameSuffix,
              ),
            ),
          );
    final encodedBytes =
        _needsFormatEncoding(
          prepared.bytes,
          formatConfig,
          stripMetadata: stripMetadata,
        )
        ? await ImageSaveEncoder.encode(
            sourceBytes: prepared.bytes,
            config: formatConfig,
            fallbackMetadata: stripMetadata ? null : source.metadata,
            preserveOriginalPngBytes: source.preserveOriginalBytes,
            stripMetadata: stripMetadata,
          )
        : prepared.bytes;
    return (bytes: encodedBytes, fileName: fileName);
  }
}
