import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/security/session_vault.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';

void main() {
  late Directory tempDir;
  late SessionVault vault;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('novastream_vault_test_');
    vault = SessionVault(customDirectory: tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('SessionVault Tests', () {
    test('Returns null when no session is saved', () async {
      final session = await vault.loadSession();
      expect(session, isNull);
    });

    test('Saves, encrypts, and restores Xtream session accurately', () async {
      final original = PlaylistSource(
        id: 'xtream_12345',
        name: 'premium_user',
        type: PlaylistType.xtream,
        serverUrl: 'http://iptv.provider.com:8080',
        username: 'user_42',
        password: 'secret_password_#123',
        createdAt: DateTime(2026, 10, 31, 12, 0),
        expiresAt: DateTime(2027, 10, 31, 12, 0),
      );

      await vault.saveSession(original);

      // Verify the file exists on disk and is NOT stored in plaintext
      final file = File('${tempDir.path}/.novastream_session.enc');
      expect(await file.exists(), isTrue);
      final rawDiskContent = await file.readAsString();
      expect(rawDiskContent.contains('secret_password_#123'), isFalse);
      expect(rawDiskContent.contains('user_42'), isFalse);
      expect(rawDiskContent.contains(':'), isTrue); // Contains HMAC tag delimiter

      // Decrypt and verify payload integrity
      final restored = await vault.loadSession();
      expect(restored, isNotNull);
      expect(restored!.id, 'xtream_12345');
      expect(restored.name, 'premium_user');
      expect(restored.type, PlaylistType.xtream);
      expect(restored.serverUrl, 'http://iptv.provider.com:8080');
      expect(restored.username, 'user_42');
      expect(restored.password, 'secret_password_#123');
      expect(restored.expiresAt, DateTime(2027, 10, 31, 12, 0));
    });

    test('Clears session on logout', () async {
      final original = PlaylistSource(
        id: 'free_demo',
        name: 'Free Starter',
        type: PlaylistType.freeDemo,
        createdAt: DateTime.now(),
      );

      await vault.saveSession(original);
      expect(await vault.loadSession(), isNotNull);

      await vault.clearSession();
      expect(await vault.loadSession(), isNull);
    });

    test('Rejects tampered session files via HMAC integrity check', () async {
      final original = PlaylistSource(
        id: 'm3u_1',
        name: 'My Playlist',
        type: PlaylistType.m3u,
        createdAt: DateTime.now(),
      );
      await vault.saveSession(original);

      final file = File('${tempDir.path}/.novastream_session.enc');
      final content = await file.readAsString();
      final parts = content.split(':');
      expect(parts.length, 3);
      // Tamper with ciphertext bytes
      final tamperedContent = '${parts[0]}:${parts[1]}:${parts[2]}tampered';
      await file.writeAsString(tamperedContent);

      final restored = await vault.loadSession();
      expect(restored, isNull);
    });

    test('Uses fresh IV on every save so repeated writes produce distinct ciphertext', () async {
      final original = PlaylistSource(
        id: 'm3u_iv',
        name: 'My Playlist',
        type: PlaylistType.m3u,
        createdAt: DateTime(2026, 11, 1),
      );
      final file = File('${tempDir.path}/.novastream_session.enc');

      await vault.saveSession(original);
      final firstCipher = await file.readAsString();

      await vault.saveSession(original);
      final secondCipher = await file.readAsString();

      expect(firstCipher, isNot(equals(secondCipher)));
    });

    test('Restores legacy v1 2-part session file and upgrades it on disk to 3-part format', () async {
      final original = PlaylistSource(
        id: 'xtream_legacy',
        name: 'legacy_user',
        type: PlaylistType.xtream,
        serverUrl: 'http://legacy.iptv:8080',
        username: 'legacy',
        password: 'old_password',
        createdAt: DateTime(2026, 1, 1),
      );
      final legacyKey = sha256.convert(utf8.encode('NovaStream_tv_app_sec_v1_salt_98471')).bytes;
      final plainBytes = utf8.encode(json.encode(original.toJson()));
      final cipherBytes = <int>[
        for (int i = 0; i < plainBytes.length; i++) plainBytes[i] ^ legacyKey[i % legacyKey.length],
      ];
      final tag = Hmac(sha256, legacyKey).convert(cipherBytes).toString();
      final file = File('${tempDir.path}/.novastream_session.enc');
      await file.writeAsString('$tag:${base64.encode(cipherBytes)}');

      final restored = await vault.loadSession();
      expect(restored, isNotNull);
      expect(restored!.username, 'legacy');
      expect(restored.password, 'old_password');

      final upgradedDisk = await file.readAsString();
      expect(upgradedDisk.split(':').length, 3);
    });
  });
}
