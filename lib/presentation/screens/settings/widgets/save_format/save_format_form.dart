import 'package:flutter/material.dart';

import '../../../../../core/save_format/image_save_format.dart';
import '../../../../../core/utils/localization_extension.dart';
import '../../../../adaptive/adaptive_form_footer.dart';
import '../../../../adaptive/adaptive_presenter.dart';
import '../../../../adaptive/content_sized_adaptive_form.dart';
import '../../../../themes/design_tokens.dart';
import 'save_format_editor.dart';
import 'save_scene_rule_form.dart';

/// 编辑默认图片保存格式与编码参数；取消或关闭时返回 null。
Future<ImageSaveFormatConfig?> showSaveFormatForm(
  BuildContext context, {
  required ImageSaveFormatConfig initial,
}) => AdaptivePresenter.showForm<ImageSaveFormatConfig>(
  context: context,
  title: context.l10n.settings_saveFormat,
  dialogWidth: 560,
  headerScrollsWithContent: true,
  builder: (context, scrollController) =>
      SaveFormatForm(initial: initial, scrollController: scrollController),
);

/// 另存为时用户选择的单次导出格式、是否清除元数据及是否设为默认。
@immutable
class ImageSaveFormatExportChoice {
  const ImageSaveFormatExportChoice({
    required this.config,
    required this.rememberAsDefault,
    this.stripMetadata = false,
  });

  final ImageSaveFormatConfig config;
  final bool rememberAsDefault;
  final bool stripMetadata;
}

/// 另存为/批量另存为前弹出格式与参数选择表单；取消时返回 null。
Future<ImageSaveFormatExportChoice?> showImageSaveFormatPicker(
  BuildContext context, {
  required ImageSaveFormatConfig initial,
  int imageCount = 1,
}) => AdaptivePresenter.showForm<ImageSaveFormatExportChoice>(
  context: context,
  title: context.l10n.saveFormat_exportDialogTitle,
  dialogWidth: 560,
  headerScrollsWithContent: true,
  builder: (context, scrollController) => _SaveFormatExportForm(
    initial: initial,
    imageCount: imageCount,
    scrollController: scrollController,
  ),
);

class SaveFormatForm extends StatefulWidget {
  const SaveFormatForm({
    super.key,
    required this.initial,
    required this.scrollController,
  });

  final ImageSaveFormatConfig initial;
  final ScrollController scrollController;

  @override
  State<SaveFormatForm> createState() => _SaveFormatFormState();
}

class _SaveFormatFormState extends State<SaveFormatForm> {
  late ImageSaveFormatConfig _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ContentSizedAdaptiveForm(
      scrollController: widget.scrollController,
      scrollViewKey: const ValueKey('save-format-form-scroll'),
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      content: [
        SaveFormatEditor(
          value: _draft,
          onChanged: (next) => setState(() => _draft = next),
        ),
        const SizedBox(height: DesignTokens.spacingMd),
        SaveSceneRulesCard(defaultFormatPreview: _draft),
      ],
      footer: AdaptiveFormFooter(
        leading: [
          TextButton(
            key: const ValueKey('save-format-restore-defaults'),
            onPressed: () =>
                setState(() => _draft = ImageSaveFormatConfig.standard),
            child: Text(l10n.settings_saveFormatRestoreDefaults),
          ),
        ],
        primary: FilledButton(
          key: const ValueKey('save-format-save-button'),
          onPressed: () => Navigator.of(context).pop(_draft),
          child: Text(l10n.common_save),
        ),
      ),
    );
  }
}

class _SaveFormatExportForm extends StatefulWidget {
  const _SaveFormatExportForm({
    required this.initial,
    required this.imageCount,
    required this.scrollController,
  });

  final ImageSaveFormatConfig initial;
  final int imageCount;
  final ScrollController scrollController;

  @override
  State<_SaveFormatExportForm> createState() => _SaveFormatExportFormState();
}

class _SaveFormatExportFormState extends State<_SaveFormatExportForm> {
  late ImageSaveFormatConfig _draft;
  late bool _preserveMetadata;
  bool _rememberAsDefault = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _preserveMetadata = widget.initial.isJpg
        ? widget.initial.jpegEmbedMetadata
        : true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ContentSizedAdaptiveForm(
      scrollController: widget.scrollController,
      scrollViewKey: const ValueKey('save-format-export-form-scroll'),
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      content: [
        SaveFormatEditor(
          value: _draft,
          batchCount: widget.imageCount,
          preserveMetadata: _preserveMetadata,
          onPreserveMetadataChanged: (enabled) =>
              setState(() => _preserveMetadata = enabled),
          rememberAsDefault: _rememberAsDefault,
          onRememberAsDefaultChanged: (checked) =>
              setState(() => _rememberAsDefault = checked),
          onChanged: (next) => setState(() => _draft = next),
        ),
      ],
      footer: AdaptiveFormFooter(
        primary: FilledButton.icon(
          key: const ValueKey('save-format-export-confirm'),
          onPressed: () => Navigator.of(context).pop(
            ImageSaveFormatExportChoice(
              config: _draft.copyWith(jpegEmbedMetadata: _preserveMetadata),
              rememberAsDefault: _rememberAsDefault,
              stripMetadata: !_preserveMetadata,
            ),
          ),
          icon: const Icon(Icons.save_as_rounded),
          label: Text(l10n.saveFormat_continueExport),
        ),
      ),
    );
  }
}
