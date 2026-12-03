import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import '../../data/repositories/gallery_folder_repository.dart';
import '../storage/local_storage_service.dart';
import '../utils/app_logger.dart';

class CloudArtistConfig {
  const CloudArtistConfig({
    required this.workerUrl,
    required this.authToken,
    required this.localSubfolder,
  });

  final String workerUrl;
  final String authToken;
  final String localSubfolder;

  bool get isConfigured =>
      workerUrl.trim().isNotEmpty && authToken.trim().isNotEmpty;

  String get normalizedBaseUrl {
    var url = workerUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  String get sanitizedSubfolder {
    final cleaned = localSubfolder
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll('..', '_');
    return cleaned.isEmpty ? CloudArtistGalleryService.defaultSubfolder : cleaned;
  }
}

class CloudArtistFileItem {
  const CloudArtistFileItem({
    required this.key,
    required this.size,
    required this.etag,
    required this.uploaded,
  });

  final String key;
  final int size;
  final String etag;
  final DateTime? uploaded;

  factory CloudArtistFileItem.fromJson(Map<String, dynamic> json) {
    final rawSize = json['size'];
    final size = rawSize is int
        ? rawSize
        : (rawSize is num ? rawSize.toInt() : 0);
    final rawUploaded = json['uploaded'];
    return CloudArtistFileItem(
      key: (json['key'] ?? '').toString(),
      size: size,
      etag: (json['etag'] ?? '').toString(),
      uploaded: rawUploaded is String ? DateTime.tryParse(rawUploaded) : null,
    );
  }
}

class CloudArtistSyncResult {
  const CloudArtistSyncResult({
    required this.totalRemote,
    required this.downloaded,
    required this.skipped,
    required this.failed,
    required this.downloadedPaths,
  });

  final int totalRemote;
  final int downloaded;
  final int skipped;
  final int failed;
  final List<String> downloadedPaths;
}

/// Cloudflare R2 + Worker 云端画师库同步服务
class CloudArtistGalleryService {
  CloudArtistGalleryService._();

  static final CloudArtistGalleryService instance =
      CloudArtistGalleryService._();

  static const String _workerUrlKey = 'cloud_artist_r2_worker_url';
  static const String _localSubfolderKey = 'cloud_artist_r2_local_subfolder';
  static const String _authTokenKey = 'cloud_artist_r2_auth_token';
  static const String defaultSubfolder = 'cloud_artists';

  static final Map<String, String> _memoryTokenCache = {};

  final LocalStorageService _localStorage = LocalStorageService();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    lOptions: LinuxOptions(),
    wOptions: WindowsOptions(),
    mOptions: MacOsOptions(useDataProtectionKeyChain: false),
  );

