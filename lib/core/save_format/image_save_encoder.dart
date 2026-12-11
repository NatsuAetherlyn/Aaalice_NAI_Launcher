import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/services/metadata/exif_metadata_extractor.dart';
import '../../data/services/metadata/image_metadata_container_codec.dart';
import '../../data/services/metadata/nai_comment_composer.dart';
import '../../data/services/metadata/unified_metadata_parser.dart';
import '../utils/decoded_image_size.dart';
import '../utils/exif_container.dart';
import '../utils/exif_orientation.dart';
import '../utils/image_share_sanitizer.dart';
import '../utils/isolate_pool.dart';
import 'image_save_format.dart';
import 'novelai_exif_writer.dart';

/// 真实图像格式编码器（在后台 isolate 中执行，避免阻塞 UI 帧）。
///
/// 始终输出与 [ImageSaveFormatConfig.format] 严格一致的真实容器字节：
/// - PNG：源已是 PNG 且不需要剥离元数据时零重编码直通；需剥离元数据时清除所有
///   非像素块与隐写 Alpha；源为 JPEG/WebP 等格式时真实解码并编码为 PNG，按设置
///   迁移或剥离 NovelAI / EXIF 元数据。
/// - JPG：真实解码、按 EXIF 方向转正、将透明通道按底色合成到不透明 RGB 后用
///   [img.JpegEncoder] 编码为真实 JPEG（`FF D8 ... FF D9`），并按设置写入或省略
///   标准 NovelAI EXIF APP1 元数据。
class ImageSaveEncoder {
  ImageSaveEncoder._();

  /// 将 [sourceBytes] 编码为 [config] 指定的真实图像格式。
  ///
  /// [fallbackMetadata] 在源字节本身未携带可读元数据时用于补充 EXIF/PNG 文本块。
  /// [stripMetadata] 为 `true` 时，无论 PNG 还是 JPG 都彻底清除所有生成元数据。
  static Future<Uint8List> encode({
    required Uint8List sourceBytes,
    required ImageSaveFormatConfig config,
    NaiImageMetadata? fallbackMetadata,
    bool preserveOriginalPngBytes = false,
    bool stripMetadata = false,
  }) async {
    if (sourceBytes.isEmpty) {
      throw ArgumentError.value(
        sourceBytes,
        'sourceBytes',
        'Image bytes cannot be empty',
      );
    }

    // 快速路径：目标为 PNG、无需剥离元数据且源字节已经是有效 PNG，无需重编码。
    if (!stripMetadata &&
        config.isPng &&
        ImageMetadataContainerCodec.isPngHeader(sourceBytes)) {
      return sourceBytes;
    }

    final fallbackFields = stripMetadata
        ? null
        : _buildFallbackFields(
            sourceBytes: sourceBytes,
            metadata: fallbackMetadata,
          );

    final encoded = await ComputeGate().runCompute(
      _encodeInIsolate,
      _ImageEncodeRequest(
        bytes: TransferableTypedData.fromList([sourceBytes]),
        formatId: config.format.id,
        jpegQuality: config.jpegQuality,
        jpegChromaId: config.jpegChroma.id,
        jpegMatteId: config.jpegMatteBackground.id,
        jpegEmbedMetadata: !stripMetadata && config.jpegEmbedMetadata,
        preserveOriginalPngBytes: preserveOriginalPngBytes,
        stripMetadata: stripMetadata,
        fallbackComment: fallbackFields?.comment,
        fallbackDescription: fallbackFields?.description,
        fallbackSoftware: fallbackFields?.software,
        fallbackSource: fallbackFields?.source,
      ),
      debugLabel: 'encode-save-image-${config.format.id}',
    );
    return encoded.materialize().asUint8List();
  }

