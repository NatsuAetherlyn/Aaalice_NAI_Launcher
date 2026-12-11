import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/save_format/image_save_format.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/services/fixed_tag/fixed_tag_usage_record_store.dart';
import '../image_generation_provider.dart';

final derivativeImageAdopterProvider = Provider(DerivativeImageAdopter.new);

/// Keeps an image derived from one source (DLSS enhancement, agent upscale)
/// as the latest saved generation result.
final class DerivativeImageAdopter {
  DerivativeImageAdopter(this.ref);

  final Ref ref;

  /// Returns the registered history entry; its file path is null when the
  /// file could not be written. Null means the entry no longer exists.
  Future<GeneratedImage?> adopt({
    required Uint8List result,
    required Uint8List source,
    ImageSaveFormatConfig? formatConfigOverride,
    bool stripMetadata = false,
  }) async {
    final generation = ref.read(imageGenerationNotifierProvider.notifier);
    // Persisting before startup restore completes would evict older records.
    await generation.ensureGenerationHistoryRestored();
    final image = await generation.registerExternalImageEntry(
      result,
      // Bytes stay verbatim; params only seed filenames without metadata.
      params: const ImageParams(),
      comparisonSourceImage: source,
      saveToLocal: true,
      replaceCurrentDisplay: true,
      embedNaiMetadata: false,
      formatConfigOverride: formatConfigOverride,
      stripMetadata: stripMetadata,
    );
    // Records key on content hash, not the saved file: use the actually written
    // bytes so format re-encoding / metadata stripping keeps the link valid.
    await FixedTagUsageRecordStore().copyForDerivative(
      sourceBytes: source,
      outputBytes: image?.bytes ?? result,
    );
    return image;
  }
}
