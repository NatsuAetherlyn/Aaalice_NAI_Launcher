import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../core/cloud_sync/cloud_artist_gallery_service.dart';
import '../common/app_toast.dart';

/// 显示云端画师库（Cloudflare R2）配置与同步弹窗
Future<void> showCloudArtistGalleryDialog(
  BuildContext context, {
  Future<void> Function()? onSynced,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => CloudArtistGalleryDialog(
      onSynced: onSynced,
    ),
  );
}

class CloudArtistGalleryDialog extends StatefulWidget {
  const CloudArtistGalleryDialog({
    super.key,
    this.onSynced,
  });

  final Future<void> Function()? onSynced;

  @override
  State<CloudArtistGalleryDialog> createState() =>
      _CloudArtistGalleryDialogState();
}

class _CloudArtistGalleryDialogState extends State<CloudArtistGalleryDialog> {
  final CloudArtistGalleryService _service = CloudArtistGalleryService.instance;
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();
  final TextEditingController _subfolderController = TextEditingController();

  bool _isLoadingConfig = true;
  bool _isConfigExpanded = true;
  bool _obscureToken = true;
  bool _isTesting = false;
  bool _isRefreshing = false;
  bool _isSyncing = false;
  bool _isUploading = false;
  String? _statusMessage;
  String? _errorMessage;
  String? _syncProgressText;

