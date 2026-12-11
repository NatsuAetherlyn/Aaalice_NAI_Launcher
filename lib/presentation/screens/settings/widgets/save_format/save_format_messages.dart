import '../../../../../core/save_format/image_save_format.dart';
import '../../../../../core/save_format/image_save_scene_rule.dart';
import '../../../../../l10n/app_localizations.dart';

/// 将 [ImageSaveFormatConfig] 与分场景规则格式化为统一的本地化摘要，供设置条目、快捷按钮与弹窗复用。
extension SaveFormatLocalization on AppLocalizations {
  String saveFormatSummary(ImageSaveFormatConfig config) {
    if (config.isPng) {
      return settings_saveFormatPngSummary;
    }
    final chroma = switch (config.jpegChroma) {
      JpegChromaSubsampling.yuv444 => '4:4:4',
      JpegChromaSubsampling.yuv420 => '4:2:0',
    };
    final metadata = config.jpegEmbedMetadata
        ? settings_saveFormatMetadataIncluded
        : settings_saveFormatMetadataExcluded;
    return settings_saveFormatJpgSummary(config.jpegQuality, chroma, metadata);
  }

  String saveFormatShortBadge(
    ImageSaveFormatConfig config, {
    bool compact = false,
  }) {
    if (config.isPng) return 'PNG';
    return compact ? 'JPG' : 'JPG ${config.jpegQuality}';
  }

  String saveSceneTitle(ImageSaveScene scene) {
    return switch (scene) {
      ImageSaveScene.dlss => settings_saveFormatSceneDlss,
      ImageSaveScene.watermark => settings_saveFormatSceneWatermark,
      ImageSaveScene.mosaic => settings_saveFormatSceneMosaic,
      ImageSaveScene.upscale => settings_saveFormatSceneUpscale,
    };
  }

  String saveSceneRuleSummary(
    ImageSaveSceneRule rule, {
    required ImageSaveFormatConfig defaultConfig,
    required bool preserveMetadata,
  }) {
    final effective = rule.resolveFormat(
      defaultConfig,
      effectiveStripMetadata: !preserveMetadata,
    );
    final formatLabel = saveFormatShortBadge(effective);
    final metadataLabel = preserveMetadata
        ? settings_saveFormatMetadataKept
        : settings_saveFormatMetadataCleared;
    if (rule.followsDefault) {
      return settings_saveFormatSceneFollowSummary(formatLabel, metadataLabel);
    }
    return settings_saveFormatSceneSummary(formatLabel, metadataLabel);
  }
}
