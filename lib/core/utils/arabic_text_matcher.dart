/// Normalization and fuzzy matching utility for Arabic and multilingual media titles.
/// Standardizes orthography, removes common qualifiers (e.g. "فيلم", "مسلسل", "مترجم"),
/// and calculates token similarity to avoid blind or false scraper matches.
class ArabicTextMatcher {
  static final RegExp _diacriticsRegex = RegExp(r'[\u064B-\u065F\u0670\u0640]');
  static final RegExp _punctuationRegex = RegExp(r'''[!"#$%&'()*+,\-./:;<=>?@\[\]\\^_`{|}~،؛؟«»"']''');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _dubbedPattern = RegExp(
    r'(?:^|[^\w\u0600-\u06FF])(?:(?:ال)?(?:مدبلج|مدبلجه|مدبلجة|دبلجة|دوبلاج)|dubbed|dub)(?:$|[^\w\u0600-\u06FF])',
    caseSensitive: false,
  );
  static final RegExp _subbedPattern = RegExp(
    r'(?:^|[^\w\u0600-\u06FF])(?:(?:ال)?(?:مترجم|مترجمه|مترجمة|ترجمة)|subbed|sub|softsub|hardsub)(?:$|[^\w\u0600-\u06FF])',
    caseSensitive: false,
  );

  static String _safeDecodeUri(String text) {
    if (!text.contains('%')) return text;
    try {
      return Uri.decodeFull(text);
    } catch (_) {
      return text;
    }
  }

  /// Returns true if [text] (including URL-encoded slugs) carries a dubbed marker.
  static bool containsDubbedMarker(String text) =>
      _dubbedPattern.hasMatch(_safeDecodeUri(text));

  /// Words and qualifiers frequently added by scrapers and streaming sites
  static const Set<String> _noiseWords = {
    'فيلم',
    'افلام',
    'مسلسل',
    'مسلسلات',
    'برنامج',
    'انمي',
    'أنمي',
    'مترجم',
    'مترجمه',
    'مترجمة',
    'مدبلج',
    'مدبلجه',
    'مدبلجة',
    'اون',
    'لاين',
    'اونلاين',
    'مشاهده',
    'مشاهدة',
    'تحميل',
    'حصري',
    'حصريا',
    'كامل',
    'كامله',
    'كاملة',
    'جوده',
    'جودة',
    'بجوده',
    'بجودة',
    'عاليه',
    'عالية',
    'دقه',
    'دقة',
    'نسخه',
    'نسخة',
    'اصليه',
    'أصليه',
    'أصلية',
    'اصلية',
    'سيرفر',
    'سيرفرات',
    'موسم',
    'الموسم',
    'حلقة',
    'الحلقة',
    'sezon',
    'bölüm',
    'bolum',
    'من',
    'في',
    'على',
    'الى',
    'إلى',
    'عن',
    'مع',
    'webdl',
    'webrip',
    'bluray',
    'hd',
    'fhd',
    '4k',
    '1080p',
    '720p',
    'x264',
    'x265',
    'hevc',
    'the',
    'a',
    'an',
    'of',
    'in',
    'on',
    'at',
    'to',
    'for',
    'with',
    'by',
    'from',
    'and',
    'or',
    'as',
    'is',
    'it',
    'its',
    'de',
    'la',
    'el',
    'le',
    'les',
    'des',
    'en',
    'du',
    'del',
    'der',
    'die',
    'das',
    'und',
    'von',
    'movie',
    'film',
    'series',
    'show',
    'tv',
    'season',
    'episode',
    'full',
    'hindi',
    'dubbed',
    'subbed',
    'dual',
    'audio',
  };

  /// Disallowed combat sports, wrestling, and promotional event keywords
  /// that commonly pollute movie title searches.
  static const Set<String> _disallowedSportsKeywords = {
    'mpw',
    'wwe',
    'aew',
    'ufc',
    'mma',
    'bellator',
    'pfl',
    'raw',
    'smackdown',
    'nxt',
    'wrestling',
    'wrestlemania',
    'summerslam',
    'royal rumble',
    'dynamite',
    'rampage',
    'boxing',
    'fight night',
    'full show',
    'highlights',
    'pre show',
    'kickoff',
  };

