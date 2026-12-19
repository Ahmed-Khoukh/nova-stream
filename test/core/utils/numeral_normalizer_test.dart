import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/utils/numeral_normalizer.dart';

void main() {
  group('NumeralNormalizer', () {
    test('parses standard Roman numerals into integers', () {
      expect(NumeralNormalizer.parseRoman('I'), 1);
      expect(NumeralNormalizer.parseRoman('II'), 2);
      expect(NumeralNormalizer.parseRoman('III'), 3);
      expect(NumeralNormalizer.parseRoman('IV'), 4);
      expect(NumeralNormalizer.parseRoman('V'), 5);
      expect(NumeralNormalizer.parseRoman('IX'), 9);
      expect(NumeralNormalizer.parseRoman('X'), 10);
      expect(NumeralNormalizer.parseRoman('XIV'), 14);
      expect(NumeralNormalizer.parseRoman('XXIV'), 24);
      expect(NumeralNormalizer.parseRoman('INVALID'), isNull);
      expect(NumeralNormalizer.parseRoman(''), isNull);
    });

    test('canonicalizes Roman numerals in media sequel titles', () {
      expect(
        NumeralNormalizer.canonicalize('A Quiet Place Part II'),
        'A Quiet Place Part 2',
      );
      expect(
        NumeralNormalizer.canonicalize('Rocky IV'),
        'Rocky 4',
      );
      expect(
        NumeralNormalizer.canonicalize('Fast X'),
        'Fast 10',
      );
      expect(
        NumeralNormalizer.canonicalize('John Wick Chapter IV'),
        'John Wick Chapter 4',
      );
      expect(
        NumeralNormalizer.canonicalize('Saw VII'),
        'Saw 7',
      );
    });

    test('preserves standalone English pronoun "I"', () {
      expect(
        NumeralNormalizer.canonicalize('I Am Legend'),
        'I Am Legend',
      );
      expect(
        NumeralNormalizer.canonicalize('I, Robot'),
        'I, Robot',
      );
    });

    test('canonicalizes "Part I" and "Chapter I" explicitly', () {
      expect(
        NumeralNormalizer.canonicalize('Dune Part I'),
        'Dune Part 1',
      );
      expect(
        NumeralNormalizer.canonicalize('John Wick Chapter I'),
        'John Wick Chapter 1',
      );
    });
  });
}
