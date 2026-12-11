import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/save_format/image_save_format.dart';
import '../../../../../core/save_format/image_save_scene_rule.dart';
import '../../../../../core/utils/localization_extension.dart';
import '../../../../adaptive/adaptive_form_footer.dart';
import '../../../../adaptive/adaptive_presenter.dart';
import '../../../../adaptive/content_sized_adaptive_form.dart';
import '../../../../providers/image_save_settings_provider.dart';
import '../../../../providers/mosaic_settings_provider.dart';
import '../../../../providers/watermark_settings_provider.dart';
import '../../../../themes/design_tokens.dart';
import '../../../../widgets/common/horizontal_segmented_control.dart';
import '../settings_card.dart';
import 'save_format_editor.dart';
import 'save_format_messages.dart';

enum _SceneFormatMode { followDefault, png, jpg }

/// 单个场景保存格式与元数据编辑结果。
@immutable
class ImageSaveSceneRuleChoice {
  const ImageSaveSceneRuleChoice({
    required this.rule,
    required this.preserveMetadata,
    required this.saveAsDefault,
  });

  final ImageSaveSceneRule rule;
  final bool preserveMetadata;
  final bool saveAsDefault;
}

/// 弹出单个场景（DLSSNR / 水印 / 打码 / 放大）的格式与元数据设置窗。
Future<ImageSaveSceneRuleChoice?> showSaveSceneRuleForm(
  BuildContext context, {
  required ImageSaveScene scene,
  required ImageSaveSceneRule initialRule,
  required ImageSaveFormatConfig defaultConfig,
  required bool initialPreserveMetadata,
  bool showSaveAsDefaultOption = false,
  bool initialSaveAsDefault = false,
}) => AdaptivePresenter.showForm<ImageSaveSceneRuleChoice>(
  context: context,
  title: context.l10n.saveSceneTitle(scene),
  dialogWidth: 560,
  headerScrollsWithContent: true,
  builder: (context, scrollController) => _SaveSceneRuleForm(
    scene: scene,
    initialRule: initialRule,
    defaultConfig: defaultConfig,
    initialPreserveMetadata: initialPreserveMetadata,
    showSaveAsDefaultOption: showSaveAsDefaultOption,
    initialSaveAsDefault: initialSaveAsDefault,
    scrollController: scrollController,
  ),
);

/// 汇总展示并配置全部 4 个派生/增强场景的保存规则。
Future<void> showSaveSceneRulesDialog(BuildContext context) =>
    AdaptivePresenter.showForm<void>(
      context: context,
      title: context.l10n.settings_saveFormatSceneRules,
      dialogWidth: 560,
      headerScrollsWithContent: true,
      builder: (context, scrollController) =>
          _SaveSceneRulesOverview(scrollController: scrollController),
    );

/// 供设置页「图片存储」使用的集中入口，一眼查看并修改各场景独立规则。
class SaveSceneRulesTile extends ConsumerWidget {
  const SaveSceneRulesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saveSettings = ref.watch(imageSaveSettingsNotifierProvider);
    final customCount = ImageSaveScene.values
        .where((scene) => !saveSettings.ruleFor(scene).isDefault)
        .length;
    final l10n = context.l10n;
    final subtitle = customCount > 0
        ? '${l10n.settings_saveFormatSceneRulesSubtitle} ($customCount/${ImageSaveScene.values.length})'
        : l10n.settings_saveFormatSceneRulesSubtitle;
    return ListTile(
      key: const ValueKey('save-scene-rules-tile'),
      leading: const Icon(Icons.tune_rounded),
      title: Text(l10n.settings_saveFormatSceneRules),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showSaveSceneRulesDialog(context),
    );
  }
}

/// 嵌入在 DLSSNR / 放大 / 设置卡片中的紧凑原生格式与元数据入口行。
class SaveSceneFormatRow extends StatelessWidget {
  const SaveSceneFormatRow({
    super.key,
    required this.title,
    required this.summary,
    required this.preserveMetadata,
    required this.onTap,
    this.enabled = true,
    this.compact = false,
  });

