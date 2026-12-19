import 'dart:math' as math;

/// Algorithmic, character-level fuzzy string matching utility using
/// Damerau-Levenshtein edit distance.
///
/// Handles character insertions, deletions, substitutions, and adjacent
/// transpositions. Zero hardcoded dictionaries or language dependencies.
class FuzzyStringMatcher {
  const FuzzyStringMatcher._();

  /// Calculates the normalized Damerau-Levenshtein similarity between two strings.
  ///
  /// Returns a score between `0.0` (no similarity) and `1.0` (exact match).
  static double calculateSimilarity(String s1, String s2) {
    final str1 = s1.trim().toLowerCase();
    final str2 = s2.trim().toLowerCase();

    if (str1 == str2) return 1.0;
    if (str1.isEmpty || str2.isEmpty) return 0.0;

    final len1 = str1.length;
    final len2 = str2.length;

    // Fast-path length disparity check: if one is over 3x longer than the other,
    // similarity cannot exceed 0.33.
    final maxLen = math.max(len1, len2);
    final minLen = math.min(len1, len2);
    if (minLen > 0 && (maxLen / minLen) > 3.0) {
      return 0.0;
    }

    // 2D matrix for Damerau-Levenshtein
    final d = List.generate(
      len1 + 1,
      (_) => List<int>.filled(len2 + 1, 0),
      growable: false,
    );

    for (var i = 0; i <= len1; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= len2; j++) {
      d[0][j] = j;
    }

    for (var i = 1; i <= len1; i++) {
      final code1 = str1.codeUnitAt(i - 1);
      for (var j = 1; j <= len2; j++) {
        final code2 = str2.codeUnitAt(j - 1);
        final cost = code1 == code2 ? 0 : 1;

        var minCost = d[i - 1][j] + 1; // deletion
        final insertionCost = d[i][j - 1] + 1;
        if (insertionCost < minCost) minCost = insertionCost;

        final substitutionCost = d[i - 1][j - 1] + cost;
        if (substitutionCost < minCost) minCost = substitutionCost;

        d[i][j] = minCost;

        // Damerau adjacent transposition
        if (i > 1 &&
            j > 1 &&
            code1 == str2.codeUnitAt(j - 2) &&
            str1.codeUnitAt(i - 2) == code2) {
          final transCost = d[i - 2][j - 2] + cost;
          if (transCost < d[i][j]) {
            d[i][j] = transCost;
          }
        }
      }
    }

    final distance = d[len1][len2];
    return math.max(0.0, 1.0 - (distance / maxLen));
  }

  /// Calculates token-level fuzzy overlap between a query string and candidate string.
  ///
  /// For every token in [query], finds the highest character similarity match in [candidate].
  /// Returns the average of best token similarities (0.0 to 1.0).
  static double calculateTokenSimilarity(String query, String candidate) {
    final qTokens = query
        .toLowerCase()
        .split(RegExp(r'[\s._\-]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final cTokens = candidate
        .toLowerCase()
        .split(RegExp(r'[\s._\-]+'))
        .where((t) => t.isNotEmpty)
        .toList();

    if (qTokens.isEmpty || cTokens.isEmpty) return 0.0;

    double totalScore = 0.0;
    for (final q in qTokens) {
      double bestTokenSim = 0.0;
      for (final c in cTokens) {
        final sim = calculateSimilarity(q, c);
        if (sim > bestTokenSim) {
          bestTokenSim = sim;
          if (bestTokenSim >= 0.99) break; // Perfect token match
        }
      }
      totalScore += bestTokenSim;
    }

    return totalScore / qTokens.length;
  }
}
