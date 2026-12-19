import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/media_verifier.dart';

void main() {
  group('MediaVerifier Language & Dubbed Awareness Tests', () {
    test('penalizes [Hindi] dubbed candidate when originalLanguage is en', () {
      final hindiResult = MediaVerifier.verifyCandidate(
        validAliases: {'Verity'},
        candidateTitle: 'Verity [Hindi]',
        fullContext: '2026-10-02',
        releaseYear: 2026,
        originalLanguage: 'en',
      );

      final englishResult = MediaVerifier.verifyCandidate(
        validAliases: {'Verity'},
        candidateTitle: 'Verity',
        fullContext: '2026-10-02',
        releaseYear: 2026,
        originalLanguage: 'en',
      );

      expect(hindiResult.isAccepted, isTrue);
      expect(hindiResult.score, closeTo(0.65, 0.05));

      expect(englishResult.isAccepted, isTrue);
      expect(englishResult.score, 1.00);

      // Clean English release strictly outscores dubbed candidate
      expect(englishResult.score, greaterThan(hindiResult.score));
    });

    test('does not penalize legit movie titles containing nationality words (e.g. The French Dispatch)', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'The French Dispatch', 'The French Dispatch of the Liberty, Kansas Evening Sun'},
        candidateTitle: 'The French Dispatch 1080p BluRay',
        fullContext: '2021',
        releaseYear: 2021,
        originalLanguage: 'en',
      );

      expect(result.isAccepted, isTrue);
      // Since "French" is in validAliases, it must not receive a language penalty
      expect(result.score, greaterThanOrEqualTo(0.95));
    });

    test('does not penalize [Hindi] candidate when originalLanguage is hi (Bollywood media)', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Jawan'},
        candidateTitle: 'Jawan [Hindi] 1080p',
        fullContext: '2023',
        releaseYear: 2023,
        originalLanguage: 'hi',
      );

      expect(result.isAccepted, isTrue);
      expect(result.score, 1.00);
    });

    test('strictly rejects dubbed candidate when preferSubbed is true', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Yalı Çapkını', 'Golden Boy'},
        candidateTitle: 'Yalı Çapkını [Hindi Dubbed] Ep 1',
        fullContext: 'bölüm 1',
        isTv: true,
        episode: 1,
        originalLanguage: 'tr',
        preferSubbed: true,
      );

      expect(result.isAccepted, isFalse);
      expect(result.score, 0.0);
    });
  });
}