  final String title;
  final String summary;
  final bool preserveMetadata;
  final VoidCallback? onTap;
  final bool enabled;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final interactive = enabled && onTap != null;
    if (compact) {
      return Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: interactive ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  preserveMetadata
                      ? Icons.photo_filter_outlined
                      : Icons.cleaning_services_outlined,
                  size: 18,
                  color: interactive
                      ? theme.colorScheme.primary
                      : theme.disabledColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: interactive
                              ? theme.colorScheme.onSurface
                              : theme.disabledColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: interactive
                              ? theme.colorScheme.onSurfaceVariant
                              : theme.disabledColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: interactive
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.disabledColor,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListTile(
      enabled: interactive,
      leading: Icon(
        preserveMetadata
            ? Icons.photo_filter_outlined
            : Icons.cleaning_services_outlined,
      ),
      title: Text(title),
      subtitle: Text(
        summary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: interactive ? onTap : null,
    );
  }
}

/// 编辑器底栏「保存副本」旁的紧凑格式徽章按钮，一键查看/切换输出格式与元数据策略。
class SaveSceneFormatBadge extends StatelessWidget {
  const SaveSceneFormatBadge({
    super.key,
    required this.formatConfig,
    required this.preserveMetadata,
    required this.tooltip,
    required this.onPressed,
    this.compact = false,
  });

  final ImageSaveFormatConfig formatConfig;
  final bool preserveMetadata;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = l10n.saveFormatShortBadge(formatConfig, compact: compact);
    final icon = preserveMetadata
        ? Icons.photo_filter_outlined
        : Icons.cleaning_services_outlined;
    return Tooltip(
      message: tooltip,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: 8,
          ),
          minimumSize: const Size(0, 36),
        ),
        icon: Icon(icon, size: 16),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// 汇总展示并配置全部 4 个派生/增强场景的保存规则卡片（可直接嵌入保存格式设置窗）。
class SaveSceneRulesCard extends ConsumerWidget {
  const SaveSceneRulesCard({super.key, this.defaultFormatPreview});

  /// 当外层表单正在编辑默认保存格式草稿时，实时按草稿展示“跟随默认”的解析结果。
  final ImageSaveFormatConfig? defaultFormatPreview;

  Future<void> _editScene(
    BuildContext context,
    WidgetRef ref,
    ImageSaveScene scene,
  ) async {
    final saveSettings = ref.read(imageSaveSettingsNotifierProvider);
    final rule = saveSettings.ruleFor(scene);
    final preserveMetadata = _readPreserveMetadata(ref, scene, rule);

    final choice = await showSaveSceneRuleForm(
      context,
      scene: scene,
      initialRule: rule,
      defaultConfig: defaultFormatPreview ?? saveSettings.formatConfig,
      initialPreserveMetadata: preserveMetadata,
    );
    if (choice == null || !context.mounted) return;
    await _persistSceneChoice(ref, scene, choice);
  }

  bool _readPreserveMetadata(
    WidgetRef ref,
    ImageSaveScene scene,
    ImageSaveSceneRule rule,
  ) {
    return switch (scene) {
      ImageSaveScene.watermark =>
        ref.read(watermarkSettingsProvider).configuration.preserveMetadata,
      ImageSaveScene.mosaic =>
        ref.read(mosaicSettingsProvider).configuration.preserveMetadata,
      ImageSaveScene.dlss || ImageSaveScene.upscale => !rule.stripMetadata,
    };
  }

