import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/utils/localization_extension.dart';
import '../../../../providers/image_save_settings_provider.dart';
import 'save_format_form.dart';
import 'save_format_messages.dart';

/// 存储设置里的“保存格式”入口，副标题展示当前默认格式与主要编码参数。
class SaveFormatTile extends ConsumerWidget {
  const SaveFormatTile({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(imageSaveSettingsNotifierProvider.notifier);
    final result = await showSaveFormatForm(
      context,
      initial: ref.read(imageSaveSettingsNotifierProvider).formatConfig,
    );
    if (result == null) return;
    await notifier.setFormatConfig(result);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formatConfig = ref.watch(
      imageSaveSettingsNotifierProvider.select(
        (settings) => settings.formatConfig,
      ),
    );
    return ListTile(
      key: const ValueKey('save-format-tile'),
      leading: const Icon(Icons.photo_filter_outlined),
      title: Text(context.l10n.settings_saveFormat),
      subtitle: Text(
        context.l10n.saveFormatSummary(formatConfig),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _edit(context, ref),
    );
  }
}
