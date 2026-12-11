import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/save_format/image_save_scene_rule.dart';
import '../../../core/save_naming/save_name_context.dart';
import '../../../core/utils/image_save_utils.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/dlss/dlss_options.dart';
import '../../adaptive/adaptive_presenter.dart';
import '../../providers/dlss_provider.dart';
import '../../providers/generation/derivative_image_adopter.dart';
import '../../providers/image_save_settings_provider.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/image_comparison_view.dart';
import '../../adaptive/window_size_class.dart';
import '../mosaic/mosaic_editor_launcher.dart';
import '../settings/widgets/save_format/save_format_messages.dart';
import '../settings/widgets/save_format/save_scene_rule_form.dart';
import '../watermark/watermark_editor_launcher.dart';
import 'dlss_error_view.dart';
import 'dlss_preset_editor.dart';
import '../settings/settings_screen.dart';
import '../settings/settings_section.dart';
import 'dlss_environment_card.dart';

Future<void> showDlssEnhancement(
  BuildContext context,
  Uint8List bytes, {
  String? sourceFileName,
  String? sourcePath,
}) => AdaptivePresenter.showForm<void>(
  context: context,
  title: context.l10n.dlss_title,
  dialogWidth: 1200,
  expandCompact: true,
  barrierDismissible: false,
  builder: (context, scrollController) => DlssEnhancementPanel(
    source: bytes,
    scrollController: scrollController,
    sourceFileName: sourceFileName,
    sourcePath: sourcePath,
  ),
);

class DlssEnhancementPanel extends ConsumerStatefulWidget {
  const DlssEnhancementPanel({
    super.key,
    required this.source,
    required this.scrollController,
    this.sourceFileName,
    this.sourcePath,
  });
  final Uint8List source;
  final ScrollController scrollController;
  final String? sourceFileName;
  final String? sourcePath;
  @override
  ConsumerState<DlssEnhancementPanel> createState() =>
      _DlssEnhancementPanelState();
}

class _DlssEnhancementPanelState extends ConsumerState<DlssEnhancementPanel> {
  late DlssOptions _options;
  late final DlssController _controller;
  Uint8List? _result;
  String? _savedPath;
  bool _running = false;
  bool _finalizing = false;
  bool _saving = false;
  bool _openingDerivative = false;
  Object? _error;
  bool _saveError = false;
  ImageSaveSceneRule? _sceneRuleOverride;
  final _comparisonKey = GlobalKey();
  Completer<void>? _cancelled;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(dlssProvider);
    _options = _controller.options;
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _cancel() {
    if (_cancelled != null && !_cancelled!.isCompleted) _cancelled!.complete();
  }

