import 'dart:math' as math;
import '../../../../core/utils/fuzzy_string_matcher.dart';
import '../../../../core/utils/numeral_normalizer.dart';

/// Result of evaluating a media candidate stream against verified official metadata.
class MediaVerificationResult {
  final double score;
  final bool isAccepted;
  final String? matchedAlias;
  final double titleSimilarity;
  final double yearConfidence;
  final double durationConfidence;
  final String rejectionReason;

  const MediaVerificationResult({
    required this.score,
    required this.isAccepted,
    this.matchedAlias,
    this.titleSimilarity = 0.0,
    this.yearConfidence = 1.0,
    this.durationConfidence = 1.0,
    this.rejectionReason = '',
  });

  static const MediaVerificationResult rejected = MediaVerificationResult(
    score: 0.0,
    isAccepted: false,
    rejectionReason: 'Below confidence threshold',
  );
}

/// Production-grade media verification engine.
///
/// Implements multi-alias fuzzy matching (Damerau-Levenshtein), Roman numeral
/// canonicalization, and adaptive year decay scoring. Strictly adheres to
/// Section 3.6 of orchestrator.md.
class MediaVerifier {
  const MediaVerifier._();

  /// Extracts any 4-digit release year present in a candidate title or context string.
  static int? extractYear(String text) {
    final matches = RegExp(r'\b(19\d{2}|20\d{2})\b').allMatches(text);
    if (matches.isEmpty) return null;
    return int.tryParse(matches.last.group(1)!);
  }

  static final RegExp _dubbedOrDualPattern = RegExp(
    r'\b(?:dubbed|dub|dual[\s._\-]*audio|multi[\s._\-]*audio|مدبلج|مدبلجه|مدبلجة|دبلجة)\b',
    caseSensitive: false,
  );

  static const Map<String, Set<String>> _regionalLanguageMarkers = {
    'hi': {'hindi', 'hin', 'هندي'},
    'ta': {'tamil', 'tam', 'تاميلي'},
    'te': {'telugu', 'tel', 'تيلجو'},
    'ml': {'malayalam', 'mal'},
    'kn': {'kannada', 'kan'},
    'bn': {'bengali', 'ben'},
    'pa': {'punjabi', 'pan'},
    'ru': {'russian', 'rus'},
    'fr': {'french', 'fra', 'fre'},
    'de': {'german', 'ger', 'deu'},
    'it': {'italian', 'ita'},
    'es': {'spanish', 'esp', 'spa'},
    'pt': {'portuguese', 'por'},
  };

  /// Evaluates whether a candidate stream title or context advertises a dubbed
  /// or regional audio track that mismatches the media's original language.
  static bool hasMismatchedLanguageMarker({
    required String candidateTitle,
    required String combinedContext,
    required Set<String> validAliases,
    String? originalLanguage,
  }) {
    final orig = originalLanguage?.toLowerCase().trim();
    if (orig == null || orig.isEmpty) return false;

    final lowerTitle = candidateTitle.toLowerCase();
    final lowerContext = combinedContext.toLowerCase();

    // 1. Check bracketed markers e.g. [Hindi], (Hindi), [Tamil], [Dual Audio]
    final bracketMatches = RegExp(r'[\[\(]([^\]\)]+)[\]\)]').allMatches(lowerTitle);
    for (final match in bracketMatches) {
      final bracketContent = match.group(1)!;
      for (final entry in _regionalLanguageMarkers.entries) {
        if (entry.key != orig &&
            entry.value.any(
              (m) => RegExp('\\b${RegExp.escape(m)}\\b', caseSensitive: false).hasMatch(bracketContent),
            )) {
          return true;
        }
      }
      if (_dubbedOrDualPattern.hasMatch(bracketContent)) {
        return true;
      }
    }

    // 2. Token match on context, guarding against valid alias parts (e.g. "The French Dispatch")
    for (final entry in _regionalLanguageMarkers.entries) {
      if (entry.key == orig) continue;
      for (final marker in entry.value) {
        final regex = RegExp('\\b${RegExp.escape(marker)}\\b', caseSensitive: false);
        if (regex.hasMatch(lowerContext)) {
          final isPartOfAlias = validAliases.any((alias) => regex.hasMatch(alias.toLowerCase()));
          if (!isPartOfAlias) {
            return true;
          }
        }
      }
    }

    if (_dubbedOrDualPattern.hasMatch(lowerTitle)) {
      final isPartOfAlias = validAliases.any((alias) => _dubbedOrDualPattern.hasMatch(alias.toLowerCase()));
      if (!isPartOfAlias) {
        return true;
      }
    }

    return false;
  }

