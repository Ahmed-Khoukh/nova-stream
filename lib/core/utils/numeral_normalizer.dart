/// Algorithmic Roman numeral parser and title canonicalizer.
///
/// Converts Roman numerals to standard Arabic cardinal digits (e.g. "Part II" -> "Part 2",
/// "Rocky IV" -> "Rocky 4") to ensure bi-directional sequel matching without hardcoded
/// movie lists.
class NumeralNormalizer {
  const NumeralNormalizer._();

  static const Map<String, int> _romanMap = {
    'I': 1,
    'V': 5,
    'X': 10,
    'L': 50,
    'C': 100,
    'D': 500,
    'M': 1000,
  };

  /// Parses a valid Roman numeral string into its integer value.
  ///
  /// Returns `null` if the input is not a strictly valid Roman numeral.
  static int? parseRoman(String s) {
    final upper = s.trim().toUpperCase();
    if (upper.isEmpty) return null;

    // Strict regex check for standard Roman numeral syntax up to 3999 (MMMCMXCIX)
    final validRoman = RegExp(
      r'^(M{0,3})(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$',
    );
    if (!validRoman.hasMatch(upper)) return null;

    int sum = 0;
    int prev = 0;
    for (int i = upper.length - 1; i >= 0; i--) {
      final val = _romanMap[upper[i]];
      if (val == null) return null;
      if (val < prev) {
        sum -= val;
      } else {
        sum += val;
      }
      prev = val;
    }
    return sum > 0 ? sum : null;
  }

  /// Canonicalizes Roman numerals in a title string to standard digits.
  ///
  /// Examples:
  /// - `"A Quiet Place Part II"` -> `"A Quiet Place Part 2"`
  /// - `"Rocky IV"` -> `"Rocky 4"`
  /// - `"Fast X"` -> `"Fast 10"`
  /// - `"I Am Legend"` -> `"I Am Legend"` (standalone "I" preserved)
  /// - `"Part I"` -> `"Part 1"` ("I" after "Part" or "Chapter" is converted)
  static String canonicalize(String title) {
    if (title.isEmpty) return '';

    var result = title;

    // 1. Convert "Part I", "Chapter I", "Vol I", "Season I" explicitly
    result = result.replaceAllMapped(
      RegExp(r'\b(part|chapter|vol|volume|season|episode|ep|book)\s+([ivxlcdm]+)\b', caseSensitive: false),
      (match) {
        final prefix = match.group(1)!;
        final roman = match.group(2)!;
        final parsed = parseRoman(roman);
        return parsed != null ? '$prefix $parsed' : match.group(0)!;
      },
    );

    // 2. Convert multi-character Roman numerals (II, III, IV, V, VI, VII, VIII, IX, X, XI, etc.)
    // Safely excludes single "I" to protect English pronoun "I"
    result = result.replaceAllMapped(
      RegExp(r'\b(M{0,3})(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{2,3}|V|X)\b', caseSensitive: false),
      (match) {
        final roman = match.group(0)!;
        final parsed = parseRoman(roman);
        return parsed != null ? parsed.toString() : roman;
      },
    );

    // 3. Normalize multiple spaces
    return result.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
