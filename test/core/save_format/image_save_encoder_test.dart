import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/save_format/image_save_encoder.dart';
import 'package:nai_launcher/core/save_format/image_save_format.dart';
import 'package:nai_launcher/core/save_format/image_save_scene_rule.dart';
import 'package:nai_launcher/core/utils/exif_container.dart';
import 'package:nai_launcher/core/utils/image_file_signature.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';

Uint8List _makeGradientPng({int width = 32, int height = 32}) {
  final image = img.Image(width: width, height: height, numChannels: 3);
  for (final pixel in image) {
    pixel
      ..r = (pixel.x * 255) ~/ width
      ..g = (pixel.y * 255) ~/ height
      ..b = ((pixel.x + pixel.y) * 127) ~/ (width + height);
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _makeTransparentPng({int r = 0, int g = 0, int b = 0}) {
  final image = img.Image(width: 8, height: 8, numChannels: 4);
  for (final pixel in image) {
    pixel
      ..r = r
      ..g = g
      ..b = b
      ..a = 0;
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _embedNaiPng(
  Uint8List pngBytes, {
  required String prompt,
  int seed = 123456,
  Map<String, dynamic> extraCommentFields = const {},
}) {
  final comment = jsonEncode({
    'prompt': prompt,
    'uc': 'lowres, bad anatomy',
    'seed': seed,
    'steps': 28,
    'width': 32,
    'height': 32,
    'scale': 5.0,
    'sampler': 'k_euler_ancestral',
    'noise_schedule': 'karras',
    ...extraCommentFields,
  });
  return UnifiedMetadataParser.embedTextChunks(pngBytes, {
    'Comment': comment,
    'Description': prompt,
    'Software': 'NovelAI',
    'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
  });
}

void main() {
  group('ImageSaveEncoder', () {
    test('encodes PNG to genuine JPEG bytes rather than renaming PNG', () {
      final sourcePng = _makeGradientPng();
      const config = ImageSaveFormatConfig(
        format: ImageSaveFileFormat.jpg,
        jpegQuality: 88,
      );

      final encoded = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: config,
      );

      expect(UnifiedMetadataParser.isPngHeader(encoded), isFalse);
      expect(ExifContainer.isJpeg(encoded), isTrue);
      expect(detectImageExtensionFromHeader(encoded), '.jpg');

      final decoded = img.decodeJpg(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.width, 32);
      expect(decoded.height, 32);
    });

    test('quality and chroma settings materially affect JPEG output', () {
      final sourcePng = _makeGradientPng(width: 64, height: 64);

      final lowQuality = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 30,
          jpegChroma: JpegChromaSubsampling.yuv420,
          jpegEmbedMetadata: false,
        ),
      );
      final highQuality = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 98,
          jpegChroma: JpegChromaSubsampling.yuv444,
          jpegEmbedMetadata: false,
        ),
      );

      expect(ExifContainer.isJpeg(lowQuality), isTrue);
      expect(ExifContainer.isJpeg(highQuality), isTrue);
      expect(lowQuality.length, lessThan(highQuality.length));
      expect(img.decodeJpg(lowQuality), isNotNull);
      expect(img.decodeJpg(highQuality), isNotNull);
    });

    test('flattens transparent PNG onto chosen JPEG matte background', () {
      final transparentBlackRgb = _makeTransparentPng(r: 0, g: 0, b: 0);
      final transparentWhiteRgb = _makeTransparentPng(r: 255, g: 255, b: 255);

      final onWhite = ImageSaveEncoder.encodeSync(
        sourceBytes: transparentBlackRgb,
        config: const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 100,
          jpegMatteBackground: JpegMatteBackground.white,
          jpegEmbedMetadata: false,
        ),
      );
      final onBlack = ImageSaveEncoder.encodeSync(
        sourceBytes: transparentWhiteRgb,
        config: const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 100,
          jpegMatteBackground: JpegMatteBackground.black,
          jpegEmbedMetadata: false,
        ),
      );

      final whitePixel = img.decodeJpg(onWhite)!.getPixel(4, 4);
      final blackPixel = img.decodeJpg(onBlack)!.getPixel(4, 4);

      expect(whitePixel.r, greaterThan(245));
      expect(whitePixel.g, greaterThan(245));
      expect(whitePixel.b, greaterThan(245));
      expect(blackPixel.r, lessThan(10));
      expect(blackPixel.g, lessThan(10));
      expect(blackPixel.b, lessThan(10));
    });

    test(
      'embeds NovelAI metadata into JPEG EXIF readable by UnifiedMetadataParser',
      () {
        final sourcePng = _embedNaiPng(
          _makeGradientPng(),
          prompt: '1girl, solo, 星空的少女, masterpiece',
          seed: 987654321,
        );

        final jpgWithMeta = ImageSaveEncoder.encodeSync(
          sourceBytes: sourcePng,
          config: const ImageSaveFormatConfig(
            format: ImageSaveFileFormat.jpg,
            jpegQuality: 92,
            jpegEmbedMetadata: true,
          ),
        );

        expect(ExifContainer.isJpeg(jpgWithMeta), isTrue);
        final parsed = UnifiedMetadataParser.parseFromImage(jpgWithMeta);
        expect(parsed.success, isTrue);
        expect(parsed.metadata?.prompt, '1girl, solo, 星空的少女, masterpiece');
        expect(parsed.metadata?.negativePrompt, 'lowres, bad anatomy');
        expect(parsed.metadata?.seed, 987654321);
        expect(parsed.metadata?.steps, 28);
        expect(parsed.metadata?.source, 'NovelAI Diffusion V4.5 4BDE2A90');

        final jpgWithoutMeta = ImageSaveEncoder.encodeSync(
          sourceBytes: sourcePng,
          config: const ImageSaveFormatConfig(
            format: ImageSaveFileFormat.jpg,
            jpegQuality: 92,
            jpegEmbedMetadata: false,
          ),
        );
        expect(
          UnifiedMetadataParser.parseFromImage(jpgWithoutMeta).success,
          isFalse,
        );
      },
    );

    test(
      'handles oversized Vibe payload without overflowing JPEG APP1 limit',
      () {
        final oversizedPng = _embedNaiPng(
          _makeGradientPng(),
          prompt: '1girl, huge vibe',
          seed: 777,
          extraCommentFields: {
            'reference_image_multiple': [List.filled(70000, 'A').join()],
          },
        );

        final jpgBytes = ImageSaveEncoder.encodeSync(
          sourceBytes: oversizedPng,
          config: const ImageSaveFormatConfig(
            format: ImageSaveFileFormat.jpg,
            jpegQuality: 90,
            jpegEmbedMetadata: true,
          ),
        );

        expect(ExifContainer.isJpeg(jpgBytes), isTrue);
        expect(img.decodeJpg(jpgBytes), isNotNull);
        final parsed = UnifiedMetadataParser.parseFromImage(jpgBytes);
        expect(parsed.success, isTrue);
        expect(parsed.metadata?.prompt, '1girl, huge vibe');
        expect(parsed.metadata?.seed, 777);
      },
    );

    test('converts JPEG back to genuine PNG and migrates EXIF metadata', () {
      final sourcePng = _embedNaiPng(
        _makeGradientPng(),
        prompt: '1boy, portrait',
        seed: 2026,
      );
      final sourceJpg = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 95,
          jpegEmbedMetadata: true,
        ),
      );

      final convertedPng = ImageSaveEncoder.encodeSync(
        sourceBytes: sourceJpg,
        config: ImageSaveFormatConfig.standard,
      );

      expect(UnifiedMetadataParser.isPngHeader(convertedPng), isTrue);
      expect(ExifContainer.isJpeg(convertedPng), isFalse);
      expect(img.decodePng(convertedPng), isNotNull);
      final parsed = UnifiedMetadataParser.parseFromPng(convertedPng);
      expect(parsed.success, isTrue);
      expect(parsed.metadata?.prompt, '1boy, portrait');
      expect(parsed.metadata?.seed, 2026);
    });

    test('passes PNG bytes through untouched when target format is PNG', () {
      final sourcePng = _embedNaiPng(_makeGradientPng(), prompt: 'raw png');

      final output = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: ImageSaveFormatConfig.standard,
        fallbackMetadata: const NaiImageMetadata(prompt: 'ignored', seed: 1),
      );

      expect(identical(output, sourcePng), isTrue);
    });

    test('stripMetadata removes PNG metadata chunks and omits JPEG EXIF', () {
      final sourcePng = _embedNaiPng(
        _makeGradientPng(),
        prompt: 'secret prompt for social strip',
        seed: 556677,
      );

      final strippedPng = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: ImageSaveFormatConfig.standard,
        stripMetadata: true,
      );
      expect(UnifiedMetadataParser.isPngHeader(strippedPng), isTrue);
      expect(UnifiedMetadataParser.extractPngTextData(strippedPng), isEmpty);
      expect(UnifiedMetadataParser.parseFromPng(strippedPng).success, isFalse);

      final strippedJpg = ImageSaveEncoder.encodeSync(
        sourceBytes: sourcePng,
        config: const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 90,
          jpegEmbedMetadata: true,
        ),
        stripMetadata: true,
      );
      expect(ExifContainer.isJpeg(strippedJpg), isTrue);
      expect(
        UnifiedMetadataParser.parseFromImage(strippedJpg).success,
        isFalse,
      );
    });
  });

  group('ImageSaveSceneRule', () {
    test('encodes, decodes, and resolves format with stripMetadata', () {
      const rule = ImageSaveSceneRule(
        formatOverride: ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 85,
          jpegChroma: JpegChromaSubsampling.yuv420,
          jpegMatteBackground: JpegMatteBackground.black,
          jpegEmbedMetadata: true,
        ),
        stripMetadata: true,
      );
      final restored = ImageSaveSceneRule.decode(rule.encode());
      expect(restored, rule);

      final resolved = restored.resolveFormat(ImageSaveFormatConfig.standard);
      expect(resolved.format, ImageSaveFileFormat.jpg);
      expect(resolved.jpegQuality, 85);
      expect(resolved.jpegChroma, JpegChromaSubsampling.yuv420);
      expect(resolved.jpegEmbedMetadata, isFalse);

      final followResolved = ImageSaveSceneRule.followDefault.resolveFormat(
        const ImageSaveFormatConfig(
          format: ImageSaveFileFormat.jpg,
          jpegQuality: 91,
        ),
      );
      expect(followResolved.format, ImageSaveFileFormat.jpg);
      expect(followResolved.jpegQuality, 91);
    });
  });
}
