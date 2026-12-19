import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../models/parsed_stream_item.dart';

/// M3UParser offloads massive playlist parsing (50,000+ lines) to a background Dart Isolate.
class M3UParser {
  M3UParser._();

  /// Parses raw M3U playlist text off-thread inside a background Isolate.
  static Future<List<ParsedStreamItem>> parse(String m3uContent) async {
    if (m3uContent.trim().isEmpty) return [];
    return compute(_m3uWorker, m3uContent);
  }

  /// Worker function executed in the background isolate.
  static List<ParsedStreamItem> _m3uWorker(String content) {
    final List<ParsedStreamItem> items = [];
    final lines = const LineSplitter().convert(content);
    final Set<String> usedIds = <String>{};

    String? currentTitle;
    String? currentLogo;
    String currentCategory = 'General';
    String? currentId;

    final tvgIdRegex = RegExp(r'tvg-id="([^"]*)"', caseSensitive: false);
    final tvgNameRegex = RegExp(r'tvg-name="([^"]*)"', caseSensitive: false);
    final tvgLogoRegex = RegExp(r'tvg-logo="([^"]*)"', caseSensitive: false);
    final groupTitleRegex = RegExp(r'group-title="([^"]*)"', caseSensitive: false);

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        // Extract metadata tags
        final rawId = tvgIdRegex.firstMatch(line)?.group(1)?.trim();
        final rawName = tvgNameRegex.firstMatch(line)?.group(1)?.trim();
        final rawLogo = tvgLogoRegex.firstMatch(line)?.group(1)?.trim();
        final rawGroup = groupTitleRegex.firstMatch(line)?.group(1)?.trim();

        currentId = (rawId != null && rawId.isNotEmpty)
            ? rawId
            : ((rawName != null && rawName.isNotEmpty) ? rawName : null);
        currentLogo = (rawLogo != null && rawLogo.isNotEmpty) ? rawLogo : null;
        currentCategory = (rawGroup != null && rawGroup.isNotEmpty) ? rawGroup : 'General';

        // Extract title after the first comma outside quoted attributes
        final commaIndex = _findTitleCommaIndex(line);
        if (commaIndex != -1 && commaIndex < line.length - 1) {
          currentTitle = line.substring(commaIndex + 1).trim();
        } else {
          currentTitle = (rawName != null && rawName.isNotEmpty)
              ? rawName
              : (currentId ?? 'Untitled Channel');
        }
      } else if (line.startsWith('#EXTGRP:')) {
        final grp = line.substring(8).trim();
        if (grp.isNotEmpty) {
          currentCategory = grp;
        }
      } else if (!line.startsWith('#')) {
        // This is a stream URL line
        if (line.startsWith('http://') ||
            line.startsWith('https://') ||
            line.startsWith('rtmp://') ||
            line.startsWith('rtsp://')) {
          final streamUrl = line;
          final title = currentTitle ?? 'Channel ${items.length + 1}';

          String id = (currentId != null && currentId.isNotEmpty)
              ? currentId
              : 'stream_${items.length + 1}';
          if (usedIds.contains(id)) {
            final urlHash = md5.convert(utf8.encode(streamUrl)).toString().substring(0, 8);
            var candidate = '${id}_$urlHash';
            var suffix = 2;
            while (usedIds.contains(candidate)) {
              candidate = '${id}_${urlHash}_$suffix';
              suffix++;
            }
            id = candidate;
          }
          usedIds.add(id);

          final type = _detectStreamType(streamUrl, currentCategory);

          items.add(
            ParsedStreamItem(
              id: id,
              title: title,
              streamUrl: streamUrl,
              logoUrl: currentLogo,
              categoryName: currentCategory.isNotEmpty ? currentCategory : 'General',
              type: type,
            ),
          );

          // Reset temporary state for next item
          currentTitle = null;
          currentLogo = null;
          currentCategory = 'General';
          currentId = null;
        }
      }
    }

    return items;
  }

  /// Finds the title delimiter comma outside double-quoted `#EXTINF:` attributes.
  static int _findTitleCommaIndex(String line) {
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (ch == ',' && !inQuotes) {
        return i;
      }
    }
    return inQuotes ? line.lastIndexOf(',') : -1;
  }

  /// Categorizes stream type based on URL extension and group title keywords.
  static StreamType _detectStreamType(String url, String category) {
    final lowerUrl = url.toLowerCase();
    final lowerCategory = category.toLowerCase();

    if (lowerCategory.contains('series') || lowerCategory.contains('show') || lowerCategory.contains('season')) {
      return StreamType.series;
    }

    if (lowerCategory.contains('movie') ||
        lowerCategory.contains('vod') ||
        lowerCategory.contains('cinema') ||
        lowerCategory.contains('film')) {
      return StreamType.movie;
    }

    if (lowerUrl.endsWith('.mp4') || lowerUrl.endsWith('.mkv') || lowerUrl.endsWith('.avi')) {
      return StreamType.movie;
    }

    return StreamType.live;
  }
}