  Future<void> _persistSceneChoice(
    WidgetRef ref,
    ImageSaveScene scene,
    ImageSaveSceneRuleChoice choice,
  ) async {
    final saveNotifier = ref.read(imageSaveSettingsNotifierProvider.notifier);
    switch (scene) {
      case ImageSaveScene.watermark:
        await saveNotifier.setSceneRule(
          scene,
          choice.rule.copyWith(stripMetadata: false),
        );
        final wmState = ref.read(watermarkSettingsProvider);
        if (wmState.loadIssue == null &&
            wmState.configuration.preserveMetadata != choice.preserveMetadata) {
          await ref
              .read(watermarkSettingsProvider.notifier)
              .updateConfiguration(
                wmState.configuration.copyWith(
                  preserveMetadata: choice.preserveMetadata,
                ),
              );
        }
      case ImageSaveScene.mosaic:
        await saveNotifier.setSceneRule(
          scene,
          choice.rule.copyWith(stripMetadata: false),
        );
        final mosaicState = ref.read(mosaicSettingsProvider);
        if (mosaicState.loadIssue == null &&
            mosaicState.configuration.preserveMetadata !=
                choice.preserveMetadata) {
          await ref
              .read(mosaicSettingsProvider.notifier)
              .updateConfiguration(
                mosaicState.configuration.copyWith(
                  preserveMetadata: choice.preserveMetadata,
                ),
              );
        }
      case ImageSaveScene.dlss || ImageSaveScene.upscale:
        await saveNotifier.setSceneRule(
          scene,
          choice.rule.copyWith(stripMetadata: !choice.preserveMetadata),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final saveSettings = ref.watch(imageSaveSettingsNotifierProvider);
    final effectiveDefault = defaultFormatPreview ?? saveSettings.formatConfig;
    final wmPreserve = ref.watch(
      watermarkSettingsProvider.select(
        (state) => state.configuration.preserveMetadata,
      ),
    );
    final mosaicPreserve = ref.watch(
      mosaicSettingsProvider.select(
        (state) => state.configuration.preserveMetadata,
      ),
    );

    bool preserveFor(ImageSaveScene scene) => switch (scene) {
      ImageSaveScene.watermark => wmPreserve,
      ImageSaveScene.mosaic => mosaicPreserve,
      ImageSaveScene.dlss ||
      ImageSaveScene.upscale => !saveSettings.ruleFor(scene).stripMetadata,
    };

    IconData iconFor(ImageSaveScene scene) => switch (scene) {
      ImageSaveScene.dlss => Icons.tonality_outlined,
      ImageSaveScene.watermark => Icons.branding_watermark_outlined,
      ImageSaveScene.mosaic => Icons.grid_on_rounded,
      ImageSaveScene.upscale => Icons.zoom_out_map_rounded,
    };

    return SettingsCard(
      key: const ValueKey('save-scene-rules-card'),
      title: l10n.settings_saveFormatSceneRules,
      icon: Icons.tune_rounded,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.settings_saveFormatSceneRulesSubtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          for (final scene in ImageSaveScene.values)
            ListTile(
              key: ValueKey('save-scene-overview-${scene.id}'),
              leading: Icon(iconFor(scene)),
              title: Text(l10n.saveSceneTitle(scene)),
              subtitle: Text(
                l10n.saveSceneRuleSummary(
                  saveSettings.ruleFor(scene),
                  defaultConfig: effectiveDefault,
                  preserveMetadata: preserveFor(scene),
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _editScene(context, ref, scene),
            ),
        ],
      ),
    );
  }
}

class _SaveSceneRulesOverview extends StatelessWidget {
  const _SaveSceneRulesOverview({required this.scrollController});

  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    return ContentSizedAdaptiveForm(
      scrollController: scrollController,
      scrollViewKey: const ValueKey('save-scene-rules-overview-scroll'),
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      content: const [SaveSceneRulesCard()],
      footer: AdaptiveFormFooter(
        primary: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.common_close),
        ),
      ),
    );
  }
}

class _SaveSceneRuleForm extends StatefulWidget {
  const _SaveSceneRuleForm({
    required this.scene,
    required this.initialRule,
    required this.defaultConfig,
    required this.initialPreserveMetadata,
    required this.showSaveAsDefaultOption,
    required this.initialSaveAsDefault,
    required this.scrollController,
  });

  final ImageSaveScene scene;
  final ImageSaveSceneRule initialRule;
  final ImageSaveFormatConfig defaultConfig;
  final bool initialPreserveMetadata;
  final bool showSaveAsDefaultOption;
  final bool initialSaveAsDefault;
  final ScrollController scrollController;

  @override
  State<_SaveSceneRuleForm> createState() => _SaveSceneRuleFormState();
}

class _SaveSceneRuleFormState extends State<_SaveSceneRuleForm> {
  late _SceneFormatMode _mode;
  late ImageSaveFormatConfig _jpgDraft;
  late bool _preserveMetadata;
  late bool _saveAsDefault;

  @override
  void initState() {
    super.initState();
    final override = widget.initialRule.formatOverride;
    if (override == null) {
      _mode = _SceneFormatMode.followDefault;
      _jpgDraft = widget.defaultConfig.copyWith(
        format: ImageSaveFileFormat.jpg,
      );
    } else if (override.isPng) {
      _mode = _SceneFormatMode.png;
      _jpgDraft = override.copyWith(format: ImageSaveFileFormat.jpg);
    } else {
      _mode = _SceneFormatMode.jpg;
      _jpgDraft = override;
    }
    _preserveMetadata = widget.initialPreserveMetadata;
    _saveAsDefault = widget.initialSaveAsDefault;
  }

