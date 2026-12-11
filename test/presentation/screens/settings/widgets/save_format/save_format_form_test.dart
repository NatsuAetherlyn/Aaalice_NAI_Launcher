import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/save_format/image_save_format.dart';
import 'package:nai_launcher/core/save_format/image_save_scene_rule.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/save_format/save_format_form.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/save_format/save_format_tile.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/save_format/save_scene_rule_form.dart';

import '../../../../../helpers/memory_local_storage.dart';
import '../../../../../helpers/reachability_expectations.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _pumpHost(
  WidgetTester tester,
  MemoryLocalStorage storage, {
  double width = 1180,
  double height = 900,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [localStorageServiceProvider.overrideWithValue(storage)],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: ListView(children: const [SaveFormatTile()])),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _reveal(
  WidgetTester tester,
  Finder finder, {
  String scrollView = 'save-format-form-scroll',
}) async {
  await scrollUntilBuilt(tester, finder, _key(scrollView));
  await revealOnScreen(tester, finder);
}

void main() {
  testWidgets('tile edits format settings and persists JPG parameters', (
    tester,
  ) async {
    final storage = MemoryLocalStorage();
    await _pumpHost(tester, storage);

    expect(find.textContaining('PNG · 无损原图'), findsOneWidget);
    await tester.tap(_key('save-format-tile'));
    await tester.pumpAndSettle();

    expect(_key('save-format-jpeg-section'), findsNothing);
    await tester.tap(find.text('JPG'));
    await tester.pumpAndSettle();
    expect(_key('save-format-jpeg-section'), findsOneWidget);

    await _reveal(tester, find.text('4:2:0 标准体积'));
    await tester.tap(find.text('4:2:0 标准体积'));
    await tester.pumpAndSettle();

    await _reveal(tester, find.text('黑色'));
    await tester.tap(find.text('黑色'));
    await tester.pumpAndSettle();

    await _reveal(tester, _key('save-format-embed-metadata-switch'));
    await tester.tap(_key('save-format-embed-metadata-switch'));
    await tester.pumpAndSettle();

    await tester.tap(_key('save-format-save-button'));
    await tester.pumpAndSettle();

    expect(storage.values[StorageKeys.imageSaveFormat], 'jpg');
    expect(storage.values[StorageKeys.imageSaveJpegChroma], 'yuv420');
    expect(storage.values[StorageKeys.imageSaveJpegMatteBackground], 'black');
    expect(storage.values[StorageKeys.imageSaveJpegEmbedMetadata], isFalse);
    expect(find.textContaining('JPG · 画质 92% · 4:2:0 · 不含元数据'), findsOneWidget);
  });

  testWidgets('restore defaults resets draft back to PNG', (tester) async {
    final storage = MemoryLocalStorage()
      ..values[StorageKeys.imageSaveFormat] = 'jpg'
      ..values[StorageKeys.imageSaveJpegQuality] = 75;
    await _pumpHost(tester, storage);

    await tester.tap(_key('save-format-tile'));
    await tester.pumpAndSettle();
    expect(_key('save-format-jpeg-section'), findsOneWidget);

    await tester.tap(_key('save-format-restore-defaults'));
    await tester.pumpAndSettle();
    expect(_key('save-format-jpeg-section'), findsNothing);

    await tester.tap(_key('save-format-save-button'));
    await tester.pumpAndSettle();

    expect(storage.values[StorageKeys.imageSaveFormat], 'png');
    expect(
      storage.values[StorageKeys.imageSaveJpegQuality],
      ImageSaveFormatConfig.defaultJpegQuality,
    );
  });

  testWidgets('export picker returns chosen format and remember flag', (
    tester,
  ) async {
    ImageSaveFormatExportChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                result = await showImageSaveFormatPicker(
                  context,
                  initial: ImageSaveFormatConfig.standard,
                  imageCount: 3,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('将应用到已选中的 3 张图片'), findsOneWidget);
    await tester.tap(find.text('JPG'));
    await tester.pumpAndSettle();
    await _reveal(
      tester,
      _key('save-format-remember-default'),
      scrollView: 'save-format-export-form-scroll',
    );
    await tester.tap(_key('save-format-remember-default'));
    await tester.pumpAndSettle();

    await tester.tap(_key('save-format-export-confirm'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.config.format, ImageSaveFileFormat.jpg);
    expect(result!.rememberAsDefault, isTrue);
  });

  testWidgets('form stays overflow-free across 320-1600 widths and 3x text', (
    tester,
  ) async {
    for (final scenario in const [
      (width: 320.0, textScale: 1.0),
      (width: 600.0, textScale: 1.0),
      (width: 840.0, textScale: 1.0),
      (width: 1180.0, textScale: 1.0),
      (width: 1600.0, textScale: 1.0),
      (width: 360.0, textScale: 3.0),
    ]) {
      final storage = MemoryLocalStorage()
        ..values[StorageKeys.imageSaveFormat] = 'jpg';
      await _pumpHost(
        tester,
        storage,
        width: scenario.width,
        textScale: scenario.textScale,
      );
      await tester.tap(_key('save-format-tile'));
      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason: 'width=${scenario.width}, textScale=${scenario.textScale}',
      );
      expect(_key('save-format-section'), findsOneWidget);
      expect(_key('save-format-save-button'), findsOneWidget);

      await tester.tap(_key('save-format-save-button'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'scene rule form supports Follow default / PNG / JPG and strip metadata',
    (tester) async {
      ImageSaveSceneRuleChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  choice = await showSaveSceneRuleForm(
                    context,
                    scene: ImageSaveScene.dlss,
                    initialRule: ImageSaveSceneRule.followDefault,
                    defaultConfig: ImageSaveFormatConfig.standard,
                    initialPreserveMetadata: true,
                    showSaveAsDefaultOption: true,
                    initialSaveAsDefault: true,
                  );
                },
                child: const Text('OpenScene'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenScene'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('JPG'));
      await tester.pumpAndSettle();
      expect(_key('save-format-jpeg-section'), findsOneWidget);

      await _reveal(
        tester,
        _key('save-format-preserve-metadata-switch'),
        scrollView: 'save-scene-rule-form-scroll',
      );
      await tester.tap(_key('save-format-preserve-metadata-switch'));
      await tester.pumpAndSettle();

      await tester.tap(_key('save-scene-save-button'));
      await tester.pumpAndSettle();

      expect(choice, isNotNull);
      expect(choice!.rule.formatOverride?.format, ImageSaveFileFormat.jpg);
      expect(choice!.rule.stripMetadata, isTrue);
      expect(choice!.preserveMetadata, isFalse);
      expect(choice!.saveAsDefault, isTrue);
    },
  );
}
