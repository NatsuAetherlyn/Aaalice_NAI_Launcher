import '../../../../../core/save_format/image_save_format.dart';
import '../../../../../l10n/app_localizations.dart';

/// 将 [ImageSaveFormatConfig] 格式化为统一的本地化摘要，供设置条目、快捷按钮与弹窗复用。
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
}
