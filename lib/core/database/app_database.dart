import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../models/parsed_stream_item.dart';

part 'app_database.g.dart';

/// Table storing channels, movies, and series episodes locally.
class StreamEntries extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get streamUrl => text()();
  TextColumn get logoUrl => text().nullable()();
  TextColumn get categoryName => text().withDefault(const Constant('General'))();
  TextColumn get streamType => text()(); // 'live', 'movie', 'series'
  RealColumn get rating => real().nullable()();
  IntColumn get releaseYear => integer().nullable()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  IntColumn get lastPositionSeconds => integer().withDefault(const Constant(0))();
  IntColumn get durationSeconds => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [StreamEntries])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? _openConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
        },
        onUpgrade: (m, from, to) async {
          await _createIndexes();
        },
      );

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stream_cat_type ON stream_entries (category_name, stream_type);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stream_type ON stream_entries (stream_type);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stream_fav ON stream_entries (is_favorite);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stream_continue ON stream_entries (last_position_seconds, stream_type, updated_at);',
    );
  }

  // --- Stream Queries ---

  /// Retrieves the first stream matching [type] using idx_stream_type.
  Future<StreamEntry?> getFirstStream(StreamType type) {
    return (select(streamEntries)
          ..where((tbl) => tbl.streamType.equals(type.name))
          ..limit(1))
        .getSingleOrNull();
  }

  static const CustomExpression<bool> _notTmdbExpr = CustomExpression<bool>("id NOT GLOB 'tmdb_*'");

  /// Retrieves streams by category and type.
  Future<List<StreamEntry>> getStreamsByCategory(String category, StreamType type) {
    // shortcut: 1000-row safety cap per category to prevent OOM on 2GB TV boxes; replace with paged LiveTvCubit if categories exceed 1000 channels.
    return (select(streamEntries)
          ..where((tbl) => tbl.categoryName.equals(category) & tbl.streamType.equals(type.name) & _notTmdbExpr)
          ..orderBy([(tbl) => OrderingTerm(expression: tbl.title)])
          ..limit(1000))
        .get();
  }

  /// Retrieves a single ordered page of streams for [type] and optional [category].
  Future<List<StreamEntry>> getStreamsPage({
    required StreamType type,
    String? category,
    int limit = 100,
    int offset = 0,
  }) {
    return (select(streamEntries)
          ..where((tbl) {
            final byType = tbl.streamType.equals(type.name) & _notTmdbExpr;
            return (category != null && category.isNotEmpty)
                ? byType & tbl.categoryName.equals(category)
                : byType;
          })
          ..orderBy([(tbl) => OrderingTerm(expression: tbl.title)])
          ..limit(limit, offset: offset))
        .get();
  }

  /// Retrieves all categories for a given stream type.
  Future<List<String>> getCategoryNames(StreamType type) async {
    final query = selectOnly(streamEntries, distinct: true)
      ..addColumns([streamEntries.categoryName])
      ..where(streamEntries.streamType.equals(type.name) & _notTmdbExpr)
      ..orderBy([OrderingTerm(expression: streamEntries.categoryName)]);

    final rows = await query.get();
    return rows.map((row) => row.read(streamEntries.categoryName)!).toList();
  }

  /// Instant substring search across titles and categories.
  Future<List<StreamEntry>> searchStreams(String keyword, {StreamType? type}) {
    final cleanKeyword = '%${keyword.trim().toLowerCase()}%';
    return (select(streamEntries)
          ..where((tbl) {
            final matchesQuery = (tbl.title.lower().like(cleanKeyword) | tbl.categoryName.lower().like(cleanKeyword)) &
                _notTmdbExpr;
            if (type != null) {
              return matchesQuery & tbl.streamType.equals(type.name);
            }
            return matchesQuery;
          })
          ..limit(100))
        .get();
  }

  /// Retrieves user favorites.
  Future<List<StreamEntry>> getFavorites({StreamType? type}) {
    return (select(streamEntries)
          ..where((tbl) {
            final isFav = tbl.isFavorite.equals(true);
            if (type != null) {
              return isFav & tbl.streamType.equals(type.name);
            }
            return isFav;
          })
          ..orderBy([(tbl) => OrderingTerm(expression: tbl.title)]))
        .get();
  }

  /// Toggles favorite state for a channel or movie.
  Future<void> setFavorite(String id, bool favorite) {
    return (update(streamEntries)..where((tbl) => tbl.id.equals(id))).write(
      StreamEntriesCompanion(isFavorite: Value(favorite)),
    );
  }

  static bool _isCompletedProgress(int positionSeconds, int durationSeconds) {
    if (durationSeconds <= 0) return false;
    return positionSeconds >= (durationSeconds * 0.92).round() ||
        (durationSeconds > 240 && durationSeconds - positionSeconds <= 120);
  }

  /// Inserts or updates watch progress for both local playlist items and dynamic TMDB streams.
  Future<void> upsertPlaybackPosition({
    required String id,
    required String title,
    required String streamUrl,
    String? logoUrl,
    String categoryName = 'General',
    String streamType = 'cinema',
    required int positionSeconds,
    required int durationSeconds,
    DateTime? updatedAt,
  }) {
    final now = updatedAt ?? DateTime.now();
    final effectivePosition =
        _isCompletedProgress(positionSeconds, durationSeconds) ? 0 : positionSeconds;
    return into(streamEntries).insert(
      StreamEntriesCompanion.insert(
        id: id,
        title: title,
        streamUrl: streamUrl,
        logoUrl: Value(logoUrl),
        categoryName: Value(categoryName),
        streamType: streamType,
        lastPositionSeconds: Value(effectivePosition),
        durationSeconds: Value(durationSeconds),
        updatedAt: Value(now),
      ),
      onConflict: DoUpdate(
        (old) => StreamEntriesCompanion(
          title: Value(title),
          streamUrl: Value(streamUrl),
          logoUrl: (logoUrl != null && logoUrl.isNotEmpty)
              ? Value(logoUrl)
              : const Value.absent(),
          categoryName: Value(categoryName),
          lastPositionSeconds: Value(effectivePosition),
          durationSeconds: Value(durationSeconds),
          updatedAt: Value(now),
        ),
        target: [streamEntries.id],
      ),
    );
  }

  /// Returns saved resume position in seconds for [id], or 0 if none exists.
  Future<int> getPlaybackPosition(String id) async {
    final row = await (select(streamEntries)..where((tbl) => tbl.id.equals(id))).getSingleOrNull();
    return row?.lastPositionSeconds ?? 0;
  }

  /// Clears saved Continue Watching timestamp for [id] (or all episodes of a TMDB/Xtream series).
  Future<void> clearPlaybackPosition(String id) {
    final tvMatch = _tmdbEpisodeIdRegex.firstMatch(id);
    final xtMatch = (tvMatch == null && id.contains('_ep_')) ? _xtreamSeriesKeyRegex.firstMatch(id) : null;
    return (update(streamEntries)
          ..where((tbl) => tvMatch != null
              ? tbl.id.like('tmdb_${tvMatch.group(1)}_s%')
              : (xtMatch != null ? tbl.id.like('${xtMatch.group(1)}_%') : tbl.id.equals(id))))
        .write(const StreamEntriesCompanion(lastPositionSeconds: Value(0)));
  }

  /// Deletes playlist/Xtream catalog rows while preserving dynamic TMDB Continue Watching entries.
  Future<void> clearPlaylistCatalog() {
    return (delete(streamEntries)..where((tbl) => _notTmdbExpr)).go();
  }

  /// Atomically replaces catalog streams while preserving favorites, resume positions,
  /// and dynamic TMDB Continue Watching entries.
  Future<void> replaceCatalogPreservingUserState(List<ParsedStreamItem> items) async {
    await transaction(() async {
      final preservedRows = await (select(streamEntries)
            ..where(
              (tbl) => tbl.isFavorite.equals(true) | tbl.lastPositionSeconds.isBiggerThanValue(0),
            ))
          .get();
      final userStateById = {for (final row in preservedRows) row.id: row};

      String? xtreamPrefix;
      for (final item in items) {
        final match = _xtreamPrefixRegex.firstMatch(item.id);
        if (match != null) {
          xtreamPrefix = match.group(1);
          break;
        }
      }

      final deleteFilter = xtreamPrefix != null
          ? "id NOT GLOB 'tmdb_*' AND NOT (id GLOB 'xt_${xtreamPrefix}_series_*_ep_*' AND last_position_seconds > 0)"
          : "id NOT GLOB 'tmdb_*'";
      await (delete(streamEntries)..where((tbl) => CustomExpression<bool>(deleteFilter))).go();

      const chunkSize = 500;
      for (int i = 0; i < items.length; i += chunkSize) {
        final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
        final chunk = items.sublist(i, end);

        await batch((b) {
          for (final item in chunk) {
            final saved = userStateById[item.id];
            b.insert(
              streamEntries,
              StreamEntriesCompanion.insert(
                id: item.id,
                title: item.title,
                streamUrl: item.streamUrl,
                logoUrl: Value(item.logoUrl),
                categoryName: Value(item.categoryName),
                streamType: item.type.name,
                rating: Value(item.rating),
                releaseYear: Value(item.releaseYear),
                isFavorite: Value(saved?.isFavorite ?? false),
                lastPositionSeconds: Value(saved?.lastPositionSeconds ?? 0),
                durationSeconds: Value(saved?.durationSeconds ?? 0),
                updatedAt: Value(saved?.updatedAt ?? DateTime.now()),
              ),
              mode: InsertMode.insertOrReplace,
            );
          }
        });
      }
    });
  }

  static final RegExp _tmdbEpisodeIdRegex = RegExp(r'^tmdb_(\d+)_s\d+_e\d+$');
  static final RegExp _xtreamPrefixRegex = RegExp(r'^xt_([a-f0-9]+)_');
  static final RegExp _xtreamSeriesKeyRegex = RegExp(r'^(xt_[^_]+_series_[^_]+)_');

  List<StreamEntry> _filterContinueWatching(List<StreamEntry> rows) {
    final seenShowKeys = <String>{};
    final out = <StreamEntry>[];
    for (final row in rows) {
      if (_isCompletedProgress(row.lastPositionSeconds, row.durationSeconds)) continue;
      final tvMatch = _tmdbEpisodeIdRegex.firstMatch(row.id);
      final xtMatch = (tvMatch == null && row.id.contains('_ep_'))
          ? _xtreamSeriesKeyRegex.firstMatch(row.id)
          : null;
      final dedupKey = tvMatch != null
          ? 'tmdb_${tvMatch.group(1)}'
          : (xtMatch != null ? xtMatch.group(1)! : row.id);
      if (!seenShowKeys.add(dedupKey)) continue;
      out.add(row);
      if (out.length >= 20) break;
    }
    return out;
  }

  SimpleSelectStatement<$StreamEntriesTable, StreamEntry> _continueWatchingQuery() {
    return select(streamEntries)
      ..where((tbl) => tbl.lastPositionSeconds.isBiggerThanValue(10) & tbl.streamType.isNotValue('live'))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.updatedAt)])
      ..limit(60);
  }

  /// Retrieves recently watched VOD items with saved timestamps (deduplicated per TMDB series).
  Future<List<StreamEntry>> getContinueWatching() async {
    final rows = await _continueWatchingQuery().get();
    return _filterContinueWatching(rows);
  }

  /// Reactive stream of Continue Watching VOD items, updated on every playback save/clear.
  Stream<List<StreamEntry>> watchContinueWatching() {
    return _continueWatchingQuery().watch().map(_filterContinueWatching);
  }

  /// Reactive stream of favorite channels and movies.
  Stream<List<StreamEntry>> watchFavorites() {
    return (select(streamEntries)
          ..where((tbl) => tbl.isFavorite.equals(true))
          ..orderBy([(tbl) => OrderingTerm(expression: tbl.title)]))
        .watch();
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'novastream.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