  /// Evaluates duration compatibility between a stream candidate and the expected runtime.
  ///
  /// Features:
  /// - Discards <40m clips for feature films (catches 21m YouTube clips and trailers).
  /// - Exempts short films (<40m) and TV episodes.
  /// - Allows split rips (`Part 1`, `Part 2`, `CD1`, `CD2`) with lower 30m floor.
  /// - Uses asymmetric tolerance window: [-30%, +60%] to accommodate Extended/Director cuts.
  static double calculateDurationConfidence({
    dynamic candidateDuration,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    bool isTv = false,
    bool isMultiPart = false,
  }) {
    if (isShortFilm) return 1.0;
    if (candidateDuration == null) return 1.0;

    final seconds = candidateDuration is num
        ? candidateDuration.toDouble()
        : (double.tryParse(candidateDuration.toString()) ?? 0.0);

    if (seconds <= 0) return 1.0;

    final candidateMinutes = seconds / 60.0;

    // 1. TV Episode checks
    if (isTv) {
      if (candidateMinutes < 5.0) return 0.0; // Promo/ad clip
      return 1.0;
    }

    // 2. Feature Film Minimum Floor
    final minFloor = isMultiPart ? 30.0 : 40.0;
    if (candidateMinutes < minFloor) {
      return 0.0; // Hard rejection: feature films are not <40 mins
    }

    // 3. Proximity to Expected TMDB Runtime (if available)
    if (expectedRuntimeMinutes != null && expectedRuntimeMinutes > 0) {
      final ratio = candidateMinutes / expectedRuntimeMinutes;
      if (ratio >= 0.70 && ratio <= 1.60) {
        return 1.0;
      } else if (ratio >= 0.50 && ratio < 0.70) {
        return isMultiPart ? 0.90 : 0.65;
      } else if (ratio > 1.60 && ratio <= 2.20) {
        return 0.80; // Extended / Director's Cut
      } else {
        return 0.0; // Drastic mismatch
      }
    }

    return 1.0;
  }

