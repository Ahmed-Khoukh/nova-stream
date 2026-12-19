import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../features/onboarding/domain/models/playlist_source.dart';

/// SessionVault handles encrypted local storage of the user's active IPTV session
/// and credentials to ensure seamless startup auto-login and credential protection.
class SessionVault {
  static const String _sessionFileName = '.novastream_session.enc';
  static const String _keyFileName = '.novastream_key';
  // shortcut: device-local random key file instead of OS Keystore; upgrade to flutter_secure_storage when adding native keystore support.

  final Directory? customDirectory;
  final Random _random = Random.secure();

  SessionVault({this.customDirectory});

  Future<Directory> _getDir() async {
    return customDirectory ?? await getApplicationDocumentsDirectory();
  }

  Future<File> _getFile() async {
    final dir = await _getDir();
    return File(p.join(dir.path, _sessionFileName));
  }

  Future<List<int>> _getOrCreateKey() async {
    final dir = await _getDir();
    final keyFile = File(p.join(dir.path, _keyFileName));
    if (await keyFile.exists()) {
      final raw = (await keyFile.readAsString()).trim();
      if (raw.isNotEmpty) {
        try {
          final decoded = base64.decode(raw);
          if (decoded.length == 32) return decoded;
        } catch (_) {}
      }
    }
    final keyBytes = List<int>.generate(32, (_) => _random.nextInt(256));
    await keyFile.writeAsString(base64.encode(keyBytes), flush: true);
    return keyBytes;
  }

  /// Encrypts and persists active session to local disk.
  Future<void> saveSession(PlaylistSource source) async {
    try {
      final file = await _getFile();
      final keyBytes = await _getOrCreateKey();
      final jsonStr = json.encode(source.toJson());
      final encrypted = _encryptString(jsonStr, keyBytes);
      await file.writeAsString(encrypted, flush: true);
      debugPrint('[SessionVault] Session successfully persisted for "${source.name}"');
    } catch (e) {
      debugPrint('[SessionVault] Error saving session: $e');
      rethrow;
    }
  }

  /// Decrypts and retrieves the active session, or null if none exists.
  Future<PlaylistSource?> loadSession() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return null;

      final encrypted = await file.readAsString();
      if (encrypted.trim().isEmpty) return null;

      final keyBytes = await _getOrCreateKey();
      var decrypted = _decryptString(encrypted, keyBytes);
      bool upgradedFromLegacy = false;

      if (decrypted == null && encrypted.split(':').length == 2) {
        decrypted = _decryptLegacyV1(encrypted);
        upgradedFromLegacy = decrypted != null;
      }
      if (decrypted == null) return null;

      final map = json.decode(decrypted) as Map<String, dynamic>;
      final source = PlaylistSource.fromJson(map);
      if (upgradedFromLegacy) {
        await saveSession(source);
      }
      debugPrint('[SessionVault] Active session restored: "${source.name}" (${source.type.name})');
      return source;
    } catch (e) {
      debugPrint('[SessionVault] Error loading session: $e');
      return null;
    }
  }

  /// Clears stored credentials and session upon logout.
  Future<void> clearSession() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        await file.delete();
        debugPrint('[SessionVault] Stored session cleared.');
      }
    } catch (e) {
      debugPrint('[SessionVault] Error clearing session: $e');
    }
  }

  List<int> _xorCtrStream(List<int> input, List<int> keyBytes, List<int> iv) {
    final output = List<int>.filled(input.length, 0);
    for (int offset = 0; offset < input.length; offset += 32) {
      final counter = offset ~/ 32;
      final counterBytes = <int>[
        (counter >> 24) & 0xff,
        (counter >> 16) & 0xff,
        (counter >> 8) & 0xff,
        counter & 0xff,
      ];
      final block = sha256.convert([...keyBytes, ...iv, ...counterBytes]).bytes;
      final limit = min(32, input.length - offset);
      for (int i = 0; i < limit; i++) {
        output[offset + i] = input[offset + i] ^ block[i];
      }
    }
    return output;
  }

  /// Symmetric CTR-style cipher using SHA-256(key || iv || counter) and HMAC integrity verification.
  String _encryptString(String plaintext, List<int> keyBytes) {
    final iv = List<int>.generate(16, (_) => _random.nextInt(256));
    final plainBytes = utf8.encode(plaintext);
    final cipherBytes = _xorCtrStream(plainBytes, keyBytes, iv);

    final hmac = Hmac(sha256, keyBytes);
    final tag = hmac.convert([...iv, ...cipherBytes]).toString();

    return '$tag:${base64.encode(iv)}:${base64.encode(cipherBytes)}';
  }

  String? _decryptString(String ciphertext, List<int> keyBytes) {
    final parts = ciphertext.split(':');
    if (parts.length != 3) return null;

    final expectedTag = parts[0];
    final List<int> iv;
    final List<int> cipherBytes;
    try {
      iv = base64.decode(parts[1]);
      cipherBytes = base64.decode(parts[2]);
    } catch (_) {
      debugPrint('[SessionVault] Corrupted payload: invalid base64 encoding.');
      return null;
    }

    final hmac = Hmac(sha256, keyBytes);
    final calculatedTag = hmac.convert([...iv, ...cipherBytes]).toString();

    // Verify HMAC tag to prevent tampering
    if (calculatedTag != expectedTag) {
      debugPrint('[SessionVault] Integrity check failed: session file was tampered with.');
      return null;
    }

    final plainBytes = _xorCtrStream(cipherBytes, keyBytes, iv);
    return utf8.decode(plainBytes);
  }

  /// One-time migration decoder for legacy 2-part v1 session files.
  String? _decryptLegacyV1(String ciphertext) {
    final parts = ciphertext.split(':');
    if (parts.length != 2) return null;

    final keyBytes = sha256.convert(utf8.encode('NovaStream_tv_app_sec_v1_salt_98471')).bytes;
    final List<int> cipherBytes;
    try {
      cipherBytes = base64.decode(parts[1]);
    } catch (_) {
      return null;
    }

    final calculatedTag = Hmac(sha256, keyBytes).convert(cipherBytes).toString();
    if (calculatedTag != parts[0]) return null;

    final plainBytes = <int>[
      for (int i = 0; i < cipherBytes.length; i++) cipherBytes[i] ^ keyBytes[i % keyBytes.length],
    ];
    return utf8.decode(plainBytes);
  }
}
