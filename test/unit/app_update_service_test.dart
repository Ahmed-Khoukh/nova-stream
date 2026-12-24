import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/services/app_update_service.dart';
import 'package:nova_iptv/core/theme/app_theme.dart';
import 'package:nova_iptv/core/widgets/app_update_dialog.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';

void main() {
  group('AppUpdateService.normalizeVersion', () {
    test('strips leading v/V, build metadata, and pre-release suffixes', () {
      expect(AppUpdateService.normalizeVersion('v1.2.1'), '1.2.1');
      expect(AppUpdateService.normalizeVersion('V2.0.0'), '2.0.0');
      expect(AppUpdateService.normalizeVersion('1.2.1-debug'), '1.2.1');
      expect(AppUpdateService.normalizeVersion('1.2.1+4'), '1.2.1');
      expect(AppUpdateService.normalizeVersion('  v1.3.0-beta+7  '), '1.3.0');
    });
  });

  group('AppUpdateService.isNewerVersion', () {
    test('compares semver segments numerically', () {
      expect(AppUpdateService.isNewerVersion('1.0.1', '1.0.2'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.0.1', '1.1.0'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.9.0', '1.10.0'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.9.9', '2.0.0'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.2.1-debug', '1.2.2'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.2.1', '1.2.1'), isFalse);
      expect(AppUpdateService.isNewerVersion('1.2.1+5', 'v1.2.1'), isFalse);
      expect(AppUpdateService.isNewerVersion('2.0.0', '1.9.9'), isFalse);
    });
  });

  group('AppUpdateService.selectApkAsset', () {
    const trustedPrefix =
        'https://github.com/Ahmed-Khoukh/nova-stream/releases/download/v1.0.2/';

    final assets = <Map<String, dynamic>>[
      {
        'name': 'NovaStream-v1.0.2-universal.apk',
        'browser_download_url': '${trustedPrefix}NovaStream-v1.0.2-universal.apk',
        'size': 40000000,
      },
      {
        'name': 'NovaStream-v1.0.2-arm64-v8a.apk',
        'browser_download_url': '${trustedPrefix}NovaStream-v1.0.2-arm64-v8a.apk',
        'size': 35000000,
      },
      {
        'name': 'NovaStream-v1.0.2-armeabi-v7a.apk',
        'browser_download_url': '${trustedPrefix}NovaStream-v1.0.2-armeabi-v7a.apk',
        'size': 32000000,
      },
      {
        'name': 'checksums.txt',
        'browser_download_url': '${trustedPrefix}checksums.txt',
        'size': 500,
      },
      {
        'name': 'evil-arm64-v8a.apk',
        'browser_download_url': 'https://evil.example.com/evil-arm64-v8a.apk',
        'size': 1000,
      },
    ];

    test('selects preferred ABI asset matching supportedAbis order', () {
      final selected32 = AppUpdateService.selectApkAsset(assets, ['armeabi-v7a']);
      expect(selected32?['name'], 'NovaStream-v1.0.2-armeabi-v7a.apk');

      final selected64 = AppUpdateService.selectApkAsset(
        assets,
        ['arm64-v8a', 'armeabi-v7a'],
      );
      expect(selected64?['name'], 'NovaStream-v1.0.2-arm64-v8a.apk');
    });

    test('falls back to first trusted APK when no ABI matches', () {
      final fallback = AppUpdateService.selectApkAsset(assets, ['mips']);
      expect(fallback?['name'], 'NovaStream-v1.0.2-universal.apk');
    });

    test('rejects untrusted URLs and non-APK assets', () {
      final untrustedOnly = <Map<String, dynamic>>[
        {
          'name': 'fake-arm64-v8a.apk',
          'browser_download_url': 'https://attacker.invalid/fake-arm64-v8a.apk',
        },
        {
          'name': 'notes.md',
          'browser_download_url': '${trustedPrefix}notes.md',
        },
      ];
      expect(AppUpdateService.selectApkAsset(untrustedOnly, ['arm64-v8a']), isNull);
    });
  });

  testWidgets('showAppUpdateDialog renders LTR version pill, stripped notes, and TvFocusable actions', (tester) async {
    const info = AppUpdateInfo(
      currentVersion: '1.0.1',
      latestVersion: '1.0.2',
      releaseNotes: '## What\'s New\n- **Faster** `libmpv` decoding',
      downloadUrl:
          'https://github.com/Ahmed-Khoukh/nova-stream/releases/download/v1.0.2/NovaStream-v1.0.2-armeabi-v7a.apk',
      apkFileName: 'NovaStream-v1.0.2-armeabi-v7a.apk',
      apkSizeBytes: 32 * 1024 * 1024,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showAppUpdateDialog(
                context,
                info,
                updateService: AppUpdateService(),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Update Available'), findsOneWidget);
    final pill = tester.widget<Text>(find.text('v1.0.1 → v1.0.2'));
    expect(pill.textDirection, TextDirection.ltr);
    expect(find.text('32.0 MB'), findsOneWidget);
    expect(find.textContaining('Faster libmpv decoding'), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('##'), findsNothing);
    expect(find.byType(TvFocusable), findsNWidgets(2));
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Update Now'), findsOneWidget);
  });
}
