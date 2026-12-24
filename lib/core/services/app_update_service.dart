import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Immutable metadata describing an available Android release from GitHub.
class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String apkFileName;
  final int apkSizeBytes;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
  });
}

/// Zero-dependency Android in-app auto-updater backed by GitHub Releases.
class AppUpdateService {
  static const String repoOwner = 'Ahmed-Khoukh';
  static const String repoName = 'nova-stream';
  static const String allowedDownloadPrefix =
      'https://github.com/$repoOwner/$repoName/releases/download/';
  static const String _latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const MethodChannel _channel =
      MethodChannel('com.ahmedkhoukh.novastream/updater');

  String? _cachedVersion;
  List<String>? _cachedAbis;
  String? _cachedCacheDir;

  /// Normalizes a semver string by trimming, stripping leading `v`/`V`,
  /// build metadata (`+...`), and pre-release suffixes (`-...`).
  static String normalizeVersion(String raw) {
    var value = raw.trim();
    if (value.startsWith('v') || value.startsWith('V')) {
      value = value.substring(1);
    }
    final plusIndex = value.indexOf('+');
    if (plusIndex != -1) {
      value = value.substring(0, plusIndex);
    }
    final dashIndex = value.indexOf('-');
    if (dashIndex != -1) {
      value = value.substring(0, dashIndex);
    }
    return value.trim();
  }

  /// Returns `true` when [latest] is numerically newer than [current].
  static bool isNewerVersion(String current, String latest) {
    final currentParts = normalizeVersion(current)
        .split('.')
        .map((s) => int.tryParse(s) ?? 0)
        .toList();
    final latestParts = normalizeVersion(latest)
        .split('.')
        .map((s) => int.tryParse(s) ?? 0)
        .toList();
    final maxLen =
        currentParts.length > latestParts.length ? currentParts.length : latestParts.length;
    for (var i = 0; i < maxLen; i++) {
      final c = i < currentParts.length ? currentParts[i] : 0;
      final l = i < latestParts.length ? latestParts[i] : 0;
      if (l != c) return l > c;
    }
    return false;
  }

  /// Picks the first trusted `.apk` asset matching [supportedAbis] in order,
  /// falling back to the first trusted `.apk` (universal APK) or `null`.
  static Map<String, dynamic>? selectApkAsset(
    List<Map<String, dynamic>> assets,
    List<String> supportedAbis,
  ) {
    final validApks = assets.where((asset) {
      final name = (asset['name'] as String?)?.toLowerCase() ?? '';
      final url = (asset['browser_download_url'] as String?) ?? '';
      return name.endsWith('.apk') && url.startsWith(allowedDownloadPrefix);
    }).toList();

    if (validApks.isEmpty) return null;

    for (final rawAbi in supportedAbis) {
      final abi = rawAbi.toLowerCase().trim();
      if (abi.isEmpty) continue;
      for (final asset in validApks) {
        final name = (asset['name'] as String?)?.toLowerCase() ?? '';
        if (name.contains(abi)) return asset;
      }
    }
    return validApks.first;
  }

