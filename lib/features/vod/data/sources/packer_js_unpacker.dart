/// Pure Dart unpacker for Dean Edwards' JavaScript Packer (eval(function(p,a,c,k,e,d)...))
/// Commonly used by streaming cyberlockers (Vidmoly, Streamwish, Filelions) to obfuscate video URLs.
class PackerJsUnpacker {
  static final RegExp _packerPattern = RegExp(
    r'''eval\(function\(p,a,c,k,e,[rd]\)\{.*?\}\s*\(\s*(['\"])((?:\\.|[^\\])*?)\1\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(['\"])((?:\\.|[^\\])*?)\5\.split\('\|'\)''',
    dotAll: true,
  );

  /// Checks if a JavaScript or HTML snippet contains packed code.
  static bool isPacked(String js) => _packerPattern.hasMatch(js);

  /// Unpacks obfuscated JavaScript back into human/regex-readable source code.
  static String unpack(String js) {
    final match = _packerPattern.firstMatch(js);
    if (match == null) return js;

    final p = (match.group(2) ?? '').replaceAll(r"\'", "'").replaceAll(r'\"', '"');
    final a = int.tryParse(match.group(3) ?? '62') ?? 62;
    final c = int.tryParse(match.group(4) ?? '0') ?? 0;
    final k = (match.group(6) ?? '').split('|');

    if (k.isEmpty || c == 0) return p;

    final wordPattern = RegExp(r'\b\w+\b');
    return p.replaceAllMapped(wordPattern, (m) {
      final token = m.group(0)!;
      final index = _baseNToInt(token, a);
      if (index >= 0 && index < k.length && k[index].isNotEmpty) {
        return k[index];
      }
      return token;
    });
  }

  /// Extracts direct .m3u8 or .mp4 video URL from raw or packed script text.
  static String? extractMediaUrl(String content) {
    final unpacked = isPacked(content) ? unpack(content) : content;

    // 1. Check for standard 'file: "https://..."'
    final fileMatch = RegExp(r'''(?:file|source|src)\s*:\s*["'](https?://[^"']+\.(?:m3u8|mp4)[^"']*)["']''', caseSensitive: false)
        .firstMatch(unpacked);
    if (fileMatch != null) {
      return fileMatch.group(1);
    }

    // 2. Check for raw https m3u8 URL in the text
    final directMatch = RegExp(r'''https?://[^\s"'<>]+\.(?:m3u8|mp4)[^\s"'<>]*''', caseSensitive: false)
        .firstMatch(unpacked);
    if (directMatch != null) {
      return directMatch.group(0);
    }

    return null;
  }

  static int _baseNToInt(String str, int base) {
    const chars = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
    var result = 0;
    for (var i = 0; i < str.length; i++) {
      final ch = str[i];
      final val = chars.indexOf(ch);
      if (val == -1 || val >= base) return -1;
      result = result * base + val;
    }
    return result;
  }
}
