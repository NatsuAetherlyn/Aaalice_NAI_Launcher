import 'dart:convert';
import 'dart:typed_data';

import '../utils/exif_container.dart';
import '../utils/portable_logger.dart';

/// 构造并向 JPEG 注入与 NovelAI 官网及本应用 [ExifMetadataExtractor] 完全对齐的
/// EXIF APP1 元数据段。
///
/// 布局：
/// - IFD0：`ImageDescription (0x010E)`、`Model (0x0110, 存 Source)`、
///   `Software (0x0131)`、`ExifIFDPointer (0x8769)`（按标签升序排列）
/// - ExifIFD：`UserComment (0x9286)`，内容为 NovelAI 外层信封 JSON
///   （含 Description / Software / Source / Comment）
///
/// 始终严格校验 APP1 段总长 `<= 65535` 字节，绝不发生 16 位段长溢出。
abstract final class NovelAiExifWriter {
  static const String _logTag = 'NovelAiExifWriter';

  /// JPEG APP1 段长度字段是 uint16，包含自身 2 字节与 `Exif\0\0` 6 字节。
  static const int _maxApp1SegmentLength = 0xFFFF;
  static const int _maxTiffLength = _maxApp1SegmentLength - 2 - 6;
  static const int _maxDescriptionBytes = 4096;

  static const int _imageDescriptionTag = 0x010E;
  static const int _modelTag = 0x0110;
  static const int _softwareTag = 0x0131;
  static const int _exifIfdPointerTag = 0x8769;
  static const int _userCommentTag = 0x9286;
  static const int _ifdEntrySize = 12;

  /// 将 NovelAI 元数据写入 [jpegBytes] 的 EXIF APP1 段（替换已有 Exif APP1）。
  ///
  /// 若元数据过大无法装入单个 JPEG APP1 段，自动尝试紧凑编码与剔除大体积
  /// Vibe 编码字段；仍无法装入时记录告警并原样返回 [jpegBytes]。
  static Uint8List injectMetadata(
    Uint8List jpegBytes, {
    required String commentJson,
    String? description,
    String software = 'NovelAI',
    String? source,
  }) {
    if (!ExifContainer.isJpeg(jpegBytes) || commentJson.trim().isEmpty) {
      return jpegBytes;
    }

    final tiff = buildNovelAiTiff(
      commentJson: commentJson,
      description: description,
      software: software,
      source: source,
    );
    if (tiff == null) {
      PortableLogger.w(
        'NovelAI metadata exceeds JPEG APP1 64 KiB limit; saving JPEG without EXIF',
        _logTag,
      );
      return jpegBytes;
    }

    return injectExifTiff(jpegBytes, tiff);
  }