  /// Normalizes Arabic text by standardizing characters, removing diacritics,
  /// punctuation, and optionally noise terms.
  static String normalize(String text, {bool stripNoise = true}) {
    if (text.isEmpty) return '';

    var s = text.toLowerCase();

    // 1. Remove Arabic diacritics (tashkeel) and tatweel/kashida
    s = s.replaceAll(_diacriticsRegex, '');

    // 2. Standardize Alef forms (أ, إ, آ, ٱ -> ا)
    s = s.replaceAll(RegExp(r'[أإآٱ]'), 'ا');

    // 3. Standardize Taa Marbuta / Haa (ة -> ه)
    s = s.replaceAll('ة', 'ه');

    // 4. Standardize Alef Maqsura / Yaa (ى -> ي)
    s = s.replaceAll('ى', 'ي');

    // 5. Replace punctuation and symbols with space
    s = s.replaceAll(_punctuationRegex, ' ');

    // 6. Tokenize & clean whitespace
    final tokens = s.split(_whitespaceRegex).where((t) => t.isNotEmpty).toList();

    if (!stripNoise) {
      return tokens.join(' ');
    }

    // 7. Filter noise terms and leading 'الـ'
    final filtered = <String>[];
    for (var token in tokens) {
      // Remove years like (2024), 2023
      if (RegExp(r'^(?:19|20)\d{2}$').hasMatch(token)) continue;

      if (_noiseWords.contains(token)) continue;

      // Strip definite article 'ال' if word length > 3 (e.g. 'الكبير' -> 'كبير', but keep 'الى')
      if (token.startsWith('ال') && token.length > 3) {
        token = token.substring(2);
      }

      // Strip preposition 'ب' if remainder is a noise word (e.g. 'بجوده' -> 'جوده')
      if (token.startsWith('ب') && token.length > 3 && _noiseWords.contains(token.substring(1))) {
        continue;
      }

      if (token.isNotEmpty && !_noiseWords.contains(token)) {
        filtered.add(token);
      }
    }

    return filtered.join(' ');
  }

  /// Extracts meaningful search tokens from a title string.
  static List<String> tokenize(String title) {
    final normalized = normalize(title, stripNoise: true);
    if (normalized.isEmpty) return [];
    return normalized.split(_whitespaceRegex).where((t) => t.isNotEmpty).toList();
  }

  /// Scores a candidate media card against a search query, taking into account
  /// title token overlap, exact title matching, sports/event blacklists,
  /// strict core-word containment, and release year consistency.
  static double scoreCandidate({
    required String query,
    required String candidateTitle,
    String? fullContext,
    int? releaseYear,
    bool isTv = false,
    int? episode,
    bool preferSubbed = false,
  }) {
    if (query.trim().isEmpty) return 0.0;

    final decodedTitle = _safeDecodeUri(candidateTitle);
    final decodedContext = _safeDecodeUri(fullContext ?? '');
    final lowerQuery = query.toLowerCase();
    final lowerCand = decodedTitle.toLowerCase();
    final lowerContext = decodedContext.toLowerCase();
    final combinedCandText = '$lowerCand $lowerContext';

    // 1. Anti-Dubbed Gate: If preferSubbed is true, reject any candidate marked as dubbed (مدبلج / dubbed)
    // unless the user's query explicitly sought dubbed content.
    if (preferSubbed) {
      final isDubbed = _dubbedPattern.hasMatch(combinedCandText);
      final queryWantsDubbed = _dubbedPattern.hasMatch(lowerQuery);

      if (isDubbed && !queryWantsDubbed) {
        return 0.0; // Hard rejection: dubbed content rejected when subbed/original is preferred
      }
    }

    // 2. Blacklist Gate: Reject combat sports, wrestling, and PPV fight shows
    // unless the user's query explicitly contains that keyword (e.g. query has "wwe" or "ufc").
    for (final sportKey in _disallowedSportsKeywords) {
      if (!lowerQuery.contains(sportKey)) {
        final regex = RegExp(r'\b' + RegExp.escape(sportKey) + r'\b');
        if (regex.hasMatch(combinedCandText)) {
          return 0.0; // Hard rejection for combat sports/wrestling pollutions
        }
      }
    }

    // 3. Check TV series episode requirement
    if (isTv && episode != null) {
      final epStr = episode.toString();
      final epRegex = RegExp(
        r'(?:الحلقة|حلقة|episode|ep)[\s\-_]*(?<!\d)' + epStr + r'(?!\d)',
        caseSensitive: false,
      );
      final checkText = '$decodedTitle $decodedContext';
      final hasAnyEpisode = RegExp(r'(?:الحلقة|حلقة|episode|ep)[\s\-_]*\d+', caseSensitive: false);
      if (hasAnyEpisode.hasMatch(checkText) && !epRegex.hasMatch(checkText)) {
        return 0.0; // Hard rejection if candidate is for another episode
      }
    }

    final qTokens = tokenize(query);
    final cTokens = tokenize(decodedTitle);

    if (qTokens.isEmpty || cTokens.isEmpty) return 0.0;

    final qSet = qTokens.toSet();
    final cSet = cTokens.toSet();
    final intersection = qSet.intersection(cSet);

    // 3. Strict Core Content Word Containment Gate (Fail-Closed):
    // Prevents matching completely unrelated media due to incidental connector words.
    if (qSet.length == 1) {
      if (!intersection.contains(qSet.first)) {
        return 0.0;
      }
      if (cSet.length >= 4 && !lowerCand.startsWith(lowerQuery) && !lowerCand.endsWith(lowerQuery)) {
        return 0.0;
      }
    } else if (qSet.length <= 3) {
      // For 2-3 content words (e.g. "A Story of Derry", "Collision Course", "ولاد رزق"),
      // 100% of the query tokens MUST be present in the candidate title!
      if (intersection.length < qSet.length) {
        return 0.0; // Hard rejection: missing core content words
      }
    } else {
      // For 4+ words, require at least 75% containment
      final ratio = intersection.length / qSet.length;
      if (ratio < 0.75) {
        return 0.0; // Hard rejection
      }
    }

    // 4. Hard Release Year Gate:
    // Any candidate with an explicit release year deviating > 1 year is strictly disqualified.
    if (releaseYear != null && releaseYear > 1900) {
      final checkText = '$decodedTitle $decodedContext';
      final yearMatches = RegExp(r'\b(19\d{2}|20\d{2})\b').allMatches(checkText);
      if (yearMatches.isNotEmpty) {
        final candidateYears = yearMatches.map((m) => int.tryParse(m.group(1)!)).whereType<int>().toSet();
        final hasCompatibleYear = candidateYears.any((y) => (y - releaseYear).abs() <= 1);
        if (!hasCompatibleYear) {
          return 0.0; // Hard rejection: year conflict (e.g. 1989 vs 2026)
        }
      }
    }

    // 5. Dice coefficient scoring
    double score = (2.0 * intersection.length) / (qSet.length + cSet.length);

    // 6. Exact Title Match Bonus:
    final normQ = normalize(query, stripNoise: true);
    final normC = normalize(decodedTitle, stripNoise: true);
    if (normQ == normC || (qSet.length == cSet.length && intersection.length == qSet.length)) {
      score += 1.0; // High priority for exact title match
    }

    // 7. Confirmed Release Year Bonus
    if (releaseYear != null && releaseYear > 1900) {
      final checkText = '$decodedTitle $decodedContext';
      final yearMatches = RegExp(r'\b(19\d{2}|20\d{2})\b').allMatches(checkText);
      if (yearMatches.isNotEmpty) {
        final candidateYears = yearMatches.map((m) => int.tryParse(m.group(1)!)).whereType<int>().toSet();
        if (candidateYears.contains(releaseYear)) {
          score += 0.5; // Correct release year confirmed
        }
      }
    }

    // 8. Confirmed TV Series Episode Bonus
    if (isTv && episode != null) {
      final epStr = episode.toString();
      final epRegex = RegExp(
        r'(?:الحلقة|حلقة|episode|ep|bölüm|bolum)[\s\-_]*(?<!\d)' + epStr + r'(?!\d)',
        caseSensitive: false,
      );
      final checkText = '$decodedTitle $decodedContext';
      if (epRegex.hasMatch(checkText)) {
        score += 0.5; // Correct episode confirmed
      }
    }

    // 9. Subbed Release Priority Bonus:
    if (preferSubbed) {
      if (_subbedPattern.hasMatch(combinedCandText)) {
        score += 0.6; // Priority bonus for verified subbed original audio release
      }
    }

    return score < 0.0 ? 0.0 : score;
  }