  Future<void> _run() async {
    _options = _controller.options;
    setState(() {
      _running = true;
      _finalizing = false;
      _saveError = false;
      _error = null;
      _savedPath = null;
    });
    _cancelled = Completer<void>();
    try {
      final result = await _controller.enhance(
        widget.source,
        _options,
        cancelled: _cancelled!.future,
        onFinalizing: () {
          if (mounted) setState(() => _finalizing = true);
        },
      );
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String? get _effectiveSourcePath {
    final saved = _savedPath;
    if (saved != null && saved.isNotEmpty) return saved;
    final source = widget.sourcePath;
    if (source != null && source.isNotEmpty) return source;
    return null;
  }

  Future<String> _resolveDerivativeFileName(
    Uint8List bytes, {
    String? preferredPath,
  }) async {
    if (preferredPath != null && preferredPath.isNotEmpty) {
      final base = p.basename(preferredPath);
      if (base.isNotEmpty) return base;
    }
    final explicit = widget.sourceFileName?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    try {
      final naming = ref.read(imageSaveSettingsNotifierProvider).naming;
      return await ImageSaveUtils.galleryFileName(
        bytes: bytes,
        naming: naming,
        context: SaveNameContext(createdAt: DateTime.now()),
      );
    } catch (_) {
      return 'dlss_enhanced.png';
    }
  }

  Future<void> _openDerivativeEditor({required bool mosaic}) async {
    final bytes = _result;
    if (bytes == null || _running || _saving || _openingDerivative) return;
    setState(() => _openingDerivative = true);
    try {
      final effectiveSourcePath = _effectiveSourcePath;
      final fileName = await _resolveDerivativeFileName(
        bytes,
        preferredPath: effectiveSourcePath,
      );
      if (!mounted) return;
      if (mosaic) {
        await MosaicEditorLauncher.open(
          context: context,
          sourceBytes: bytes,
          sourceFileName: fileName,
          sourcePath: effectiveSourcePath,
        );
      } else {
        await WatermarkEditorLauncher.open(
          context: context,
          sourceBytes: bytes,
          sourceFileName: fileName,
          sourcePath: effectiveSourcePath,
        );
      }
    } finally {
      if (mounted) setState(() => _openingDerivative = false);
    }
  }

  Future<void> _editSaveRule() async {
    final saveSettings = ref.read(imageSaveSettingsNotifierProvider);
    final current =
        _sceneRuleOverride ?? saveSettings.ruleFor(ImageSaveScene.dlss);
    final choice = await showSaveSceneRuleForm(
      context,
      scene: ImageSaveScene.dlss,
      initialRule: current,
      defaultConfig: saveSettings.formatConfig,
      initialPreserveMetadata: !current.stripMetadata,
      showSaveAsDefaultOption: true,
      initialSaveAsDefault: true,
    );
    if (choice == null || !mounted) return;
    final nextRule = choice.rule.copyWith(
      stripMetadata: !choice.preserveMetadata,
    );
    if (choice.saveAsDefault) {
      await ref
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setSceneRule(ImageSaveScene.dlss, nextRule);
      if (mounted) setState(() => _sceneRuleOverride = null);
    } else {
      setState(() => _sceneRuleOverride = nextRule);
    }
  }

  Future<void> _save() async {
    final bytes = _result;
    if (bytes == null) return;
    setState(() {
      _saving = true;
      _saveError = true;
      _error = null;
    });
    try {
      final saveSettings = ref.read(imageSaveSettingsNotifierProvider);
      final effectiveRule =
          _sceneRuleOverride ?? saveSettings.ruleFor(ImageSaveScene.dlss);
      final formatOverride = effectiveRule.isDefault
          ? null
          : effectiveRule.resolveFormat(saveSettings.formatConfig);
      final adopted = await ref
          .read(derivativeImageAdopterProvider)
          .adopt(
            result: bytes,
            source: widget.source,
            formatConfigOverride: formatOverride,
            stripMetadata: effectiveRule.stripMetadata,
          );
      final path = adopted?.filePath;
      if (!mounted) return;
      if (path == null) {
        setState(() {
          _error = StateError(
            'The enhanced image was kept in history but could not be saved',
          );
        });
      } else {
        _savedPath = path;
        AppToast.success(context, '${context.l10n.common_success}\n$path');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dlssProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= WindowSizeClass.expandedMinWidth;
        final preview = _preview();
        final controls = _controls(state);
        if (wide) {
          return SizedBox(
            height: constraints.maxHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: preview,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: SingleChildScrollView(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.all(20),
                      child: controls,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return SingleChildScrollView(
          controller: widget.scrollController,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _preview(
                viewportHeight: (MediaQuery.sizeOf(context).height * 0.42)
                    .clamp(200, 420),
              ),
              const SizedBox(height: 20),
              controls,
            ],
          ),
        );
      },
    );
  }

  Widget _preview({double? viewportHeight}) {
    final l10n = context.l10n;
    final result = _result;
    final image = ImageComparisonView(
      key: _comparisonKey,
      sourceImageBytes: widget.source,
      generatedImageBytes: result ?? widget.source,
      fit: BoxFit.contain,
      showPixelScaleControls: true,
      viewportHeight: viewportHeight,
    );
    return Column(
      mainAxisSize: viewportHeight == null
          ? MainAxisSize.max
          : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Visibility(
              visible: result != null,
              maintainSize: true,
              maintainState: true,
              maintainAnimation: true,
              child: Text(l10n.dlss_result),
            ),
            Text(l10n.dlss_original),
          ],
        ),
        const SizedBox(height: 12),
        if (viewportHeight == null) Expanded(child: image) else image,
        const SizedBox(height: 12),
        Text(
          l10n.dlss_compareHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _controls(DlssController state) {
    final l10n = context.l10n;
    final saveSettings = ref.watch(imageSaveSettingsNotifierProvider);
    final effectiveRule =
        _sceneRuleOverride ?? saveSettings.ruleFor(ImageSaveScene.dlss);
    final preserveMetadata = !effectiveRule.stripMetadata;
    final canExport =
        _result != null && !_running && !_saving && !_openingDerivative;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.dlss_previewHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (!state.enabled) ...[
          const SizedBox(height: 12),
          Text(
            state.ready
                ? l10n.dlss_disabled
                : dlssAvailabilityLabel(l10n, state.environment.availability),
          ),
        ],
        const SizedBox(height: 20),
        DlssPresetEditor(enabled: !_running),
        if (_error != null)
          DlssErrorView(
            error: _error!,
            summary: _saveError ? l10n.dlss_saveFailed : null,
          ),
        if (_running) ...[
          const LinearProgressIndicator(),
          Text(_finalizing ? l10n.dlss_finalizing : l10n.dlss_running),
        ],
        const SizedBox(height: 16),
        SaveSceneFormatRow(
          key: const ValueKey('dlss-output-format-row'),
          compact: true,
          enabled: !_running && !_saving && !_openingDerivative,
          title: l10n.settings_saveFormatSceneOutputTile,
          summary: l10n.saveSceneRuleSummary(
            effectiveRule,
            defaultConfig: saveSettings.formatConfig,
            preserveMetadata: preserveMetadata,
          ),
          preserveMetadata: preserveMetadata,
          onTap: _editSaveRule,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('dlss-run'),
          onPressed: _running || _openingDerivative || !state.enabled
              ? null
              : _run,
          icon: const Icon(Icons.tonality_outlined),
          label: Text(l10n.dlss_run),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const Key('dlss-save-copy'),
          onPressed: canExport ? _save : null,
          icon: const Icon(Icons.save_alt),
          label: Text(l10n.dlss_saveCopy),
        ),
        const SizedBox(height: 4),
        _derivativeActions(canExport: canExport),
        const SizedBox(height: 4),
        if (_running)
          TextButton(onPressed: _cancel, child: Text(l10n.common_cancel)),
        TextButton(
          onPressed: _running || _openingDerivative
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(
                      initialSection: SettingsSection.integrations,
                      initiallyShowDlss: true,
                    ),
                  ),
                ),
          child: Text(l10n.dlss_runtime),
        ),
      ],
    );
  }

  Widget _derivativeActions({required bool canExport}) {
    final l10n = context.l10n;
    final buttonStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );
    final watermarkButton = OutlinedButton.icon(
      key: const Key('dlss-create-watermark'),
      style: buttonStyle,
      onPressed: canExport ? () => _openDerivativeEditor(mosaic: false) : null,
      icon: const Icon(Icons.branding_watermark_outlined, size: 18),
      label: Text(l10n.watermark_actionCreate),
    );
    final mosaicButton = OutlinedButton.icon(
      key: const Key('dlss-create-mosaic'),
      style: buttonStyle,
      onPressed: canExport ? () => _openDerivativeEditor(mosaic: true) : null,
      icon: const Icon(Icons.grid_on_rounded, size: 18),
      label: Text(l10n.mosaic_actionCreate),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final sideBySide = constraints.maxWidth >= 360 && textScale <= 1.25;
        if (sideBySide) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: watermarkButton),
                const SizedBox(width: 8),
                Expanded(child: mosaicButton),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            watermarkButton,
            const SizedBox(height: 8),
            mosaicButton,
          ],
        );
      },
    );
  }
}