  /// 同步编码版本，便于测试或在已处于后台 isolate 时直接调用。
  static Uint8List encodeSync({
    required Uint8List sourceBytes,
    required ImageSaveFormatConfig config,
    NaiImageMetadata? fallbackMetadata,
    bool preserveOriginalPngBytes = false,
    bool stripMetadata = false,
  }) {
    if (sourceBytes.isEmpty) {
      throw ArgumentError.value(
        sourceBytes,
        'sourceBytes',
        'Image bytes cannot be empty',
      );
    }
    if (!stripMetadata &&
        config.isPng &&
        ImageMetadataContainerCodec.isPngHeader(sourceBytes)) {
      return sourceBytes;
    }
    final fallbackFields = stripMetadata
        ? null
        : _buildFallbackFields(
            sourceBytes: sourceBytes,
            metadata: fallbackMetadata,
          );
    return _encodeCore(
      sourceBytes: sourceBytes,
      config: stripMetadata
          ? config.copyWith(jpegEmbedMetadata: false)
          : config,
      preserveOriginalPngBytes: preserveOriginalPngBytes,
      stripMetadata: stripMetadata,
      fallbackFields: fallbackFields,
    );
  }

  static _MetadataFields? _buildFallbackFields({
    required Uint8List sourceBytes,
    required NaiImageMetadata? metadata,
  }) {
    if (metadata == null || !metadata.hasData) return null;
    final size = DecodedImageSize.readHeader(sourceBytes);
    return _MetadataFields(
      comment: NaiCommentComposer.comment(
        metadata,
        pixelWidth: size?.$1,
        pixelHeight: size?.$2,
      ),
      description: NaiCommentComposer.description(metadata),
      software: NaiCommentComposer.software(metadata),
      source: NaiCommentComposer.source(metadata),
    );
  }
}

class _MetadataFields {
  const _MetadataFields({
    required this.comment,
    required this.description,
    required this.software,
    required this.source,
  });

  final String comment;
  final String? description;
  final String software;
  final String? source;
}

class _ImageEncodeRequest {
  const _ImageEncodeRequest({
    required this.bytes,
    required this.formatId,
    required this.jpegQuality,
    required this.jpegChromaId,
    required this.jpegMatteId,
    required this.jpegEmbedMetadata,
    required this.preserveOriginalPngBytes,
    required this.stripMetadata,
    required this.fallbackComment,
    required this.fallbackDescription,
    required this.fallbackSoftware,
    required this.fallbackSource,
  });

  final TransferableTypedData bytes;
  final String formatId;
  final int jpegQuality;
  final String jpegChromaId;
  final String jpegMatteId;
  final bool jpegEmbedMetadata;
  final bool preserveOriginalPngBytes;
  final bool stripMetadata;
  final String? fallbackComment;
  final String? fallbackDescription;
  final String? fallbackSoftware;
  final String? fallbackSource;
}

TransferableTypedData _encodeInIsolate(_ImageEncodeRequest request) {
  final sourceBytes = request.bytes.materialize().asUint8List();
  final config = ImageSaveFormatConfig(
    format: ImageSaveFileFormat.fromId(request.formatId),
    jpegQuality: request.jpegQuality,
    jpegChroma: JpegChromaSubsampling.fromId(request.jpegChromaId),
    jpegMatteBackground: JpegMatteBackground.fromId(request.jpegMatteId),
    jpegEmbedMetadata: !request.stripMetadata && request.jpegEmbedMetadata,
  );
  final fallbackFields = request.stripMetadata || request.fallbackComment == null
      ? null
      : _MetadataFields(
          comment: request.fallbackComment!,
          description: request.fallbackDescription,
          software: request.fallbackSoftware ?? 'NovelAI',
          source: request.fallbackSource,
        );
  final encoded = _encodeCore(
    sourceBytes: sourceBytes,
    config: config,
    preserveOriginalPngBytes: request.preserveOriginalPngBytes,
    stripMetadata: request.stripMetadata,
    fallbackFields: fallbackFields,
  );
  return TransferableTypedData.fromList([encoded]);
}

Uint8List _encodeCore({
  required Uint8List sourceBytes,
  required ImageSaveFormatConfig config,
  required bool preserveOriginalPngBytes,
  required bool stripMetadata,
  required _MetadataFields? fallbackFields,
}) {
  return switch (config.format) {
    ImageSaveFileFormat.png => _encodeToPng(
      sourceBytes: sourceBytes,
      preserveOriginalPngBytes: preserveOriginalPngBytes,
      stripMetadata: stripMetadata,
      fallbackFields: fallbackFields,
    ),
    ImageSaveFileFormat.jpg => _encodeToJpeg(
      sourceBytes: sourceBytes,
      config: stripMetadata
          ? config.copyWith(jpegEmbedMetadata: false)
          : config,
      fallbackFields: stripMetadata ? null : fallbackFields,
    ),
  };
}