  /// Calculates the token overlap similarity score between a query and a candidate string (0.0 to 1.0).
  static double calculateSimilarity(String query, String candidate) {
    final qTokens = tokenize(query);
    final cTokens = tokenize(candidate);

    if (qTokens.isEmpty || cTokens.isEmpty) return 0.0;

    final qSet = qTokens.toSet();
    final cSet = cTokens.toSet();

    final intersection = qSet.intersection(cSet);
    if (intersection.isEmpty) {
      // Check partial substring match for multi-word queries
      var partialMatches = 0;
      for (final q in qSet) {
        if (cSet.any((c) => c.contains(q) || q.contains(c))) {
          partialMatches++;
        }
      }
      return partialMatches / qSet.length * 0.75;
    }

    // Ratio of query tokens present in the candidate title
    return intersection.length / qSet.length;
  }

  /// Determines whether a candidate title matches the search query.
  static bool isMatch(
    String query,
    String candidate, {
    double threshold = 0.5,
    bool isTv = false,
    int? episode,
  }) {
    if (query.trim().isEmpty || candidate.trim().isEmpty) return false;

    // Check TV series episode requirement if specified
    if (isTv && episode != null) {
      final epStr = episode.toString();
      final epRegex = RegExp(
        r'(?:الحلقة|حلقة|episode|ep)[\s\-_]*(?<!\d)' + epStr + r'(?!\d)',
        caseSensitive: false,
      );
      // If the candidate mentions an episode, it MUST match the requested episode
      final hasAnyEpisode = RegExp(r'(?:الحلقة|حلقة|episode|ep)[\s\-_]*\d+', caseSensitive: false);
      if (hasAnyEpisode.hasMatch(candidate) && !epRegex.hasMatch(candidate)) {
        return false;
      }
    }

    final score = calculateSimilarity(query, candidate);
    if (score >= threshold) return true;

    // Direct containment check on normalized strings
    final normQuery = normalize(query, stripNoise: true);
    final normCandidate = normalize(candidate, stripNoise: false);
    if (normQuery.isNotEmpty && normCandidate.contains(normQuery)) {
      return true;
    }

    return false;
  }
}

/// Universal multilingual alias for candidate scoring across Arabic, Turkish, and Western media.
typedef MediaTitleMatcher = ArabicTextMatcher;