  Dio _createDio({
    required String baseUrl,
    required String authToken,
  }) {
    return Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 60),
        sendTimeout: const Duration(seconds: 60),
        headers: {
          'Authorization': 'Bearer ${authToken.trim()}',
        },
      ),
    );
  }

  Future<CloudArtistConfig> loadConfig() async {
    final workerUrl =
        _localStorage.getSetting<String>(_workerUrlKey, defaultValue: '') ?? '';
    final subfolder =
        _localStorage.getSetting<String>(
          _localSubfolderKey,
          defaultValue: defaultSubfolder,
        ) ??
        defaultSubfolder;

    var token = _memoryTokenCache[_authTokenKey];
    if (token == null || token.isEmpty) {
      try {
        token = await _secureStorage.read(key: _authTokenKey);
        if (token != null && token.isNotEmpty) {
          _memoryTokenCache[_authTokenKey] = token;
        }
      } catch (e) {
        AppLogger.w(
          'Failed to read cloud artist auth token: $e',
          'CloudArtistGallery',
        );
      }
    }

    return CloudArtistConfig(
      workerUrl: workerUrl.trim(),
      authToken: (token ?? '').trim(),
      localSubfolder: subfolder.trim().isEmpty ? defaultSubfolder : subfolder,
    );
  }

  Future<void> saveConfig({
    required String workerUrl,
    required String authToken,
    required String localSubfolder,
  }) async {
    var normalizedUrl = workerUrl.trim();
    while (normalizedUrl.endsWith('/')) {
      normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 1);
    }
    final normalizedSubfolder =
        localSubfolder.trim().isEmpty ? defaultSubfolder : localSubfolder.trim();
    final normalizedToken = authToken.trim();

    await _localStorage.setSetting(_workerUrlKey, normalizedUrl);
    await _localStorage.setSetting(_localSubfolderKey, normalizedSubfolder);

    _memoryTokenCache[_authTokenKey] = normalizedToken;
    try {
      if (normalizedToken.isEmpty) {
        await _secureStorage.delete(key: _authTokenKey);
      } else {
        await _secureStorage.write(key: _authTokenKey, value: normalizedToken);
      }
    } catch (e) {
      AppLogger.w(
        'Failed to persist cloud artist auth token: $e',
        'CloudArtistGallery',
      );
    }
  }

  Future<Directory> getLocalSyncDirectory([CloudArtistConfig? config]) async {
    final cfg = config ?? await loadConfig();
    final rootPath = await GalleryFolderRepository.instance.getRootPath();
    if (rootPath == null || rootPath.isEmpty) {
      throw StateError('无法获取本地图库目录');
    }
    final dir = Directory(p.join(rootPath, cfg.sanitizedSubfolder));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String localFileNameForKey(String key) {
    final base = p.basename(key).trim();
    if (base.isEmpty) {
      return 'artist_${DateTime.now().millisecondsSinceEpoch}.png';
    }
    return base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }

  Future<bool> testConnection({
    String? workerUrl,
    String? authToken,
  }) async {
    final saved = await loadConfig();
    final effective = CloudArtistConfig(
      workerUrl: workerUrl ?? saved.workerUrl,
      authToken: authToken ?? saved.authToken,
      localSubfolder: saved.localSubfolder,
    );
    if (!effective.isConfigured) {
      throw StateError('请先填写 Worker 地址与访问密码');
    }

    final dio = _createDio(
      baseUrl: effective.normalizedBaseUrl,
      authToken: effective.authToken,
    );
    try {
      final response = await dio.get<dynamic>('/health');
      final data = response.data;
      return response.statusCode == 200 &&
          data is Map &&
          data['ok'] == true;
    } finally {
      dio.close();
    }
  }

  Future<List<CloudArtistFileItem>> listFiles() async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) {
      throw StateError('请先配置 Worker 地址与访问密码');
    }

    final dio = _createDio(
      baseUrl: cfg.normalizedBaseUrl,
      authToken: cfg.authToken,
    );
    try {
      final response = await dio.get<dynamic>('/list');
      final data = response.data;
      if (data is! Map || data['files'] is! List) {
        return const [];
      }
      final rawList = data['files'] as List<dynamic>;
      final items = rawList
          .whereType<Map>()
          .map(
            (item) => CloudArtistFileItem.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .where((item) => item.key.isNotEmpty)
          .toList();
      items.sort((a, b) {
        final ta = a.uploaded ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = b.uploaded ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
      return items;
    } finally {
      dio.close();
    }
  }

  Future<String> uploadFile(
    File file, {
    String? remoteKey,
  }) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) {
      throw StateError('请先配置 Worker 地址与访问密码');
    }
    if (!await file.exists()) {
      throw FileSystemException('本地图片文件不存在', file.path);
    }

    final key = (remoteKey != null && remoteKey.trim().isNotEmpty)
        ? remoteKey.trim()
        : p.basename(file.path);
    final bytes = await file.readAsBytes();
    final contentType = _contentTypeForPath(key);

    final dio = _createDio(
      baseUrl: cfg.normalizedBaseUrl,
      authToken: cfg.authToken,
    );
    try {
      await dio.put<dynamic>(
        '/file/${Uri.encodeComponent(key)}',
        data: Stream<List<int>>.value(bytes),
        options: Options(
          headers: {
            Headers.contentLengthHeader: bytes.length,
            Headers.contentTypeHeader: contentType,
          },
        ),
      );
      return key;
    } finally {
      dio.close();
    }
  }

  Future<File> downloadFile(
    String key, {
    CloudArtistConfig? config,
  }) async {
    final cfg = config ?? await loadConfig();
    if (!cfg.isConfigured) {
      throw StateError('请先配置 Worker 地址与访问密码');
    }

    final targetDir = await getLocalSyncDirectory(cfg);
    final targetPath = p.join(targetDir.path, localFileNameForKey(key));
    final tempFile = File('$targetPath.part');
    final targetFile = File(targetPath);

    final dio = _createDio(
      baseUrl: cfg.normalizedBaseUrl,
      authToken: cfg.authToken,
    );
    try {
      final response = await dio.get<List<int>>(
        '/file/${Uri.encodeComponent(key)}',
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data;
      if (data == null || data.isEmpty) {
        throw StateError('云端返回空文件: $key');
      }
      await tempFile.writeAsBytes(data, flush: true);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      return await tempFile.rename(targetPath);
    } catch (_) {
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      dio.close();
    }
  }

  Future<void> deleteRemoteFile(String key) async {
    final cfg = await loadConfig();
    if (!cfg.isConfigured) {
      throw StateError('请先配置 Worker 地址与访问密码');
    }

    final dio = _createDio(
      baseUrl: cfg.normalizedBaseUrl,
      authToken: cfg.authToken,
    );
    try {
      await dio.delete<dynamic>('/file/${Uri.encodeComponent(key)}');
    } finally {
      dio.close();
    }
  }

  Future<CloudArtistSyncResult> syncFromCloud({
    void Function(int current, int total, String fileName)? onProgress,
  }) async {
    final cfg = await loadConfig();
    final remoteFiles = await listFiles();
    final syncDir = await getLocalSyncDirectory(cfg);

    var downloaded = 0;
    var skipped = 0;
    var failed = 0;
    final downloadedPaths = <String>[];

    for (var i = 0; i < remoteFiles.length; i++) {
      final item = remoteFiles[i];
      final localName = localFileNameForKey(item.key);
      final localFile = File(p.join(syncDir.path, localName));
      onProgress?.call(i + 1, remoteFiles.length, localName);

      if (await localFile.exists()) {
        final localSize = await localFile.length();
        if (localSize > 0 && (item.size == 0 || localSize == item.size)) {
          skipped++;
          continue;
        }
      }

      try {
        final saved = await downloadFile(item.key, config: cfg);
        downloaded++;
        downloadedPaths.add(saved.path);
      } catch (e) {
        failed++;
        AppLogger.w(
          'Failed to download cloud artist file ${item.key}: $e',
          'CloudArtistGallery',
        );
      }
    }

    return CloudArtistSyncResult(
      totalRemote: remoteFiles.length,
      downloaded: downloaded,
      skipped: skipped,
      failed: failed,
      downloadedPaths: downloadedPaths,
    );
  }

  String formatError(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 401) {
        return '鉴权失败 (401)：请检查访问密码 (AUTH_TOKEN) 是否正确';
      }
      if (status == 404) {
        return '接口或文件不存在 (404)：请检查 Worker 地址是否正确';
      }
      if (status != null) {
        return '服务器返回错误 ($status)';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return '连接超时：请检查网络或代理设置';
      }
      return '网络请求失败：${error.message ?? error.type.name}';
    }
    return error.toString().replaceFirst('Bad state: ', '');
  }

  String _contentTypeForPath(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    return switch (ext) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      _ => 'image/png',
    };
  }
}
