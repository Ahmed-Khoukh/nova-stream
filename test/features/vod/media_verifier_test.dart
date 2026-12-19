import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/media_verifier.dart';

void main() {
  group('MediaVerifier', () {
    test('accepts exact title matches with perfect score', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Inception'},
        candidateTitle: 'Inception (2010)',
        releaseYear: 2010,
      );
      expect(result.isAccepted, isTrue);
      expect(result.score, greaterThanOrEqualTo(0.90));
    });

    test('matches foreign titles via hydrated multi-alias set', () {
      final aliases = {
        'Attack on Titan',
        'Shingeki no Kyojin',
        '進撃の巨人',
        'هجوم العمالقة',
      };

      // Candidate uploaded using Japanese romanized title
      final result1 = MediaVerifier.verifyCandidate(
        validAliases: aliases,
        candidateTitle: 'Shingeki no Kyojin S01E01 1080p',
        isTv: true,
        episode: 1,
      );
      expect(result1.isAccepted, isTrue);
      expect(result1.matchedAlias, 'Shingeki no Kyojin');

      // Candidate uploaded using Arabic translation
      final result2 = MediaVerifier.verifyCandidate(
        validAliases: aliases,
        candidateTitle: 'هجوم العمالقة الموسم الاول الحلقة 1',
        isTv: true,
        episode: 1,
      );
      expect(result2.isAccepted, isTrue);
    });

    test('accepts sequel titles across Roman and cardinal numerals', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'A Quiet Place Part II'},
        candidateTitle: 'A Quiet Place Part 2 (2020) 1080p',
        releaseYear: 2020,
      );
      expect(result.isAccepted, isTrue);
      expect(result.score, greaterThanOrEqualTo(0.85));
    });

    test('tolerates common human typos in candidate titles', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Oppenheimer'},
        candidateTitle: 'Oppenhimer (2023) [WEBRip]',
        releaseYear: 2023,
      );
      expect(result.isAccepted, isTrue);
      expect(result.titleSimilarity, greaterThanOrEqualTo(0.85));
    });

    test('accommodates film festival vs streaming digital release gaps (2-3 years)', () {
      // Movie premiered at Cannes 2023, released digitally in 2025
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Anatomy of a Fall'},
        candidateTitle: 'Anatomy of a Fall (2025) 1080p WEB-DL',
        releaseYear: 2023,
      );
      expect(result.isAccepted, isTrue);
      expect(result.yearConfidence, 0.85);
    });

    test('strictly rejects old remakes across large year gaps (e.g. 1989 vs 2024)', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Road House'},
        candidateTitle: 'Road House (1989) Remastered 1080p',
        releaseYear: 2024,
      );
      expect(result.isAccepted, isFalse);
      expect(result.score, 0.0);
      expect(result.rejectionReason, contains('Release year mismatch'));
    });

    test('enforces strict TV episode verification', () {
      // Searching for Episode 2, but candidate is Episode 5
      final mismatchResult = MediaVerifier.verifyCandidate(
        validAliases: {'Breaking Bad'},
        candidateTitle: 'Breaking Bad S01E05 1080p',
        isTv: true,
        episode: 2,
      );
      expect(mismatchResult.isAccepted, isFalse);
      expect(mismatchResult.rejectionReason, contains('Mismatched TV episode'));

      // Correct episode matches
      final matchResult = MediaVerifier.verifyCandidate(
        validAliases: {'Breaking Bad'},
        candidateTitle: 'Breaking Bad S01E02 1080p',
        isTv: true,
        episode: 2,
      );
      expect(matchResult.isAccepted, isTrue);
    });

    test('strictly rejects 21-minute YouTube gaming clip for feature film', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'The Birthday Gift'},
        candidateTitle: 'The Birthday Gift [Caylus unboxing]',
        releaseYear: 2024,
        candidateDuration: 1264, // 21m 4s
        expectedRuntimeMinutes: 95,
      );
      expect(result.isAccepted, isFalse);
      expect(result.score, 0.0);
      expect(result.durationConfidence, 0.0);
      expect(result.rejectionReason, contains('Duration mismatch/deficit'));
    });

    test('accepts valid theatrical feature film within normal runtime window', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'The Birthday Gift'},
        candidateTitle: 'The Birthday Gift (2024) 1080p WEB-DL',
        releaseYear: 2024,
        candidateDuration: 5700, // 95 mins
        expectedRuntimeMinutes: 95,
      );
      expect(result.isAccepted, isTrue);
      expect(result.durationConfidence, 1.0);
      expect(result.score, greaterThanOrEqualTo(0.90));
    });

    test('accepts Extended/Director Cut (+35% to +60% duration)', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'The Lord of the Rings: The Return of the King'},
        candidateTitle: 'The Lord of the Rings: The Return of the King Extended Edition 1080p',
        releaseYear: 2003,
        candidateDuration: 15780, // 263 mins
        expectedRuntimeMinutes: 201, // Theatrical
      );
      expect(result.isAccepted, isTrue);
      expect(result.durationConfidence, greaterThanOrEqualTo(0.80));
    });

    test('exempts short films under 40 minutes when flagged as short film', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'The Wonderful Story of Henry Sugar'},
        candidateTitle: 'The Wonderful Story of Henry Sugar (2023) 1080p',
        releaseYear: 2023,
        candidateDuration: 2220, // 37 mins
        expectedRuntimeMinutes: 37,
        isShortFilm: true,
      );
      expect(result.isAccepted, isTrue);
      expect(result.durationConfidence, 1.0);
    });

    test('accepts split multi-part rips (e.g. Part 1, 35 mins)', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Lawrence of Arabia'},
        candidateTitle: 'Lawrence of Arabia 1962 Part 1 1080p',
        releaseYear: 1962,
        candidateDuration: 2100, // 35 mins
        expectedRuntimeMinutes: 70, // half of total
      );
      expect(result.isAccepted, isTrue);
      expect(result.durationConfidence, greaterThanOrEqualTo(0.65));
    });

    test('rejects promo/trailer clips under 5 minutes for TV series', () {
      final result = MediaVerifier.verifyCandidate(
        validAliases: {'Game of Thrones'},
        candidateTitle: 'Game of Thrones S01E01 Preview Clip',
        isTv: true,
        episode: 1,
        candidateDuration: 180, // 3 mins
      );
      expect(result.isAccepted, isFalse);
      expect(result.durationConfidence, 0.0);
    });
  });
}