  ImageSaveSceneRule _buildRule() {
    final override = switch (_mode) {
      _SceneFormatMode.followDefault => null,
      _SceneFormatMode.png => ImageSaveFormatConfig.standard,
      _SceneFormatMode.jpg => _jpgDraft.copyWith(
        format: ImageSaveFileFormat.jpg,
        jpegEmbedMetadata: _preserveMetadata,
      ),
    };
    return ImageSaveSceneRule(
      formatOverride: override,
      stripMetadata: !widget.scene.usesExternalMetadataSetting &&
          !_preserveMetadata,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return ContentSizedAdaptiveForm(
      scrollController: widget.scrollController,
      scrollViewKey: const ValueKey('save-scene-rule-form-scroll'),
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      content: [
        SettingsCard(
          key: const ValueKey('save-scene-format-section'),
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
                  child: SegmentedButton<_SceneFormatMode>(
                    key: const ValueKey('save-scene-mode-segmented'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment<_SceneFormatMode>(
                        value: _SceneFormatMode.followDefault,
                        label: Text(l10n.settings_saveFormatFollowDefault),
                      ),
                      const ButtonSegment<_SceneFormatMode>(
                        value: _SceneFormatMode.png,
                        label: Text('PNG'),
                      ),
                      const ButtonSegment<_SceneFormatMode>(
                        value: _SceneFormatMode.jpg,
                        label: Text('JPG'),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (selection) {
                      if (selection.isEmpty) return;
                      setState(() => _mode = selection.first);
                    },
                  ),
                ),
                const SizedBox(height: DesignTokens.spacingSm),
                Text(
                  switch (_mode) {
                    _SceneFormatMode.followDefault =>
                      l10n.settings_saveFormatFollowDefaultHint(
                        l10n.saveFormatSummary(widget.defaultConfig),
                      ),
                    _SceneFormatMode.png =>
                      l10n.settings_saveFormatPngDescription,
                    _SceneFormatMode.jpg =>
                      l10n.settings_saveFormatJpgDescription,
                  },
                  style: secondaryStyle,
                ),
              ],
            ),
          ),
        ),
        if (_mode == _SceneFormatMode.jpg) ...[
          const SizedBox(height: DesignTokens.spacingMd),
          JpegEncodingSection(
            value: _jpgDraft,
            onChanged: (next) => setState(() => _jpgDraft = next),
            showMetadataSwitch: false,
          ),
        ],
        const SizedBox(height: DesignTokens.spacingMd),
        SaveMetadataPolicyCard(
          preserveMetadata: _preserveMetadata,
          onChanged: (enabled) => setState(() => _preserveMetadata = enabled),
        ),
        if (widget.showSaveAsDefaultOption) ...[
          const SizedBox(height: DesignTokens.spacingXs),
          CheckboxListTile(
            key: const ValueKey('save-scene-remember-default'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacingXs,
            ),
            controlAffinity: ListTileControlAffinity.leading,
            value: _saveAsDefault,
            onChanged: (checked) {
              if (checked != null) setState(() => _saveAsDefault = checked);
            },
            title: Text(l10n.settings_saveFormatRememberSceneDefault),
          ),
        ],
      ],
      footer: AdaptiveFormFooter(
        leading: [
          TextButton(
            key: const ValueKey('save-scene-restore-defaults'),
            onPressed: () => setState(() {
              _mode = _SceneFormatMode.followDefault;
              _jpgDraft = widget.defaultConfig.copyWith(
                format: ImageSaveFileFormat.jpg,
              );
              _preserveMetadata = !widget.scene.usesExternalMetadataSetting;
            }),
            child: Text(l10n.settings_saveFormatRestoreDefaults),
          ),
        ],
        primary: FilledButton(
          key: const ValueKey('save-scene-save-button'),
          onPressed: () => Navigator.of(context).pop(
            ImageSaveSceneRuleChoice(
              rule: _buildRule(),
              preserveMetadata: _preserveMetadata,
              saveAsDefault: _saveAsDefault,
            ),
          ),
          child: Text(l10n.common_save),
        ),
      ),
    );
  }
}