  /// Evaluates a candidate title and context against a set of official aliases.
  static MediaVerificationResult verifyCandidate({
    required Set<String> validAliases,
    required String candidateTitle,
    String? fullContext,
    int? releaseYear,
    bool isTv = false,
    int? season,
    int? episode,
    dynamic candidateDuration,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    bool isMultiPart = false,
    double acceptanceThreshold = 0.65,
    bool preferSubbed = false,
    String? originalLanguage,
  }) {
    if (validAliases.isEmpty || candidateTitle.trim().isEmpty) {
      return MediaVerificationResult.rejected;
    }

    final combinedContext = '$candidateTitle ${fullContext ?? ''}'.trim();

    // 1. Check Dubbed vs Subbed Requirement:
    // If preferSubbed is true, reject any candidate marked as dubbed (مدبلج / dubbed)
    // unless the target aliases explicitly ask for dubbed content.
    if (preferSubbed) {
      final lowerCombined = combinedContext.toLowerCase();
      final isDubbed = RegExp(r'\b(?:مدبلج|مدبلجه|مدبلجة|دبلجة|dubbed|dub)\b', caseSensitive: false).hasMatch(lowerCombined) ||
          lowerCombined.contains('مدبلج');
      final aliasWantsDubbed = validAliases.any((a) =>
          RegExp(r'\b(?:مدبلج|مدبلجه|مدبلجة|دبلجة|dubbed)\b', caseSensitive: false).hasMatch(a.toLowerCase()));

      if (isDubbed && !aliasWantsDubbed) {
        return const MediaVerificationResult(
          score: 0.0,
          isAccepted: false,
          rejectionReason: 'Candidate is dubbed, but original audio/subbed was requested',
        );
      }
    }

    // 2. Check TV Series Season & Episode Requirement
    if (isTv && episode != null) {
      final epStr = episode.toString();
      // Matches: Episode 5, Ep 5, E05, S01E05, 1x05, الحلقة 5, حلقة 5
      final targetEpRegex = RegExp(
        r'(?<![a-z0-9])(?:s\d{1,2}[\s\-_.]*e[\s\-_.]*|e(?=\d)|(?:ep\.?|episode|الحلقة|حلقة|bölüm|bolum)[\s\-_.]*)(?<!\d)0*' +
            epStr +
            r'(?!\d)',
        caseSensitive: false,
      );

      final anyEpRegex = RegExp(
        r'(?<![a-z0-9])(?:s\d{1,2}[\s\-_.]*e[\s\-_.]*|e(?=\d)|(?:ep\.?|episode|الحلقة|حلقة|bölüm|bolum)[\s\-_.]*)(?<!\d)\d+(?!\d)',
        caseSensitive: false,
      );

      final hasAnyEpisode = anyEpRegex.hasMatch(combinedContext);
      final hasTargetEpisode = targetEpRegex.hasMatch(combinedContext);

      // If the candidate specifies an episode that is NOT our target, hard reject
      if (hasAnyEpisode && !hasTargetEpisode) {
        return const MediaVerificationResult(
          score: 0.0,
          isAccepted: false,
          rejectionReason: 'Mismatched TV episode number',
        );
      }
    }

    // 2. Multi-Alias Fuzzy Matching with Roman Numeral Canonicalization
    final cleanCandidate = NumeralNormalizer.canonicalize(candidateTitle)
        .replaceAll(RegExp(r'''[!"#$%&'()*+,\-./:;<=>?@\[\]\\^_`{|}~،؛؟«»"']'''), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();

    double bestTitleSimilarity = 0.0;
    String? bestMatchedAlias;

    for (final rawAlias in validAliases) {
      final cleanAlias = NumeralNormalizer.canonicalize(rawAlias)
          .replaceAll(RegExp(r'''[!"#$%&'()*+,\-./:;<=>?@\[\]\\^_`{|}~،؛؟«»"']'''), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .toLowerCase();

      if (cleanAlias.isEmpty) continue;

      // Direct exact match fast path
      if (cleanAlias == cleanCandidate) {
        bestTitleSimilarity = 1.0;
        bestMatchedAlias = rawAlias;
        break;
      }

      // Exact substring containment bonus (e.g. candidate has release group/resolution suffix)
      if (cleanCandidate.contains(cleanAlias) || cleanAlias.contains(cleanCandidate)) {
        final ratio = math.min(cleanAlias.length, cleanCandidate.length) /
            math.max(cleanAlias.length, cleanCandidate.length);
        final score = 0.85 + (0.15 * ratio);
        if (score > bestTitleSimilarity) {
          bestTitleSimilarity = score;
          bestMatchedAlias = rawAlias;
        }
      }

      // Character-level Damerau-Levenshtein
      final charSim = FuzzyStringMatcher.calculateSimilarity(cleanAlias, cleanCandidate);
      if (charSim > bestTitleSimilarity) {
        bestTitleSimilarity = charSim;
        bestMatchedAlias = rawAlias;
      }

      // Token-level fuzzy overlap on content words (ignoring syntactic stop-words)
      const stopWords = {
        'a', 'an', 'the', 'of', 'in', 'on', 'at', 'to', 'for', 'with', 'by', 'from',
        'and', 'or', 'is', 'it', 'its', 'de', 'la', 'el', 'le', 'les', 'des', 'en',
        'un', 'une', 'من', 'في', 'على', 'عن', 'مع', 'إلى', 'الى',
      };
      final aliasContentTokens = cleanAlias
          .split(RegExp(r'[\s._\-]+'))
          .where((t) => t.isNotEmpty && !stopWords.contains(t))
          .join(' ');
      final candContentTokens = cleanCandidate
          .split(RegExp(r'[\s._\-]+'))
          .where((t) => t.isNotEmpty && !stopWords.contains(t))
          .join(' ');

      if (aliasContentTokens.isNotEmpty && candContentTokens.isNotEmpty) {
        final tokenSim = FuzzyStringMatcher.calculateTokenSimilarity(aliasContentTokens, candContentTokens);
        if (tokenSim > bestTitleSimilarity) {
          bestTitleSimilarity = tokenSim;
          bestMatchedAlias = rawAlias;
        }
      } else {
        final tokenSim = FuzzyStringMatcher.calculateTokenSimilarity(cleanAlias, cleanCandidate);
        if (tokenSim > bestTitleSimilarity) {
          bestTitleSimilarity = tokenSim;
          bestMatchedAlias = rawAlias;
        }
      }
    }

    // If best title similarity is poor, reject immediately
    if (bestTitleSimilarity < 0.55) {
      return MediaVerificationResult(
        score: bestTitleSimilarity,
        isAccepted: false,
        rejectionReason: 'Low title similarity ($bestTitleSimilarity < 0.55)',
      );
    }

    // 3. Adaptive Release Year Scoring (Continuous, not binary cliff)
    double yearConfidence = 1.0;
    final candidateYear = extractYear(combinedContext);

    if (releaseYear != null && releaseYear > 1900 && candidateYear != null) {
      final yearDiff = (candidateYear - releaseYear).abs();
      final isShortTitle = (bestMatchedAlias?.length ?? 10) <= 4;

      if (yearDiff == 0) {
        yearConfidence = 1.0;
      } else if (yearDiff == 1) {
        yearConfidence = 0.95; // Late December release spillover
      } else if (yearDiff <= 3 && !isShortTitle && bestTitleSimilarity >= 0.85) {
        // 2-3 years diff allowed for strong title matches (film festival to VOD streaming delays)
        yearConfidence = 0.85;
      } else {
        // Hard rejection: protects against old remakes (e.g. 1989 vs 2024)
        return MediaVerificationResult(
          score: 0.0,
          isAccepted: false,
          matchedAlias: bestMatchedAlias,
          titleSimilarity: bestTitleSimilarity,
          yearConfidence: 0.0,
          rejectionReason: 'Release year mismatch ($candidateYear vs $releaseYear)',
        );
      }
    }

    // 4. Duration & Media Metric Validation
    final isMultiPartCandidate = isMultiPart ||
        RegExp(r'\b(part[\s._\-]*[12]|cd[\s._\-]*[12]|disc[\s._\-]*[12])\b', caseSensitive: false)
            .hasMatch(combinedContext);

    final durationConfidence = calculateDurationConfidence(
      candidateDuration: candidateDuration,
      expectedRuntimeMinutes: expectedRuntimeMinutes,
      isShortFilm: isShortFilm,
      isTv: isTv,
      isMultiPart: isMultiPartCandidate,
    );

    if (durationConfidence == 0.0) {
      final durMins = candidateDuration is num ? (candidateDuration / 60).round() : 0;
      return MediaVerificationResult(
        score: 0.0,
        isAccepted: false,
        matchedAlias: bestMatchedAlias,
        titleSimilarity: bestTitleSimilarity,
        yearConfidence: yearConfidence,
        durationConfidence: 0.0,
        rejectionReason: 'Duration mismatch/deficit ($durMins mins is incompatible with feature film)',
      );
    }

    // 5. Language Tag & Dubbed Evaluation
    final isMismatchedLang = hasMismatchedLanguageMarker(
      candidateTitle: candidateTitle,
      combinedContext: combinedContext,
      validAliases: validAliases,
      originalLanguage: originalLanguage,
    );

    // If preferSubbed is strictly requested and stream is dubbed/mismatched, reject
    if (preferSubbed && isMismatchedLang) {
      return MediaVerificationResult(
        score: 0.0,
        isAccepted: false,
        matchedAlias: bestMatchedAlias,
        titleSimilarity: bestTitleSimilarity,
        yearConfidence: yearConfidence,
        durationConfidence: durationConfidence,
        rejectionReason: 'Candidate contains mismatched dubbed audio marker while subbed was requested',
      );
    }

    // 6. Combined Weighted Score with Dubbed/Language Penalty
    final rawScore = (bestTitleSimilarity * 0.60) + (yearConfidence * 0.25) + (durationConfidence * 0.15);
    final languagePenalty = isMismatchedLang ? 0.35 : 0.0;
    final finalScore = math.max(0.0, rawScore - languagePenalty);
    final isAccepted = finalScore >= acceptanceThreshold;

    return MediaVerificationResult(
      score: finalScore,
      isAccepted: isAccepted,
      matchedAlias: bestMatchedAlias,
      titleSimilarity: bestTitleSimilarity,
      yearConfidence: yearConfidence,
      durationConfidence: durationConfidence,
      rejectionReason: isAccepted ? '' : 'Score $finalScore below threshold $acceptanceThreshold',
    );
  }
}
