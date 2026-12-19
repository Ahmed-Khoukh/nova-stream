import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/utils/arabic_text_matcher.dart';

void main() {
  group('ArabicTextMatcher Tests', () {
    test('Normalizes diacritics, Alef forms, Taa Marbuta, and Yaa', () {
      // Diacritics
      expect(ArabicTextMatcher.normalize('فِيلْمٌ'), equals(''));
      expect(ArabicTextMatcher.normalize('وَلَدُ رِزْقٍ'), equals('ولد رزق'));

      // Alef variations: أ, إ, آ, ٱ -> ا
      expect(ArabicTextMatcher.normalize('أحمد'), equals('احمد'));
      expect(ArabicTextMatcher.normalize('إبراهيم'), equals('ابراهيم'));
      expect(ArabicTextMatcher.normalize('آدم'), equals('ادم'));

      // Taa Marbuta: ة -> ه
      expect(ArabicTextMatcher.normalize('مدرسة'), equals('مدرسه'));

      // Yaa / Alef Maqsura: ى -> ي
      expect(ArabicTextMatcher.normalize('على'), equals('علي'));
    });

    test('Strips noise qualifiers like فيلم, مسلسل, مترجم, بجودة عالية, 1080p', () {
      const rawTitle = 'مشاهدة فيلم ولاد رزق 3 مترجم بجودة عالية 1080p FHD (2024)';
      final normalized = ArabicTextMatcher.normalize(rawTitle);

      expect(normalized, equals('ولاد رزق 3'));
    });

    test('Strips definite article الـ from long words', () {
      expect(ArabicTextMatcher.normalize('الكبير'), equals('كبير'));
      expect(ArabicTextMatcher.normalize('الاختيار'), equals('اختيار'));
      // Short words preserved
      expect(ArabicTextMatcher.normalize('الى'), equals('الي'));
    });

    test('Calculates token overlap similarity accurately', () {
      final score1 = ArabicTextMatcher.calculateSimilarity(
        'ولاد رزق',
        'مشاهدة فيلم ولاد رزق 3 اون لاين',
      );
      expect(score1, equals(1.0)); // Both 'ولاد' and 'رزق' are found

      final score2 = ArabicTextMatcher.calculateSimilarity(
        'الحشاشين',
        'مسلسل الحشاشين الحلقة 1',
      );
      expect(score2, equals(1.0)); // 'حشاشين' matches 'حشاشين'

      final score3 = ArabicTextMatcher.calculateSimilarity(
        'Breaking Bad',
        'فيلم الحريفة',
      );
      expect(score3, equals(0.0));
    });

    test('isMatch validates true media cards and rejects unrelated noise', () {
      expect(
        ArabicTextMatcher.isMatch('ولاد رزق', 'فيلم ولاد رزق 3 HD'),
        isTrue,
      );

      expect(
        ArabicTextMatcher.isMatch('الحشاشين', 'مسلسلات رمضان 2024'),
        isFalse,
      );

      expect(
        ArabicTextMatcher.isMatch('جعفر العمدة', 'مشاهدة مسلسل جعفر العمدة الحلقة 15'),
        isTrue,
      );
    });

    test('isMatch enforces episode digit boundary for TV series', () {
      // Should match correct episode
      expect(
        ArabicTextMatcher.isMatch(
          'زهور الدم',
          'مسلسل زهور الدم الحلقة 5 مترجمة',
          isTv: true,
          episode: 5,
        ),
        isTrue,
      );

      // Should REJECT wrong episode (e.g. searching for ep 5 but candidate is ep 55 or ep 15)
      expect(
        ArabicTextMatcher.isMatch(
          'زهور الدم',
          'مسلسل زهور الدم الحلقة 55 مترجمة',
          isTv: true,
          episode: 5,
        ),
        isFalse,
      );

      expect(
        ArabicTextMatcher.isMatch(
          'زهور الدم',
          'مسلسل زهور الدم الحلقة 15 مترجمة',
          isTv: true,
          episode: 5,
        ),
        isFalse,
      );
    });

    test('scoreCandidate ranks true exact title and year higher than partial title with extra words', () {
      // Query: Egyptian comedy "إكس لارج" (2011) starring Ahmed Helmy
      const query = 'إكس لارج';
      const releaseYear = 2011;

      // Candidate 1: Genuine 2011 movie "إكس لارج"
      final exactScore = ArabicTextMatcher.scoreCandidate(
        query: query,
        candidateTitle: 'إكس لارج',
        fullContext: 'مشاهدة فيلم إكس لارج 2011 720p',
        releaseYear: releaseYear,
      );

      // Candidate 2: Different movie with extra word and year 2020: "نحس إكس لارج"
      final spuriousScore = ArabicTextMatcher.scoreCandidate(
        query: query,
        candidateTitle: 'نحس إكس لارج',
        fullContext: 'مشاهدة فيلم نحس إكس لارج 2020 720p',
        releaseYear: releaseYear,
      );

      // The exact movie with matching year must score significantly higher
      expect(exactScore, greaterThan(2.0));
      expect(spuriousScore, lessThan(0.5));
      expect(exactScore, greaterThan(spuriousScore * 3));
    });

    test('MediaTitleMatcher disambiguates Western movies with identical titles across eras', () {
      // Query: 2026 thriller "Collision Course"
      const query = 'Collision Course';
      const targetYear = 2026;

      // Candidate 1: The 1989 comedy "Collision Course"
      final oldMovieScore = MediaTitleMatcher.scoreCandidate(
        query: query,
        candidateTitle: 'Collision Course',
        fullContext: '1989-04-27 Action Comedy Crime',
        releaseYear: targetYear,
      );

      // Candidate 2: The genuine 2026 movie "Collision Course"
      final newReleaseScore = MediaTitleMatcher.scoreCandidate(
        query: query,
        candidateTitle: 'Collision Course',
        fullContext: '2026-10-30 Crime Thriller',
        releaseYear: targetYear,
      );

      expect(newReleaseScore, greaterThan(2.0));
      expect(oldMovieScore, equals(0.0)); // Hard rejection for year conflict (> 1 year difference)
      expect(newReleaseScore, greaterThan(oldMovieScore));
    });

    test('MediaTitleMatcher strictly rejects African movie false match for A Story of Derry', () {
      // Query: "A Story of Derry" (2026)
      // Candidate: "A BAG OF TROUBLE" (2026 Nollywood African comedy)
      final score = MediaTitleMatcher.scoreCandidate(
        query: 'A Story of Derry',
        candidateTitle: 'A BAG OF TROUBLE',
        fullContext: '2026-10-01 Nollywood Comedy',
        releaseYear: 2026,
      );

      expect(score, equals(0.0)); // Must be zero: core words 'story' and 'derry' are missing!
    });

    test('MediaTitleMatcher strictly rejects wrestling and combat sports shows', () {
      // Query: "Collision Course" (2026 movie)
      // Candidate: "MPW: Collision Course (Full Show)" (2026 fight event)
      final score = MediaTitleMatcher.scoreCandidate(
        query: 'Collision Course',
        candidateTitle: 'MPW: Collision Course (Full Show)',
        fullContext: '2026-03-09 Monster Pro Wrestling',
        releaseYear: 2026,
      );

      expect(score, equals(0.0)); // Must be zero: rejected by sports/fight blacklist!
    });

    test('MediaTitleMatcher validates multilingual titles (Turkish, Anime, Korean, Arabic)', () {
      // 1. Turkish: "Kuruluş: Osman"
      final turkishMatch = MediaTitleMatcher.scoreCandidate(
        query: 'المؤسس عثمان',
        candidateTitle: 'مسلسل المؤسس عثمان الموسم 6 الحلقة 15',
        fullContext: '2024 Turkish Drama',
        releaseYear: 2024,
        isTv: true,
        episode: 15,
      );
      expect(turkishMatch, greaterThan(1.5));

      // 2. Anime: "Demon Slayer" / "Kimetsu no Yaiba"
      final animeMatch = MediaTitleMatcher.scoreCandidate(
        query: 'Kimetsu no Yaiba',
        candidateTitle: 'Kimetsu no Yaiba: Hashira Geiko-hen',
        fullContext: '2024 Anime Episode 8',
        releaseYear: 2024,
        isTv: true,
        episode: 8,
      );
      expect(animeMatch, greaterThan(1.0));

      // 3. Korean: "Queen of Tears"
      final koreanMatch = MediaTitleMatcher.scoreCandidate(
        query: 'Queen of Tears',
        candidateTitle: 'Queen of Tears Episode 16',
        fullContext: '2024 K-Drama tvN',
        releaseYear: 2024,
        isTv: true,
        episode: 16,
      );
      expect(koreanMatch, greaterThan(1.0));

      // 4. Arabic: "ولاد رزق 3" with subtitle "القاضية"
      final arabicMatch = MediaTitleMatcher.scoreCandidate(
        query: 'ولاد رزق 3',
        candidateTitle: 'فيلم ولاد رزق 3 القاضية 2024',
        fullContext: '2024 اكشن مصري',
        releaseYear: 2024,
      );
      expect(arabicMatch, greaterThan(1.2));
    });

    test('MediaTitleMatcher rejects fuzzy irrelevant matches below threshold', () {
      // Query: "A Story of Derry"
      // Candidate: "A Greyhound of a Girl" (unrelated animation movie)
      final score = MediaTitleMatcher.scoreCandidate(
        query: 'A Story of Derry',
        candidateTitle: 'A Greyhound of a Girl',
        fullContext: '2023-11-23 Animation Drama Family',
        releaseYear: 2026,
      );

      expect(score, equals(0.0));
      expect(score, lessThan(0.60)); // Must be rejected by HollywoodDirectResolver threshold
    });

    test('MediaTitleMatcher normalizes English noise words and prefers correct year', () {
      // Query: "The Birthday Gift" (2026)
      // Candidate 1: "Birthday Gift" (2023, Indian film)
      final score2023 = MediaTitleMatcher.scoreCandidate(
        query: 'The Birthday Gift',
        candidateTitle: 'Birthday Gift',
        fullContext: '2023-01-01 Erotic Romance',
        releaseYear: 2026,
      );

      // Candidate 2: "The Birthday Gift" (2026, target release)
      final score2026 = MediaTitleMatcher.scoreCandidate(
        query: 'The Birthday Gift',
        candidateTitle: 'The Birthday Gift',
        fullContext: '2026-04-14 Short Drama',
        releaseYear: 2026,
      );

      expect(score2026, greaterThan(2.0));
      expect(score2026, greaterThan(score2023));
    });

    test('Anti-dubbed gate rejects dubbed candidates when preferSubbed is true', () {
      // Query: Turkish drama "طائر الرفراف"
      // Candidate 1: Dubbed version "مسلسل طائر الرفراف الحلقة 1 مدبلجة"
      final dubbedScore = ArabicTextMatcher.scoreCandidate(
        query: 'طائر الرفراف',
        candidateTitle: 'مسلسل طائر الرفراف الحلقة 1 مدبلجة',
        isTv: true,
        episode: 1,
        preferSubbed: true,
      );

      // Candidate 2: Subbed version "مسلسل طائر الرفراف الحلقة 1 مترجمة"
      final subbedScore = ArabicTextMatcher.scoreCandidate(
        query: 'طائر الرفراف',
        candidateTitle: 'مسلسل طائر الرفراف الحلقة 1 مترجمة',
        isTv: true,
        episode: 1,
        preferSubbed: true,
      );

      expect(dubbedScore, equals(0.0)); // Strictly rejected
      expect(subbedScore, greaterThan(1.5)); // Subbed bonus applied
    });

    test('Dubbed candidate is permitted when query explicitly searches for dubbed', () {
      final score = ArabicTextMatcher.scoreCandidate(
        query: 'طائر الرفراف مدبلج',
        candidateTitle: 'مسلسل طائر الرفراف الحلقة 1 مدبلج',
        isTv: true,
        episode: 1,
        preferSubbed: true,
      );

      expect(score, greaterThan(1.0));
    });

    test('Detects attached المدبلج/المدبلجة and percent-encoded dubbed slugs', () {
      expect(
        ArabicTextMatcher.scoreCandidate(
          query: 'طائر الرفراف',
          candidateTitle: 'مسلسل طائر الرفراف الحلقة 1 المدبلجة',
          isTv: true,
          episode: 1,
          preferSubbed: true,
        ),
        equals(0.0),
      );
      expect(
        ArabicTextMatcher.scoreCandidate(
          query: 'زهور الدم',
          candidateTitle: 'زهور-الدم',
          fullContext: 'https://qesset.net/series/%D8%B2%D9%87%D9%88%D8%B1-%D8%A7%D9%84%D8%AF%D9%85-%D9%85%D8%AF%D8%A8%D9%84%D8%AC/',
          preferSubbed: true,
        ),
        equals(0.0),
      );
      expect(ArabicTextMatcher.containsDubbedMarker('المدبلج'), isTrue);
      expect(ArabicTextMatcher.containsDubbedMarker('%D9%85%D8%AF%D8%A8%D9%84%D8%AC'), isTrue);
    });
  });
}
