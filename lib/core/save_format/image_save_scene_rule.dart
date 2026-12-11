import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'image_save_format.dart';

/// 支持独立指定保存格式与元数据策略的场景。
enum ImageSaveScene {
  /// DLSSNR 图像增强（手动另存增强图像与自动 DLSS 增强）。
  dlss('dlss'),

  /// 水印编辑器保存副本。
  watermark('watermark'),

  /// 打码/遮罩（马赛克）编辑器保存副本。
  mosaic('mosaic'),

  /// 图像放大（NovelAI / ComfyUI / SeedVR2 / RTX）。
  upscale('upscale');

  const ImageSaveScene(this.id);

  final String id;

  /// 该场景的元数据保留/清除是否由自身独立设置（安全与分享）管理。
  bool get usesExternalMetadataSetting =>
      this == ImageSaveScene.watermark || this == ImageSaveScene.mosaic;
}

/// 单个场景的输出格式与元数据覆盖规则。
///
/// - [formatOverride] 为 `null` 时表示跟随全局默认保存格式；
///   非 `null` 时按该独立格式与编码参数输出。
/// - [stripMetadata] 仅对 [ImageSaveScene.dlss] / [ImageSaveScene.upscale] 生效；
///   开启后会剥离所有生成元数据（PNG 文本块与隐写 Alpha、JPEG EXIF）。
///   水印与打码场景的元数据策略与各自原有 `preserveMetadata` 设置保持单一真相源。
@immutable
final class ImageSaveSceneRule {
  const ImageSaveSceneRule({
    this.formatOverride,
    this.stripMetadata = false,
  });

  static const ImageSaveSceneRule followDefault = ImageSaveSceneRule();

  final ImageSaveFormatConfig? formatOverride;
  final bool stripMetadata;

  bool get followsDefault => formatOverride == null;
  bool get isDefault => followsDefault && !stripMetadata;

  /// 根据全局默认配置解析最终输出格式。
  ///
  /// 若 [effectiveStripMetadata] 为 `true`，会自动关闭 JPEG EXIF 写入，
  /// 避免元数据开关与 JPEG EXIF 选项冲突。
  ImageSaveFormatConfig resolveFormat(
    ImageSaveFormatConfig defaultConfig, {
    bool? effectiveStripMetadata,
  }) {
    final base = formatOverride ?? defaultConfig;
    final strip = effectiveStripMetadata ?? stripMetadata;
    if (strip && base.jpegEmbedMetadata) {
      return base.copyWith(jpegEmbedMetadata: false);
    }
    if (!strip && formatOverride != null && !base.jpegEmbedMetadata) {
      return base.copyWith(jpegEmbedMetadata: true);
    }
    return base;
  }

  ImageSaveSceneRule copyWith({
    ImageSaveFormatConfig? formatOverride,
    bool clearFormatOverride = false,
    bool? stripMetadata,
  }) {
    return ImageSaveSceneRule(
      formatOverride: clearFormatOverride
          ? null
          : (formatOverride ?? this.formatOverride),
      stripMetadata: stripMetadata ?? this.stripMetadata,
    );
  }

  Map<String, Object?> toJson() => {
    'followDefault': formatOverride == null,
    if (formatOverride != null) ...{
      'format': formatOverride!.format.id,
      'jpegQuality': formatOverride!.jpegQuality,
      'jpegChroma': formatOverride!.jpegChroma.id,
      'jpegMatteBackground': formatOverride!.jpegMatteBackground.id,
      'jpegEmbedMetadata': formatOverride!.jpegEmbedMetadata,
    },
    'stripMetadata': stripMetadata,
  };

  String encode() => jsonEncode(toJson());

  static ImageSaveSceneRule decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return followDefault;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return followDefault;
      final follow = decoded['followDefault'] != false;
      final strip = decoded['stripMetadata'] == true;
      if (follow) {
        return ImageSaveSceneRule(stripMetadata: strip);
      }
      final rawQuality = decoded['jpegQuality'];
      final quality = rawQuality is num
          ? rawQuality.round()
          : ImageSaveFormatConfig.defaultJpegQuality;
      final format = ImageSaveFormatConfig(
        format: ImageSaveFileFormat.fromId(decoded['format'] as String?),
        jpegQuality: quality,
        jpegChroma: JpegChromaSubsampling.fromId(
          decoded['jpegChroma'] as String?,
        ),
        jpegMatteBackground: JpegMatteBackground.fromId(
          decoded['jpegMatteBackground'] as String?,
        ),
        jpegEmbedMetadata: decoded['jpegEmbedMetadata'] != false,
      );
      return ImageSaveSceneRule(
        formatOverride: format,
        stripMetadata: strip,
      );
    } catch (_) {
      return followDefault;
    }
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ImageSaveSceneRule &&
            other.formatOverride == formatOverride &&
            other.stripMetadata == stripMetadata;
  }

  @override
  int get hashCode => Object.hash(formatOverride, stripMetadata);
}