Uint8List _encodeToPng({
  required Uint8List sourceBytes,
  required bool preserveOriginalPngBytes,
  required bool stripMetadata,
  required _MetadataFields? fallbackFields,
}) {
  if (ImageMetadataContainerCodec.isPngHeader(sourceBytes)) {
    if (!stripMetadata) return sourceBytes;
    return ImageShareSanitizer.sanitizePngSync(sourceBytes);
  }

  final decoded = ExifOrientation.decodeUpright(sourceBytes);
  if (decoded == null) {
    throw const FormatException('Failed to decode source image for PNG export');
  }

  if (stripMetadata) {
    decoded.exif.clear();
    ImageShareSanitizer.stripDecodedImageMetadata(decoded);
  }

  var pngBytes = Uint8List.fromList(img.encodePng(decoded));
  if (!ImageMetadataContainerCodec.isPngHeader(pngBytes)) {
    throw const FormatException('Encoded PNG bytes have an invalid header');
  }

  if (stripMetadata || preserveOriginalPngBytes) {
    return pngBytes;
  }

  try {
    pngBytes = UnifiedMetadataParser.copySupportedMetadata(
      source: sourceBytes,
      targetPng: pngBytes,
    );
  } catch (_) {
    // 源 EXIF 结构异常时不影响像素导出。
  }

  final metadataFields =
      _extractMetadataFields(sourceBytes) ?? fallbackFields;
  if (metadataFields != null) {
    pngBytes = UnifiedMetadataParser.embedTextChunks(pngBytes, {
      'Comment': metadataFields.comment,
      'Description': metadataFields.description,
      'Software': metadataFields.software,
      'Source': metadataFields.source,
    });
  }
  return pngBytes;
}

Uint8List _encodeToJpeg({
  required Uint8List sourceBytes,
  required ImageSaveFormatConfig config,
  required _MetadataFields? fallbackFields,
}) {
  final metadataFields = config.jpegEmbedMetadata
      ? (_extractMetadataFields(sourceBytes) ?? fallbackFields)
      : null;

  final decoded = ExifOrientation.decodeUpright(sourceBytes);
  if (decoded == null) {
    throw const FormatException(
      'Failed to decode source image for JPEG export',
    );
  }

  final rgbImage = _flattenToOpaqueRgb(decoded, config.jpegMatteBackground);
  final chroma = config.jpegChroma == JpegChromaSubsampling.yuv420
      ? img.JpegChroma.yuv420
      : img.JpegChroma.yuv444;
  var jpegBytes = img.JpegEncoder(
    quality: config.jpegQuality,
  ).encode(rgbImage, chroma: chroma);

  if (!ExifContainer.isJpeg(jpegBytes)) {
    throw const FormatException('Encoded JPEG bytes have an invalid header');
  }

  if (metadataFields != null) {
    jpegBytes = NovelAiExifWriter.injectMetadata(
      jpegBytes,
      commentJson: metadataFields.comment,
      description: metadataFields.description,
      software: metadataFields.software,
      source: metadataFields.source,
    );
  }

  return jpegBytes;
}

/// 将任意色彩布局的图像规整为干净的 8 位 3 通道 RGB 图像（不含旧 EXIF），
/// 透明像素按 [matte] 底色进行直线 alpha 混合。
img.Image _flattenToOpaqueRgb(img.Image source, JpegMatteBackground matte) {
  final frame = source.frames.first;
  final width = frame.width;
  final height = frame.height;
  final output = img.Image(width: width, height: height, numChannels: 3);

  // 已是不透明 8 位 3 通道且无调色板：直接逐像素拷贝，省去中间 4 通道转换与 alpha 运算。
  if (!frame.hasPalette &&
      frame.format == img.Format.uint8 &&
      frame.numChannels == 3) {
    img.Pixel? srcPixel;
    for (final dst in output) {
      srcPixel = frame.getPixel(dst.x, dst.y, srcPixel);
      dst
        ..r = srcPixel.r
        ..g = srcPixel.g
        ..b = srcPixel.b;
    }
    return output;
  }

  final rgba = frame.convert(format: img.Format.uint8, numChannels: 4);
  final bgR = matte.r;
  final bgG = matte.g;
  final bgB = matte.b;
  img.Pixel? srcPixel;
  for (final dst in output) {
    srcPixel = rgba.getPixel(dst.x, dst.y, srcPixel);
    final alpha = srcPixel.a.toInt();
    if (alpha >= 255) {
      dst
        ..r = srcPixel.r
        ..g = srcPixel.g
        ..b = srcPixel.b;
    } else if (alpha <= 0) {
      dst
        ..r = bgR
        ..g = bgG
        ..b = bgB;
    } else {
      final invAlpha = 255 - alpha;
      dst
        ..r = (srcPixel.r.toInt() * alpha + bgR * invAlpha + 127) ~/ 255
        ..g = (srcPixel.g.toInt() * alpha + bgG * invAlpha + 127) ~/ 255
        ..b = (srcPixel.b.toInt() * alpha + bgB * invAlpha + 127) ~/ 255;
    }
  }
  return output;
}