  /// 按体积递减策略构建可放入 JPEG APP1 的 TIFF 载荷；放不下时返回 null。
  static Uint8List? buildNovelAiTiff({
    required String commentJson,
    String? description,
    String software = 'NovelAI',
    String? source,
  }) {
    final normalizedSoftware = software.trim().isEmpty
        ? 'NovelAI'
        : software.trim();
    final normalizedSource = source?.trim();
    final normalizedDescription = description?.trim();

    final fullEnvelope = _buildEnvelopeJson(
      commentJson: commentJson,
      description: normalizedDescription,
      software: normalizedSoftware,
      source: normalizedSource,
    );

    // 1) 首选规范编码：纯 ASCII 用 ASCII\0\0\0，含非 ASCII 用 UNICODE\0 + UTF-16BE BOM。
    final preferred = _tryBuildTiff(
      userComment: _encodeUserCommentStandard(fullEnvelope),
      description: normalizedDescription,
      software: normalizedSoftware,
      source: normalizedSource,
    );
    if (preferred != null) return preferred;

    // 2) 若 UTF-16BE 超限，退到 ASCII\0\0\0 + UTF-8（ExifUserCommentDecoder 与官网均支持）。
    final utf8Full = _tryBuildTiff(
      userComment: _encodeUserCommentUtf8(fullEnvelope),
      description: normalizedDescription,
      software: normalizedSoftware,
      source: normalizedSource,
    );
    if (utf8Full != null) return utf8Full;

    // 3) 若含超大 Vibe 向量导致仍超限，剔除 reference_image_multiple 后重试，保留提示词与全部采样参数。
    final trimmedComment = _stripOversizedCommentFields(commentJson);
    if (trimmedComment != null) {
      final compactEnvelope = _buildEnvelopeJson(
        commentJson: trimmedComment,
        description: normalizedDescription,
        software: normalizedSoftware,
        source: normalizedSource,
      );
      final compactStandard = _tryBuildTiff(
        userComment: _encodeUserCommentStandard(compactEnvelope),
        description: normalizedDescription,
        software: normalizedSoftware,
        source: normalizedSource,
      );
      if (compactStandard != null) return compactStandard;

      final compactUtf8 = _tryBuildTiff(
        userComment: _encodeUserCommentUtf8(compactEnvelope),
        description: normalizedDescription,
        software: normalizedSoftware,
        source: normalizedSource,
      );
      if (compactUtf8 != null) return compactUtf8;
    }

    return null;
  }

  /// 将已构建好的 TIFF 载荷作为 `Exif\0\0` APP1 段写入 JPEG（移除旧 Exif APP1）。
  static Uint8List injectExifTiff(Uint8List jpegBytes, Uint8List tiffBytes) {
    if (!ExifContainer.isJpeg(jpegBytes)) {
      throw const FormatException('Target bytes are not a valid JPEG');
    }
    final segmentLength = tiffBytes.length + 8;
    if (segmentLength > _maxApp1SegmentLength) {
      throw RangeError.value(
        segmentLength,
        'segmentLength',
        'JPEG APP1 segment cannot exceed $_maxApp1SegmentLength bytes',
      );
    }

    final app1Segment = BytesBuilder(copy: false)
      ..addByte(0xFF)
      ..addByte(0xE1)
      ..addByte((segmentLength >> 8) & 0xFF)
      ..addByte(segmentLength & 0xFF)
      ..add(const [0x45, 0x78, 0x69, 0x66, 0x00, 0x00])
      ..add(tiffBytes);
    final app1Bytes = app1Segment.takeBytes();

    final output = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
    var offset = 2;
    var inserted = false;

    while (offset + 1 < jpegBytes.length) {
      if (jpegBytes[offset] != 0xFF) {
        if (!inserted) {
          output.add(app1Bytes);
          inserted = true;
        }
        output.add(Uint8List.sublistView(jpegBytes, offset));
        return output.takeBytes();
      }

      final markerStart = offset;
      while (offset < jpegBytes.length && jpegBytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= jpegBytes.length) {
        if (!inserted) {
          output.add(app1Bytes);
          inserted = true;
        }
        output.add(Uint8List.sublistView(jpegBytes, markerStart));
        return output.takeBytes();
      }

      final marker = jpegBytes[offset++];
      if (marker == ExifContainer.jpegStartOfScan ||
          marker == ExifContainer.jpegEndOfImage) {
        if (!inserted) {
          output.add(app1Bytes);
          inserted = true;
        }
        output.add(Uint8List.sublistView(jpegBytes, markerStart));
        return output.takeBytes();
      }

      // Standalone markers without a length field (TEM / RST0..RST7).
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        output.add(Uint8List.sublistView(jpegBytes, markerStart, offset));
        continue;
      }

      if (offset + 2 > jpegBytes.length) {
        if (!inserted) {
          output.add(app1Bytes);
          inserted = true;
        }
        output.add(Uint8List.sublistView(jpegBytes, markerStart));
        return output.takeBytes();
      }

      final segLen = (jpegBytes[offset] << 8) | jpegBytes[offset + 1];
      final segEnd = offset + segLen;
      if (segLen < 2 || segEnd > jpegBytes.length) {
        if (!inserted) {
          output.add(app1Bytes);
          inserted = true;
        }
        output.add(Uint8List.sublistView(jpegBytes, markerStart));
        return output.takeBytes();
      }

      final isExistingExifApp1 =
          marker == 0xE1 &&
          segLen >= 8 &&
          jpegBytes[offset + 2] == 0x45 &&
          jpegBytes[offset + 3] == 0x78 &&
          jpegBytes[offset + 4] == 0x69 &&
          jpegBytes[offset + 5] == 0x66 &&
          jpegBytes[offset + 6] == 0x00 &&
          jpegBytes[offset + 7] == 0x00;

      if (isExistingExifApp1) {
        if (!inserted) {
          output.add(app1Bytes);
          inserted = true;
        }
        offset = segEnd;
        continue;
      }

      output.add(Uint8List.sublistView(jpegBytes, markerStart, segEnd));
      offset = segEnd;

      // Place APP1 right after APP0 (JFIF) when present for maximum compatibility.
      if (!inserted && marker == 0xE0) {
        output.add(app1Bytes);
        inserted = true;
      }
    }

