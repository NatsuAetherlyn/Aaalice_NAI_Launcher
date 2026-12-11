import 'package:flutter/material.dart';

import '../../../../../core/save_format/image_save_format.dart';
import '../../../../../core/utils/localization_extension.dart';
import '../../../../themes/design_tokens.dart';
import '../../../../widgets/common/horizontal_segmented_control.dart';
import '../../../../widgets/common/labeled_slider_rows.dart';
import '../settings_card.dart';

/// 共享的保存格式与编码参数编辑器，设置页表单与“另存为”弹窗共用同一套分组结构。
class SaveFormatEditor extends StatelessWidget {
  const SaveFormatEditor({
    super.key,
    required this.value,
    required this.onChanged,
    this.batchCount,
    this.preserveMetadata,
    this.onPreserveMetadataChanged,
    this.rememberAsDefault,
    this.onRememberAsDefaultChanged,
  });

  final ImageSaveFormatConfig value;
  final ValueChanged<ImageSaveFormatConfig> onChanged;

  /// 大于 1 时显示批量导出数量提示。
  final int? batchCount;

  /// 非 null 时展示通用于 PNG 与 JPG 的“保留生成元数据”开关（隐藏 JPEG 卡片内重复开关）。
  final bool? preserveMetadata;
  final ValueChanged<bool>? onPreserveMetadataChanged;

  /// 非 null 时展示“设为默认保存格式”勾选框（供另存为弹窗使用）。
  final bool? rememberAsDefault;
  final ValueChanged<bool>? onRememberAsDefaultChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final showUnifiedMetadataSwitch =
        preserveMetadata != null && onPreserveMetadataChanged != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (batchCount != null && batchCount! > 1) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: DesignTokens.spacingSm),
            child: Text(
              l10n.saveFormat_exportBatchHint(batchCount!),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        SettingsCard(
          key: const ValueKey('save-format-section'),
          title: l10n.settings_saveFormatSection,
          icon: Icons.photo_filter_outlined,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              DesignTokens.spacingMd,
              DesignTokens.spacingXs,
              DesignTokens.spacingMd,
              DesignTokens.spacingMd,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HorizontalSegmentedControl(
                  child: SegmentedButton<ImageSaveFileFormat>(
                    key: const ValueKey('save-format-segmented'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment<ImageSaveFileFormat>(
                        value: ImageSaveFileFormat.png,
                        label: Text('PNG'),
                      ),
                      ButtonSegment<ImageSaveFileFormat>(
                        value: ImageSaveFileFormat.jpg,
                        label: Text('JPG'),
                      ),
                    ],
                    selected: {value.format},
                    onSelectionChanged: (selection) {
                      if (selection.isEmpty) return;
                      onChanged(value.copyWith(format: selection.first));
                    },
                  ),
                ),
                const SizedBox(height: DesignTokens.spacingSm),
                Text(
                  value.isPng
                      ? l10n.settings_saveFormatPngDescription
                      : l10n.settings_saveFormatJpgDescription,
                  style: secondaryStyle,
                ),
              ],
            ),
          ),
        ),
        if (value.isJpg) ...[
          const SizedBox(height: DesignTokens.spacingMd),
          JpegEncodingSection(
            value: value,
            onChanged: onChanged,
            showMetadataSwitch: !showUnifiedMetadataSwitch,
          ),
        ],
        if (showUnifiedMetadataSwitch) ...[
          const SizedBox(height: DesignTokens.spacingMd),
          SaveMetadataPolicyCard(
            preserveMetadata: preserveMetadata!,
            onChanged: onPreserveMetadataChanged!,
          ),
        ],
        if (rememberAsDefault != null && onRememberAsDefaultChanged != null) ...[
          const SizedBox(height: DesignTokens.spacingXs),
          CheckboxListTile(
            key: const ValueKey('save-format-remember-default'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacingXs,
            ),
            controlAffinity: ListTileControlAffinity.leading,
            value: rememberAsDefault!,
            onChanged: (checked) {
              if (checked != null) onRememberAsDefaultChanged!(checked);
            },
            title: Text(l10n.saveFormat_rememberAsDefault),
          ),
        ],
      ],
    );
  }
}

/// 通用于 PNG 与 JPG 的元数据保留/清除卡片，供另存为弹窗与分场景规则编辑器共用。
class SaveMetadataPolicyCard extends StatelessWidget {
  const SaveMetadataPolicyCard({
    super.key,
    required this.preserveMetadata,
    required this.onChanged,
  });

