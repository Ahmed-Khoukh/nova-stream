import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/utils/fuzzy_string_matcher.dart';

void main() {
  group('FuzzyStringMatcher', () {
    test('returns 1.0 for identical strings', () {
      expect(FuzzyStringMatcher.calculateSimilarity('Gladiator', 'Gladiator'), 1.0);
      expect(FuzzyStringMatcher.calculateSimilarity('Oppenheimer', 'oppenheimer'), 1.0);
      expect(FuzzyStringMatcher.calculateSimilarity('  Dune  ', 'dune'), 1.0);
    });

    test('returns 0.0 for empty strings', () {
      expect(FuzzyStringMatcher.calculateSimilarity('', 'Dune'), 0.0);
      expect(FuzzyStringMatcher.calculateSimilarity('Dune', ''), 0.0);
      expect(FuzzyStringMatcher.calculateSimilarity('', ''), 1.0);
    });

    test('tolerates common human typos with high similarity (>= 0.90)', () {
      // 1-character omission in 11-char string: 10/11 = 90.9%
      final oppenheimerSim = FuzzyStringMatcher.calculateSimilarity('oppenhimer', 'oppenheimer');
      expect(oppenheimerSim, greaterThanOrEqualTo(0.90));

      // 1-character omission in 12-char string: 11/12 = 91.7%
      final interstellarSim = FuzzyStringMatcher.calculateSimilarity('interstelar', 'interstellar');
      expect(interstellarSim, greaterThanOrEqualTo(0.90));

      // 1-character typo in 9-char string: 8/9 = 88.8%
      final gladiatorSim = FuzzyStringMatcher.calculateSimilarity('gladiater', 'gladiator');
      expect(gladiatorSim, greaterThanOrEqualTo(0.85));
    });

    test('handles adjacent character transposition using Damerau distance', () {
      // 'teh' vs 'the' is 1 transposition cost rather than 2 substitutions
      final sim = FuzzyStringMatcher.calculateSimilarity('teh', 'the');
      expect(sim, closeTo(0.66, 0.02));
    });

    test('scores completely unrelated media titles very low (< 0.30)', () {
      final sim = FuzzyStringMatcher.calculateSimilarity('Collision Course', 'WWE Smackdown');
      expect(sim, lessThan(0.30));

      final sim2 = FuzzyStringMatcher.calculateSimilarity('A Quiet Place', 'Fast and Furious');
      expect(sim2, lessThan(0.30));
    });

    test('calculates token-level similarity across embedded upload strings', () {
      final tokenSim = FuzzyStringMatcher.calculateTokenSimilarity(
        'Inception',
        'Inception 2010 1080p BluRay x264',
      );
      expect(tokenSim, greaterThanOrEqualTo(0.95));

      final multiTokenSim = FuzzyStringMatcher.calculateTokenSimilarity(
        'Dune Part Two',
        'Dune.Part.Two.2024.1080p.WEBRip',
      );
      expect(multiTokenSim, greaterThanOrEqualTo(0.90));
    });
  });
}