    if (!inserted) {
      output.add(app1Bytes);
    }
    if (offset < jpegBytes.length) {
      output.add(Uint8List.sublistView(jpegBytes, offset));
    }
    return output.takeBytes();
  }

  static String _buildEnvelopeJson({
    required String commentJson,
    required String? description,
    required String software,
    required String? source,
  }) {
    return jsonEncode({
      if (description != null && description.isNotEmpty)
        'Description': description,
      'Software': software,
      if (source != null && source.isNotEmpty) 'Source': source,
      'Comment': commentJson,
    });
  }

  static String? _stripOversizedCommentFields(String commentJson) {
    try {
      final decoded = jsonDecode(commentJson);
      if (decoded is! Map<String, dynamic>) return null;
      if (!decoded.containsKey('reference_image_multiple')) return null;
      final copy = Map<String, dynamic>.from(decoded)
        ..remove('reference_image_multiple');
      return jsonEncode(copy);
    } catch (_) {
      return null;
    }
  }

  static Uint8List? _tryBuildTiff({
    required List<int> userComment,
    required String? description,
    required String software,
    required String? source,
  }) {
    final safeDescription = _truncateUtf8(description, _maxDescriptionBytes);
    final ifd0 = <_IfdEntry>[
      if (safeDescription != null && safeDescription.isNotEmpty)
        _IfdEntry.ascii(_imageDescriptionTag, safeDescription),
      if (source != null && source.isNotEmpty)
        _IfdEntry.ascii(_modelTag, source),
      _IfdEntry.ascii(_softwareTag, software),
    ];
    final exifIfd = <_IfdEntry>[
      _IfdEntry.undefined(_userCommentTag, userComment),
    ];

    final tiff = _buildTiff(ifd0: ifd0, exifIfd: exifIfd);
    return tiff.length <= _maxTiffLength ? tiff : null;
  }

  static List<int> _encodeUserCommentStandard(String text) {
    final isPureAscii = text.codeUnits.every((unit) => unit < 0x80);
    if (isPureAscii) {
      return _encodeUserCommentUtf8(text);
    }
    final units = <int>[0xFEFF, ...text.codeUnits];
    final data = ByteData(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      data.setUint16(i * 2, units[i], Endian.big);
    }
    return <int>[
      ...const [0x55, 0x4E, 0x49, 0x43, 0x4F, 0x44, 0x45, 0x00], // UNICODE\0
      ...data.buffer.asUint8List(),
    ];
  }

  static List<int> _encodeUserCommentUtf8(String text) => <int>[
    ...const [0x41, 0x53, 0x43, 0x49, 0x49, 0x00, 0x00, 0x00], // ASCII\0\0\0
    ...utf8.encode(text),
  ];

  static String? _truncateUtf8(String? text, int maxBytes) {
    if (text == null || text.isEmpty) return null;
    final bytes = utf8.encode(text);
    if (bytes.length <= maxBytes) return text;
    var end = maxBytes;
    // Back off from UTF-8 continuation bytes so we never split a multi-byte rune.
    while (end > 0 && (bytes[end] & 0xC0) == 0x80) {
      end--;
    }
    return utf8.decode(bytes.sublist(0, end), allowMalformed: true);
  }

  static Uint8List _buildTiff({
    required List<_IfdEntry> ifd0,
    required List<_IfdEntry> exifIfd,
  }) {
    const endian = Endian.big;
    const ifd0Offset = 8;
    final ifd0WithPointerCount = ifd0.length + 1;
    final ifd0Size = 2 + ifd0WithPointerCount * _ifdEntrySize + 4;
    final ifd0Values = _valueAreaSize(ifd0, endian);
    final exifIfdOffset = ifd0Offset + ifd0Size + ifd0Values;

    final output = BytesBuilder(copy: false)
      ..add(const [0x4D, 0x4D]) // 'MM' big-endian
      ..add(_uint16(42, endian))
      ..add(_uint32(ifd0Offset, endian));

    _writeIfd(
      output,
      [...ifd0, _IfdEntry.long(_exifIfdPointerTag, exifIfdOffset)],
      endian,
    );
    _writeIfd(output, exifIfd, endian);
    return output.takeBytes();
  }

  static void _writeIfd(
    BytesBuilder output,
    List<_IfdEntry> entries,
    Endian endian,
  ) {
    final start = output.length;
    final directorySize = 2 + entries.length * _ifdEntrySize + 4;
    var valueOffset = start + directorySize;
    final values = BytesBuilder(copy: false);

    output.add(_uint16(entries.length, endian));
    for (final entry in entries) {
      final data = entry.encode(endian);
      output
        ..add(_uint16(entry.tag, endian))
        ..add(_uint16(entry.type, endian))
        ..add(_uint32(entry.count, endian));
      if (data.length <= 4) {
        output.add([...data, ...List<int>.filled(4 - data.length, 0)]);
      } else {
        output.add(_uint32(valueOffset, endian));
        final padded = [...data, if (data.length.isOdd) 0];
        values.add(padded);
        valueOffset += padded.length;
      }
    }
    output.add(_uint32(0, endian));
    output.add(values.takeBytes());
  }

  static int _valueAreaSize(List<_IfdEntry> entries, Endian endian) {
    var size = 0;
    for (final entry in entries) {
      final length = entry.encode(endian).length;
      if (length > 4) size += length + (length.isOdd ? 1 : 0);
    }
    return size;
  }

  static Uint8List _uint16(int value, Endian endian) =>
      Uint8List(2)..buffer.asByteData().setUint16(0, value, endian);

  static Uint8List _uint32(int value, Endian endian) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, value, endian);
}

class _IfdEntry {
  const _IfdEntry._(this.tag, this.type, this.count, this._values);

  factory _IfdEntry.ascii(int tag, String text) {
    final bytes = <int>[...utf8.encode(text), 0];
    return _IfdEntry._(tag, _asciiType, bytes.length, bytes);
  }

  factory _IfdEntry.undefined(int tag, List<int> bytes) =>
      _IfdEntry._(tag, _undefinedType, bytes.length, bytes);

  factory _IfdEntry.long(int tag, int value) =>
      _IfdEntry._(tag, _longType, 1, [value]);

  static const int _asciiType = 2;
  static const int _longType = 4;
  static const int _undefinedType = 7;

  final int tag;
  final int type;
  final int count;
  final List<int> _values;

  List<int> encode(Endian endian) => switch (type) {
    _longType => [
      for (final value in _values) ...NovelAiExifWriter._uint32(value, endian),
    ],
    _ => _values,
  };
}