  Future<void> _ensureAppInfo() async {
    if (!Platform.isAndroid) return;
    if (_cachedVersion != null && _cachedAbis != null && _cachedCacheDir != null) {
      return;
    }
    final raw = await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
    if (raw == null) return;
    _cachedVersion = normalizeVersion((raw['versionName'] as String?) ?? '0.0.0');
    _cachedAbis = (raw['supportedAbis'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [];
    _cachedCacheDir = raw['cacheDir'] as String?;
  }

  /// Returns the normalized installed version name, or `'0.0.0'` on non-Android/error.
  Future<String> getCurrentVersion() async {
    if (!Platform.isAndroid) return '0.0.0';
    try {
      await _ensureAppInfo();
      return _cachedVersion ?? '0.0.0';
    } catch (_) {
      return '0.0.0';
    }
  }

  /// Queries GitHub Releases for a newer Android APK matching the device ABI.
  ///
  /// Returns `null` on non-Android platforms or when no newer compatible APK exists.
  /// When [silent] is `true`, network/parse failures return `null`; otherwise they rethrow.
  Future<AppUpdateInfo?> checkForUpdate({bool silent = true}) async {
    if (!Platform.isAndroid) return null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      await _ensureAppInfo();
      final currentVersion = _cachedVersion ?? '0.0.0';
      final supportedAbis = _cachedAbis ?? const <String>[];

      final request = await client
          .getUrl(Uri.parse(_latestReleaseApiUrl))
          .timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(HttpHeaders.userAgentHeader, 'NovaStream-Android');

      final response = await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('GitHub API returned HTTP ${response.statusCode}');
      }

      final body = await response.transform(utf8.decoder).join();
      final jsonMap = json.decode(body);
      if (jsonMap is! Map<String, dynamic>) {
        throw const FormatException('Unexpected GitHub release payload.');
      }

      final tagName = (jsonMap['tag_name'] as String?) ?? '';
      final latestVersion = normalizeVersion(tagName);
      if (latestVersion.isEmpty || !isNewerVersion(currentVersion, latestVersion)) {
        return null;
      }

      final rawAssets = jsonMap['assets'];
      if (rawAssets is! List) return null;
      final assets = rawAssets.whereType<Map<String, dynamic>>().toList();
      final selected = selectApkAsset(assets, supportedAbis);
      if (selected == null) return null;

      final downloadUrl = (selected['browser_download_url'] as String?) ?? '';
      final apkFileName = (selected['name'] as String?) ?? 'update.apk';
      final apkSizeBytes = (selected['size'] as num?)?.toInt() ?? 0;
      final releaseNotes = (jsonMap['body'] as String?) ?? '';

      return AppUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        releaseNotes: releaseNotes,
        downloadUrl: downloadUrl,
        apkFileName: apkFileName,
        apkSizeBytes: apkSizeBytes,
      );
    } catch (_) {
      if (silent) return null;
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Streams [info.downloadUrl] into `<cacheDir>/updates/` and returns the local APK path.
  Future<String> downloadApk(
    AppUpdateInfo info, {
    void Function(double? progress)? onProgress,
  }) async {
    if (!info.downloadUrl.startsWith(allowedDownloadPrefix)) {
      throw ArgumentError('Untrusted download URL rejected.');
    }

    await _ensureAppInfo();
    final cacheDir = _cachedCacheDir;
    if (cacheDir == null || cacheDir.isEmpty) {
      throw const FileSystemException('Android cache directory unavailable.');
    }

    final updatesDir = Directory('$cacheDir/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    // Remove stale cached APKs before downloading the new release.
    await for (final entity in updatesDir.list()) {
      if (entity is File && entity.path.contains('-update-') && entity.path.endsWith('.apk')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }

    final safeVersion = info.latestVersion.replaceAll(RegExp(r'[^0-9.]'), '');
    final targetFile = File('${updatesDir.path}/novastream-update-$safeVersion.apk');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      final request = await client
          .getUrl(Uri.parse(info.downloadUrl))
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.userAgentHeader, 'NovaStream-Android');

      final response = await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('APK download failed (HTTP ${response.statusCode})');
      }

      final totalBytes = response.contentLength > 0 ? response.contentLength : info.apkSizeBytes;
      var receivedBytes = 0;
      sink = targetFile.openWrite();

      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (onProgress != null) {
          onProgress(totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;
      return targetFile.path;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      if (await targetFile.exists()) {
        try {
          await targetFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Launches Android's native package installer for [filePath].
  ///
  /// Returns `'launched'` or `'needs_permission'`.
  Future<String> installApk(String filePath) async {
    final result = await _channel.invokeMethod<String>(
      'installApk',
      {'filePath': filePath},
    );
    return result ?? 'launched';
  }
}
