import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/save_format/image_save_format.dart';
import '../../core/save_format/image_save_scene_rule.dart';
import '../../core/save_naming/image_save_naming.dart';
import '../../core/services/system_gallery_publisher.dart';
import '../../core/storage/local_storage_service.dart';

part 'image_save_settings_provider.g.dart';

/// 图片保存设置状态
class ImageSaveSettings {
  /// 自定义保存路径（null 表示使用默认路径）
  final String? customPath;

  /// 是否自动保存
  final bool autoSave;

  /// 保存时是否同时发布到系统相册
  final bool syncToSystemGallery;

  /// 图库保存的子文件夹与文件名规则
  final ImageSaveNaming naming;

  /// 图像保存格式与编码参数
  final ImageSaveFormatConfig formatConfig;

  /// 各派生/增强场景（DLSSNR / 水印 / 打码 / 放大）的独立保存规则
  final Map<ImageSaveScene, ImageSaveSceneRule> sceneRules;

  const ImageSaveSettings({
    this.customPath,
    this.autoSave = false,
    this.syncToSystemGallery = true,
    this.naming = ImageSaveNaming.standard,
    this.formatConfig = ImageSaveFormatConfig.standard,
    this.sceneRules = const {},
  });

  ImageSaveSceneRule ruleFor(ImageSaveScene scene) =>
      sceneRules[scene] ?? ImageSaveSceneRule.followDefault;

  ImageSaveFormatConfig resolveFormatFor(
    ImageSaveScene scene, {
    bool? effectiveStripMetadata,
  }) => ruleFor(scene).resolveFormat(
    formatConfig,
    effectiveStripMetadata: effectiveStripMetadata,
  );

  ImageSaveSettings copyWith({
    String? customPath,
    bool? autoSave,
    bool? syncToSystemGallery,
    ImageSaveNaming? naming,
    ImageSaveFormatConfig? formatConfig,
    Map<ImageSaveScene, ImageSaveSceneRule>? sceneRules,
    bool clearCustomPath = false,
  }) {
    return ImageSaveSettings(
      customPath: clearCustomPath ? null : (customPath ?? this.customPath),
      autoSave: autoSave ?? this.autoSave,
      syncToSystemGallery: syncToSystemGallery ?? this.syncToSystemGallery,
      naming: naming ?? this.naming,
      formatConfig: formatConfig ?? this.formatConfig,
      sceneRules: sceneRules ?? this.sceneRules,
    );
  }

  /// 是否使用自定义路径
  bool get hasCustomPath => customPath != null && customPath!.isNotEmpty;

  /// 获取显示用的路径（自定义路径或"默认"）
  String getDisplayPath(String defaultLabel) {
    return hasCustomPath ? customPath! : defaultLabel;
  }
}

/// 图片保存设置 Notifier
@Riverpod(keepAlive: true)
class ImageSaveSettingsNotifier extends _$ImageSaveSettingsNotifier {
  @override
  ImageSaveSettings build() {
    final storage = ref.read(localStorageServiceProvider);
    return ImageSaveSettings(
      customPath: storage.getImageSavePath(),
      autoSave: storage.getAutoSaveImages(),
      syncToSystemGallery: storage.getSyncImagesToSystemGallery(),
      naming: storage.getImageSaveNaming(),
      formatConfig: storage.getImageSaveFormatConfig(),
      sceneRules: Map.unmodifiable(storage.getImageSaveSceneRules()),
    );
  }

  /// 设置自定义保存路径
  Future<void> setCustomPath(String? path) async {
    final storage = ref.read(localStorageServiceProvider);
    if (path != null && path.isNotEmpty) {
      await storage.setImageSavePath(path);
      state = state.copyWith(customPath: path);
    } else {
      // 清除自定义路径，使用默认
      await storage.setImageSavePath('');
      state = state.copyWith(clearCustomPath: true);
    }
  }

  /// 重置为默认路径
  Future<void> resetToDefault() async {
    await setCustomPath(null);
  }

  /// 设置自动保存
  Future<void> setAutoSave(bool value) async {
    final storage = ref.read(localStorageServiceProvider);
    await storage.setAutoSaveImages(value);
    state = state.copyWith(autoSave: value);
  }

  /// 切换自动保存
  Future<void> toggleAutoSave() async {
    await setAutoSave(!state.autoSave);
  }

  Future<void> setSyncToSystemGallery(bool value) async {
    final storage = ref.read(localStorageServiceProvider);
    await storage.setSyncImagesToSystemGallery(value);
    state = state.copyWith(syncToSystemGallery: value);
  }

  Future<void> setNaming(ImageSaveNaming naming) async {
    final storage = ref.read(localStorageServiceProvider);
    await storage.setImageSaveNaming(naming);
    state = state.copyWith(naming: naming);
  }

  Future<void> setFormatConfig(ImageSaveFormatConfig config) async {
    final storage = ref.read(localStorageServiceProvider);
    await storage.setImageSaveFormatConfig(config);
    state = state.copyWith(formatConfig: config);
  }

  Future<void> setFormat(ImageSaveFileFormat format) async {
    if (state.formatConfig.format == format) return;
    await setFormatConfig(state.formatConfig.copyWith(format: format));
  }

  Future<void> setSceneRule(
    ImageSaveScene scene,
    ImageSaveSceneRule rule,
  ) async {
    final storage = ref.read(localStorageServiceProvider);
    await storage.setImageSaveSceneRule(scene, rule);
    state = state.copyWith(
      sceneRules: Map.unmodifiable({...state.sceneRules, scene: rule}),
    );
  }
}

/// 每次保存前读取，保证开关变更对下一次保存立即生效。
@riverpod
SystemGalleryPublisher systemGalleryPublisher(Ref ref) {
  return SystemGalleryPublisher(
    syncEnabled: ref.watch(
      imageSaveSettingsNotifierProvider.select(
        (settings) => settings.syncToSystemGallery,
      ),
    ),
  );
}