  List<CloudArtistFileItem> _remoteFiles = const [];
  Set<String> _localExistingNames = const {};
  String? _localSyncDirPath;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    _subfolderController.dispose();
    super.dispose();
  }

  bool get _isBusy => _isTesting || _isRefreshing || _isSyncing || _isUploading;

  Future<void> _initialize() async {
    try {
      final config = await _service.loadConfig();
      if (!mounted) return;
      _urlController.text = config.workerUrl;
      _tokenController.text = config.authToken;
      _subfolderController.text = config.localSubfolder;
      setState(() {
        _isLoadingConfig = false;
        _isConfigExpanded = !config.isConfigured;
      });
      await _scanLocalExistingFiles(config);
      if (config.isConfigured) {
        await _refreshRemoteList(silent: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingConfig = false;
        _errorMessage = _service.formatError(e);
      });
    }
  }

  Future<void> _scanLocalExistingFiles([CloudArtistConfig? config]) async {
    try {
      final dir = await _service.getLocalSyncDirectory(config);
      final existing = <String>{};
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          existing.add(p.basename(entity.path));
        }
      }
      if (!mounted) return;
      setState(() {
        _localSyncDirPath = dir.path;
        _localExistingNames = existing;
      });
    } catch (_) {
      // 忽略本地目录扫描失败，后续同步时会重新尝试
    }
  }

  Future<void> _saveConfig() async {
    final url = _urlController.text.trim();
    final token = _tokenController.text.trim();
    final subfolder = _subfolderController.text.trim();

    await _service.saveConfig(
      workerUrl: url,
      authToken: token,
      localSubfolder: subfolder,
    );
    if (!mounted) return;

    await _scanLocalExistingFiles();
    if (!mounted) return;

    setState(() {
      _errorMessage = null;
      _statusMessage = '配置已保存';
      if (url.isNotEmpty && token.isNotEmpty) {
        _isConfigExpanded = false;
      }
    });
    AppToast.success(context, '云端画师库配置已保存');
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTesting = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final ok = await _service.testConnection(
        workerUrl: _urlController.text.trim(),
        authToken: _tokenController.text.trim(),
      );
      if (!mounted) return;
      if (ok) {
        await _service.saveConfig(
          workerUrl: _urlController.text.trim(),
          authToken: _tokenController.text.trim(),
          localSubfolder: _subfolderController.text.trim(),
        );
        if (!mounted) return;
        setState(() {
          _statusMessage = '连接成功，配置已自动保存';
          _isConfigExpanded = false;
        });
        AppToast.success(context, '云端画师库连接成功');
        await _refreshRemoteList(silent: true);
      } else {
        setState(() {
          _errorMessage = '服务器返回异常状态，请检查 Worker 部署';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _service.formatError(e);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isTesting = false;
        });
      }
    }
  }

  Future<void> _refreshRemoteList({bool silent = false}) async {
    setState(() {
      _isRefreshing = true;
      if (!silent) {
        _errorMessage = null;
        _statusMessage = null;
      }
    });

    try {
      await _scanLocalExistingFiles();
      final files = await _service.listFiles();
      if (!mounted) return;
      setState(() {
        _remoteFiles = files;
        if (!silent) {
          _statusMessage = '已获取云端列表（共 ${files.length} 张）';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _service.formatError(e);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _syncAllFromCloud() async {
    setState(() {
      _isSyncing = true;
      _errorMessage = null;
      _statusMessage = null;
      _syncProgressText = '正在获取云端列表...';
    });

    try {
      final result = await _service.syncFromCloud(
        onProgress: (current, total, fileName) {
          if (!mounted) return;
          setState(() {
            _syncProgressText = '正在同步 ($current/$total): $fileName';
          });
        },
      );
      await _scanLocalExistingFiles();
      if (result.downloaded > 0) {
        await widget.onSynced?.call();
      }
      if (!mounted) return;

      final summary =
          '同步完成：新下载 ${result.downloaded} 张，已存在跳过 ${result.skipped} 张'
          '${result.failed > 0 ? '，失败 ${result.failed} 张' : ''}';
      setState(() {
        _statusMessage = summary;
        _syncProgressText = null;
      });
      if (result.failed > 0) {
        AppToast.warning(context, summary);
      } else {
        AppToast.success(context, summary);
      }
      await _refreshRemoteList(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _service.formatError(e);
        _syncProgressText = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
        });
      }
    }
  }

  Future<void> _pickAndUploadLocalFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      allowMultiple: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) {
      return;
    }

    final filePaths = picked.files
        .map((f) => f.path)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toList();
    if (filePaths.isEmpty) {
      return;
    }

    setState(() {
      _isUploading = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    var uploadedCount = 0;
    var failedCount = 0;
    try {
      for (var i = 0; i < filePaths.length; i++) {
        final file = File(filePaths[i]);
        final name = p.basename(file.path);
        if (mounted) {
          setState(() {
            _syncProgressText = '正在上传 (${i + 1}/${filePaths.length}): $name';
          });
        }
        try {
          await _service.uploadFile(file);
          uploadedCount++;
        } catch (_) {
          failedCount++;
        }
      }
      if (!mounted) return;
      final msg =
          '上传完成：成功 $uploadedCount 张'
          '${failedCount > 0 ? '，失败 $failedCount 张' : ''}';
      setState(() {
        _statusMessage = msg;
        _syncProgressText = null;
      });
      if (failedCount > 0) {
        AppToast.warning(context, msg);
      } else {
        AppToast.success(context, msg);
      }
      await _refreshRemoteList(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _service.formatError(e);
        _syncProgressText = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
      }
    }
  }

  Future<void> _downloadSingle(CloudArtistFileItem item) async {
    setState(() {
      _isSyncing = true;
      _errorMessage = null;
      _syncProgressText = '正在下载: ${item.key}';
    });
    try {
      await _service.downloadFile(item.key);
      await _scanLocalExistingFiles();
      await widget.onSynced?.call();
      if (!mounted) return;
      setState(() {
        _statusMessage = '已下载到本地图库: ${item.key}';
        _syncProgressText = null;
      });
      AppToast.success(context, '已下载: ${item.key}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _service.formatError(e);
        _syncProgressText = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
        });
      }
    }
  }

  Future<void> _confirmDeleteRemote(CloudArtistFileItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从云端删除'),
        content: Text('确定要从 Cloudflare R2 中删除「${item.key}」吗？\n此操作不会删除已下载到本机的文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isRefreshing = true;
      _errorMessage = null;
    });
    try {
      await _service.deleteRemoteFile(item.key);
      if (!mounted) return;
      AppToast.success(context, '已从云端删除: ${item.key}');
      await _refreshRemoteList(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _service.formatError(e);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalBytes = _remoteFiles.fold<int>(0, (sum, e) => sum + e.size);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cloud_sync_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '云端画师库 (Cloudflare R2)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: '关闭',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_isLoadingConfig)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _buildConfigSection(theme),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _isBusy ? null : _syncAllFromCloud,
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: const Text('一键拉取同步'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _pickAndUploadLocalFiles,
                      icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: const Text('选择图片上传'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _refreshRemoteList,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('刷新列表'),
                    ),
                  ],
                ),
                if (_syncProgressText != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _syncProgressText!,
                          style: theme.textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
                if (_statusMessage != null && _errorMessage == null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _statusMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      '云端图片 (${_remoteFiles.length} 张 · ${_formatBytes(totalBytes)})',
                      style: theme.textTheme.labelLarge,
                    ),
                    const Spacer(),
                    if (_localSyncDirPath != null)
                      Flexible(
                        child: Text(
                          '保存至: ${_subfolderController.text.trim().isEmpty ? CloudArtistGalleryService.defaultSubfolder : _subfolderController.text.trim()}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _buildRemoteFileList(theme),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConfigSection(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              setState(() {
                _isConfigExpanded = !_isConfigExpanded;
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.settings_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '连接配置',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Icon(
                    _isConfigExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          if (_isConfigExpanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _urlController,
                    decoration: const InputDecoration(
                      labelText: 'Worker 地址',
                      hintText: 'https://your-worker.workers.dev',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _tokenController,
                    obscureText: _obscureToken,
                    decoration: InputDecoration(
                      labelText: '访问密码 (AUTH_TOKEN)',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() {
                            _obscureToken = !_obscureToken;
                          });
                        },
                        icon: Icon(
                          _obscureToken
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _subfolderController,
                    decoration: const InputDecoration(
                      labelText: '本地保存子文件夹名',
                      hintText: 'cloud_artists',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isBusy ? null : _testConnection,
                        icon: const Icon(Icons.wifi_tethering, size: 16),
                        label: Text(_isTesting ? '测试中...' : '测试连接'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _isBusy ? null : _saveConfig,
                        child: const Text('保存配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRemoteFileList(ThemeData theme) {
    if (_isRefreshing && _remoteFiles.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_remoteFiles.isEmpty) {
      return Center(
        child: Text(
          '云端暂无画师图片。\n可在图库中右键或点开图片菜单选择「上传到云端画师库」，\n或点击上方「选择图片上传」。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListView.separated(
        itemCount: _remoteFiles.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = _remoteFiles[index];
          final localName = _service.localFileNameForKey(item.key);
          final isLocalSynced = _localExistingNames.contains(localName);
          final subtitleParts = <String>[
            _formatBytes(item.size),
            if (item.uploaded != null) _formatTime(item.uploaded),
            isLocalSynced ? '本机已有' : '未下载',
          ];

          return ListTile(
            dense: true,
            leading: Icon(
              isLocalSynced
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_download_outlined,
              color: isLocalSynced
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
              size: 20,
            ),
            title: Text(
              item.key,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              subtitleParts.join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isLocalSynced)
                  IconButton(
                    tooltip: '下载到本机',
                    onPressed: _isBusy ? null : () => _downloadSingle(item),
                    icon: const Icon(Icons.download_outlined, size: 18),
                  ),
                IconButton(
                  tooltip: '从云端删除',
                  onPressed: _isBusy ? null : () => _confirmDeleteRemote(item),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
