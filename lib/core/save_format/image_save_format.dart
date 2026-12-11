import 'package:flutter/foundation.dart';

/// 支持的图像保存容器格式。
enum ImageSaveFileFormat {
  png(
    id: 'png',
    extension: 'png',
    mimeType: 'image/png',
    allowedExtensions: ['png'],
    supportsAlpha: true,
  ),
  jpg(
    id: 'jpg',
    extension: 'jpg',
    mimeType: 'image/jpeg',
    allowedExtensions: ['jpg', 'jpeg'],
    supportsAlpha: false,
  );

  const ImageSaveFileFormat({
    required this.id,
    required this.extension,
    required this.mimeType,
    required this.allowedExtensions,
    required this.supportsAlpha,
  });

  final String id;

  /// 不带前导点的标准扩展名，例如 `png`、`jpg`。
  final String extension;

  final String mimeType;

  /// 供桌面文件保存对话框使用的扩展名过滤器。
  final List<String> allowedExtensions;

  final bool supportsAlpha;

  String get dotExtension => '.$extension';

  static ImageSaveFileFormat fromId(String? value) {
    final normalized = value?.trim().toLowerCase();
    return switch (normalized) {
      'jpg' || 'jpeg' => ImageSaveFileFormat.jpg,
      _ => ImageSaveFileFormat.png,
    };
  }

  /// 根据路径或文件名后缀识别格式；未识别时返回 null。
  static ImageSaveFileFormat? fromExtension(String extension) {
    final normalized = extension.trim().toLowerCase().replaceFirst(
      RegExp(r'^\.'),
      '',
    );
    return switch (normalized) {
      'png' => ImageSaveFileFormat.png,
      'jpg' || 'jpeg' || 'jpe' => ImageSaveFileFormat.jpg,
      _ => null,
    };
  }
}

/// JPEG 色度子采样方式。
enum JpegChromaSubsampling {
  /// 4:4:4 无色度抽样，保留线稿与红蓝细节锐度。
  yuv444('yuv444'),

  /// 4:2:0 标准抽样，体积更小、兼容性最高。
  yuv420('yuv420');

  const JpegChromaSubsampling(this.id);

  final String id;

  static JpegChromaSubsampling fromId(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'yuv420' || '420' || '4:2:0' => JpegChromaSubsampling.yuv420,
      _ => JpegChromaSubsampling.yuv444,
    };
  }
}

/// 将带透明通道的图像编码为不支持透明度的格式（如 JPEG）时的填充底色。
enum JpegMatteBackground {
  white('white', r: 255, g: 255, b: 255),
  black('black', r: 0, g: 0, b: 0);

  const JpegMatteBackground(
    this.id, {
    required this.r,
    required this.g,
    required this.b,
  });

  final String id;
  final int r;
  final int g;
  final int b;

  static JpegMatteBackground fromId(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'black' => JpegMatteBackground.black,
      _ => JpegMatteBackground.white,
    };
  }
}

/// 图像保存格式与编码参数配置。
@immutable
final class ImageSaveFormatConfig {
  const ImageSaveFormatConfig({
    this.format = ImageSaveFileFormat.png,
    int jpegQuality = defaultJpegQuality,
    this.jpegChroma = JpegChromaSubsampling.yuv444,
    this.jpegMatteBackground = JpegMatteBackground.white,
    this.jpegEmbedMetadata = true,
  }) : jpegQuality = jpegQuality < minJpegQuality
           ? minJpegQuality
           : (jpegQuality > maxJpegQuality ? maxJpegQuality : jpegQuality);

  static const int minJpegQuality = 1;
  static const int maxJpegQuality = 100;
  static const int defaultJpegQuality = 92;

  static const ImageSaveFormatConfig standard = ImageSaveFormatConfig();

  final ImageSaveFileFormat format;

  /// JPEG 压缩质量（1–100）。
  final int jpegQuality;

  /// JPEG 色度子采样。
  final JpegChromaSubsampling jpegChroma;

  /// 透明背景图像转为 JPEG 时使用的底色。
  final JpegMatteBackground jpegMatteBackground;

  /// 编码为 JPEG 时是否把 NovelAI 生成元数据写入标准 EXIF APP1 段。
  final bool jpegEmbedMetadata;

  String get extension => format.extension;
  String get dotExtension => format.dotExtension;
  String get mimeType => format.mimeType;
  List<String> get allowedExtensions => format.allowedExtensions;

  bool get isPng => format == ImageSaveFileFormat.png;
  bool get isJpg => format == ImageSaveFileFormat.jpg;

  ImageSaveFormatConfig copyWith({
    ImageSaveFileFormat? format,
    int? jpegQuality,
    JpegChromaSubsampling? jpegChroma,
    JpegMatteBackground? jpegMatteBackground,
    bool? jpegEmbedMetadata,
  }) {
    return ImageSaveFormatConfig(
      format: format ?? this.format,
      jpegQuality: jpegQuality ?? this.jpegQuality,
      jpegChroma: jpegChroma ?? this.jpegChroma,
      jpegMatteBackground: jpegMatteBackground ?? this.jpegMatteBackground,
      jpegEmbedMetadata: jpegEmbedMetadata ?? this.jpegEmbedMetadata,
    );
  }

  /// 将文件名的后缀替换为当前格式的扩展名。
  String applyExtension(String fileName) {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) return 'image$dotExtension';
    final dot = trimmed.lastIndexOf('.');
    final separator = trimmed.lastIndexOf(RegExp(r'[/\\]'));
    final stem = dot > separator + 1 ? trimmed.substring(0, dot) : trimmed;
    return '$stem$dotExtension';
  }

  @override
  bool operator ==(Object other) =>
      other is ImageSaveFormatConfig &&
      other.format == format &&
      other.jpegQuality == jpegQuality &&
      other.jpegChroma == jpegChroma &&
      other.jpegMatteBackground == jpegMatteBackground &&
      other.jpegEmbedMetadata == jpegEmbedMetadata;

  @override
  int get hashCode => Object.hash(
    format,
    jpegQuality,
    jpegChroma,
    jpegMatteBackground,
    jpegEmbedMetadata,
  );

  @override
  String toString() =>
      'ImageSaveFormatConfig(format: ${format.id}, jpegQuality: $jpegQuality, '
      'jpegChroma: ${jpegChroma.id}, matte: ${jpegMatteBackground.id}, '
      'embedMetadata: $jpegEmbedMetadata)';
}