/// 从 PNG 文本块、隐写通道或 JPEG/WebP EXIF 中提取原始 NovelAI 字段。
_MetadataFields? _extractMetadataFields(Uint8List bytes) {
  if (ImageMetadataContainerCodec.isPngHeader(bytes)) {
    final textData = UnifiedMetadataParser.extractPngTextData(bytes);
    final fromText = _fieldsFromTextData(textData);
    if (fromText != null) return fromText;

    // 部分 PNG 只在 alpha 隐写里存了 NovelAI 信封 JSON。
    final stealthText = ImageMetadataContainerCodec.extractStealthMetadataText(
      bytes,
    );
    if (stealthText != null && stealthText.isNotEmpty) {
      final fromStealth = _fieldsFromTextData({'Comment': stealthText});
      if (fromStealth != null) return fromStealth;
    }
    return null;
  }

  if (ExifContainer.isJpeg(bytes)) {
    final extraction = ExifMetadataExtractor.fromJpeg(bytes);
    if (extraction.hasMetadata) {
      return _fieldsFromTextData(extraction.textData);
    }
    return null;
  }

  if (ExifContainer.isWebp(bytes)) {
    final extraction = ExifMetadataExtractor.fromWebp(bytes);
    if (extraction.hasMetadata) {
      return _fieldsFromTextData(extraction.textData);
    }
    final stealthText = ImageMetadataContainerCodec.extractStealthMetadataText(
      bytes,
    );
    if (stealthText != null && stealthText.isNotEmpty) {
      return _fieldsFromTextData({'Comment': stealthText});
    }
  }

  return null;
}

_MetadataFields? _fieldsFromTextData(Map<String, String> textData) {
  final rawComment = textData['Comment']?.trim();
  if (rawComment == null || rawComment.isEmpty) return null;

  try {
    final decoded = jsonDecode(rawComment);
    if (decoded is! Map<String, dynamic>) return null;

    // 嵌套信封格式（来自 EXIF UserComment 或 alpha stealth）
    if (decoded.containsKey('Comment')) {
      final inner = decoded['Comment'];
      final innerComment = inner is String
          ? inner
          : inner is Map
          ? jsonEncode(inner)
          : null;
      if (innerComment == null || innerComment.trim().isEmpty) return null;
      final description =
          _nonEmptyString(decoded['Description']) ??
          _nonEmptyString(textData['Description']);
      final software =
          _nonEmptyString(decoded['Software']) ??
          _nonEmptyString(textData['Software']) ??
          'NovelAI';
      final source =
          _nonEmptyString(decoded['Source']) ??
          _nonEmptyString(textData['Source']);
      return _MetadataFields(
        comment: innerComment,
        description: description,
        software: software,
        source: source,
      );
    }

    // 直接 Comment JSON 格式（来自 PNG Comment 文本块）
    if (decoded.containsKey('prompt')) {
      return _MetadataFields(
        comment: rawComment,
        description:
            _nonEmptyString(textData['Description']) ??
            _nonEmptyString(decoded['prompt']),
        software: _nonEmptyString(textData['Software']) ?? 'NovelAI',
        source: _nonEmptyString(textData['Source']),
      );
    }
  } catch (_) {
    // 非 JSON 注释忽略
  }
  return null;
}

String? _nonEmptyString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