  final bool preserveMetadata;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsCard(
      key: const ValueKey('save-format-metadata-card'),
      child: SwitchListTile(
        key: const ValueKey('save-format-preserve-metadata-switch'),
        secondary: Icon(
          preserveMetadata
              ? Icons.data_object_outlined
              : Icons.remove_circle_outline,
        ),
        title: Text(l10n.settings_saveFormatPreserveMetadata),
        subtitle: Text(l10n.settings_saveFormatPreserveMetadataSubtitle),
        value: preserveMetadata,
        onChanged: onChanged,
      ),
    );
  }
}

class JpegEncodingSection extends StatelessWidget {
  const JpegEncodingSection({
    super.key,
    required this.value,
    required this.onChanged,
    this.showMetadataSwitch = true,
  });

  final ImageSaveFormatConfig value;
  final ValueChanged<ImageSaveFormatConfig> onChanged;
  final bool showMetadataSwitch;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final labelStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
    );

    return SettingsCard(
      key: const ValueKey('save-format-jpeg-section'),
      title: l10n.settings_saveFormatJpegSection,
      icon: Icons.tune_rounded,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          DesignTokens.spacingMd,
          DesignTokens.spacingXs,
          DesignTokens.spacingMd,
          DesignTokens.spacingSm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LabeledSliderRows(
              labelStyle: labelStyle,
              valueStyle: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              sliders: [
                LabeledSlider(
                  label: l10n.settings_saveFormatJpegQuality,
                  value: value.jpegQuality.toDouble(),
                  min: ImageSaveFormatConfig.minJpegQuality.toDouble(),
                  max: ImageSaveFormatConfig.maxJpegQuality.toDouble(),
                  divisions:
                      ImageSaveFormatConfig.maxJpegQuality -
                      ImageSaveFormatConfig.minJpegQuality,
                  valueText: (v) => '${v.round()}%',
                  onChanged: (next) =>
                      onChanged(value.copyWith(jpegQuality: next.round())),
                ),
              ],
            ),
            const SizedBox(height: DesignTokens.spacingMd),
            Text(l10n.settings_saveFormatJpegChroma, style: labelStyle),
            const SizedBox(height: DesignTokens.spacingXs),
            HorizontalSegmentedControl(
              child: SegmentedButton<JpegChromaSubsampling>(
                key: const ValueKey('save-format-chroma-segmented'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment<JpegChromaSubsampling>(
                    value: JpegChromaSubsampling.yuv444,
                    label: Text(l10n.settings_saveFormatJpegChroma444),
                  ),
                  ButtonSegment<JpegChromaSubsampling>(
                    value: JpegChromaSubsampling.yuv420,
                    label: Text(l10n.settings_saveFormatJpegChroma420),
                  ),
                ],
                selected: {value.jpegChroma},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) return;
                  onChanged(value.copyWith(jpegChroma: selection.first));
                },
              ),
            ),
            const SizedBox(height: DesignTokens.spacingXs),
            Text(l10n.settings_saveFormatJpegChromaHint, style: secondaryStyle),
            const SizedBox(height: DesignTokens.spacingMd),
            Text(l10n.settings_saveFormatJpegMatte, style: labelStyle),
            const SizedBox(height: DesignTokens.spacingXs),
            HorizontalSegmentedControl(
              child: SegmentedButton<JpegMatteBackground>(
                key: const ValueKey('save-format-matte-segmented'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment<JpegMatteBackground>(
                    value: JpegMatteBackground.white,
                    icon: const _MatteSwatch(color: Colors.white),
                    label: Text(l10n.settings_saveFormatJpegMatteWhite),
                  ),
                  ButtonSegment<JpegMatteBackground>(
                    value: JpegMatteBackground.black,
                    icon: const _MatteSwatch(color: Colors.black),
                    label: Text(l10n.settings_saveFormatJpegMatteBlack),
                  ),
                ],
                selected: {value.jpegMatteBackground},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) return;
                  onChanged(
                    value.copyWith(jpegMatteBackground: selection.first),
                  );
                },
              ),
            ),
            if (showMetadataSwitch) ...[
              const SizedBox(height: DesignTokens.spacingXs),
              SwitchListTile(
                key: const ValueKey('save-format-embed-metadata-switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settings_saveFormatJpegEmbedMetadata),
                subtitle: Text(
                  l10n.settings_saveFormatJpegEmbedMetadataSubtitle,
                ),
                value: value.jpegEmbedMetadata,
                onChanged: (enabled) =>
                    onChanged(value.copyWith(jpegEmbedMetadata: enabled)),
              ),
            ] else
              const SizedBox(height: DesignTokens.spacingXs),
          ],
        ),
      ),
    );
  }
}

class _MatteSwatch extends StatelessWidget {
  const _MatteSwatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.6),
          width: 1,
        ),
      ),
    );
  }
}
