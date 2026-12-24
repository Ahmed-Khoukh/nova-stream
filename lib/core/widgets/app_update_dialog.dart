import 'package:flutter/material.dart';

import '../di/service_locator.dart';
import '../services/app_update_service.dart';
import '../theme/app_colors.dart';
import 'tv_focusable.dart';

bool _isCheckingUpdate = false;

/// Checks GitHub Releases manually and shows either the update dialog,
/// an up-to-date SnackBar, or an error SnackBar.
Future<void> checkAndShowUpdateDialog(
  BuildContext context, {
  AppUpdateService? updateService,
}) async {
  if (_isCheckingUpdate) return;
  _isCheckingUpdate = true;
  final service = updateService ?? ServiceLocator.instance.appUpdateService;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(
    const SnackBar(
      content: Text('Checking for updates...'),
      duration: Duration(seconds: 10),
    ),
  );
  try {
    final update = await service.checkForUpdate(silent: false);
    messenger?.hideCurrentSnackBar();
    if (!context.mounted) return;
    if (update != null) {
      await showAppUpdateDialog(context, update, updateService: service);
      return;
    }
    final current = await service.getCurrentVersion();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          current == '0.0.0'
              ? 'Updates are supported on Android devices.'
              : 'You are on the latest version (v$current).',
        ),
      ),
    );
  } catch (e) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Could not check for updates: $e'),
        backgroundColor: AppColors.error,
      ),
    );
  } finally {
    _isCheckingUpdate = false;
  }
}

/// Shows a TV D-Pad & mobile-friendly update prompt for [info].
Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateInfo info, {
  AppUpdateService? updateService,
}) {
  final service = updateService ?? ServiceLocator.instance.appUpdateService;
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AppUpdateDialog(info: info, service: service),
  );
}

class _AppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo info;
  final AppUpdateService service;

  const _AppUpdateDialog({
    required this.info,
    required this.service,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _isDownloading = false;
  double? _progress;
  String? _downloadedPath;
  bool _needsPermission = false;
  String? _errorMessage;

  String get _cleanNotes {
    return widget.info.releaseNotes
        .replaceAll(RegExp(r'[#*`]+'), '')
        .trim();
  }

  String get _sizeLabel {
    final bytes = widget.info.apkSizeBytes;
    if (bytes <= 0) return '';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> _onUpdatePressed() async {
    if (_isDownloading) return;
    setState(() {
      _errorMessage = null;
      _needsPermission = false;
    });

    var apkPath = _downloadedPath;
    if (apkPath == null) {
      setState(() {
        _isDownloading = true;
        _progress = 0.0;
      });
      try {
        apkPath = await widget.service.downloadApk(
          widget.info,
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress);
            }
          },
        );
        if (!mounted) return;
        setState(() {
          _downloadedPath = apkPath;
          _isDownloading = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isDownloading = false;
          _progress = null;
          _errorMessage = 'Download failed: $e';
        });
        return;
      }
    }

    try {
      final outcome = await widget.service.installApk(apkPath);
      if (!mounted) return;
      if (outcome == 'needs_permission') {
        setState(() => _needsPermission = true);
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Could not launch installer: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final notes = _cleanNotes;
    final sizeLabel = _sizeLabel;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = screenWidth > 560 ? 480.0 : screenWidth * 0.92;

    return PopScope(
      canPop: !_isDownloading,
      child: Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.white12),
        ),
        child: SizedBox(
          width: dialogWidth,
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.system_update_rounded,
                          color: AppColors.primary,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Update Available',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'v${widget.info.currentVersion} → v${widget.info.latestVersion}',
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (sizeLabel.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    sizeLabel,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 160),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: SingleChildScrollView(
                          child: Text(
                            notes,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_isDownloading) ...[
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: _progress,
                        minHeight: 6,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _progress != null
                          ? 'Downloading update... ${(_progress! * 100).round()}%'
                          : 'Downloading update...',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  if (_needsPermission) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.5)),
                      ),
                      child: const Text(
                        'Enable "Allow from this source" in Settings, then press Install Now to install without re-downloading.',
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 12),
                      ),
                    ),
                  ],
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.error.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: AppColors.error, fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TvFocusable(
                          color: AppColors.surfaceHighlight,
                          onPressed: _isDownloading ? null : () => Navigator.of(context).pop(),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: Text(
                                'Later',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TvFocusable(
                          autofocus: true,
                          color: AppColors.primary,
                          onPressed: _isDownloading ? null : _onUpdatePressed,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: Text(
                                _downloadedPath != null ? 'Install Now' : 'Update Now',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
