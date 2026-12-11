import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/save_format/image_save_format.dart';
import '../../../core/utils/localization_extension.dart';
import '../../adaptive/interaction_policy.dart';
import '../../providers/image_save_settings_provider.dart';
import '../../screens/settings/widgets/save_format/save_format_form.dart';
import '../../screens/settings/widgets/save_format/save_format_messages.dart';
import '../../themes/core/layered_surface_style.dart';

enum _SaveFormatQuickAction { png, jpg, openSettings }

/// 生成区“自动保存”旁的紧凑保存格式快捷切换控件。
///
/// 点击弹出原生菜单：可一键在 PNG / JPG 之间切换，或直接打开完整格式与编码参数弹窗。
class SaveFormatQuickChip extends ConsumerWidget {
  const SaveFormatQuickChip({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final formatConfig = ref.watch(
      imageSaveSettingsNotifierProvider.select(
        (settings) => settings.formatConfig,
      ),
    );
    final isJpg = formatConfig.isJpg;
    final summary = l10n.saveFormatSummary(formatConfig);
    final badgeLabel = l10n.saveFormatShortBadge(
      formatConfig,
      compact: compact,
    );
    final minExtent = compact
        ? 32.0
        : context.interactionPolicy.minimumControlExtent
              .clamp(34.0, 44.0)
              .toDouble();

    final backgroundColor = isJpg
        ? colorScheme.primaryContainer
        : controlSurfaceColor(colorScheme);
    final foregroundColor = isJpg
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;

    return Tooltip(
      message: l10n.saveFormat_quickTooltip(summary),
      preferBelow: true,
      child: PopupMenuButton<_SaveFormatQuickAction>(
        key: const ValueKey('save-format-quick-chip'),
        tooltip: '',
        offset: const Offset(0, 38),
        onSelected: (action) => _handleAction(context, ref, action),
        itemBuilder: (menuContext) => [
          PopupMenuItem<_SaveFormatQuickAction>(
            value: _SaveFormatQuickAction.png,
            child: _FormatMenuRow(
              label: l10n.saveFormat_pngMenuOption,
              selected: formatConfig.isPng,
            ),
          ),
          PopupMenuItem<_SaveFormatQuickAction>(
            value: _SaveFormatQuickAction.jpg,
            child: _FormatMenuRow(
              label: l10n.saveFormat_jpgMenuOption(formatConfig.jpegQuality),
              selected: formatConfig.isJpg,
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem<_SaveFormatQuickAction>(
            value: _SaveFormatQuickAction.openSettings,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.tune_rounded, size: 18),
                const SizedBox(width: 10),
                Text(l10n.saveFormat_moreSettings),
              ],
            ),
          ),
        ],
        child: Semantics(
          button: true,
          label: '${l10n.settings_saveFormat}: $badgeLabel',
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minExtent),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 11,
                vertical: compact ? 5 : 7,
              ),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    badgeLabel,
                    style: TextStyle(
                      color: foregroundColor,
                      fontWeight: FontWeight.w600,
                      fontSize: compact ? 11.5 : 12.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(width: compact ? 2 : 3),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: compact ? 15 : 16,
                    color: foregroundColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    _SaveFormatQuickAction action,
  ) async {
    HapticFeedback.selectionClick();
    final notifier = ref.read(imageSaveSettingsNotifierProvider.notifier);
    switch (action) {
      case _SaveFormatQuickAction.png:
        await notifier.setFormat(ImageSaveFileFormat.png);
      case _SaveFormatQuickAction.jpg:
        await notifier.setFormat(ImageSaveFileFormat.jpg);
      case _SaveFormatQuickAction.openSettings:
        final current = ref.read(imageSaveSettingsNotifierProvider).formatConfig;
        final updated = await showSaveFormatForm(context, initial: current);
        if (updated != null) {
          await notifier.setFormatConfig(updated);
        }
    }
  }
}

class _FormatMenuRow extends StatelessWidget {
  const _FormatMenuRow({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 18,
          child: selected
              ? Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                )
              : null,
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: selected
              ? theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
      ],
    );
  }
}
