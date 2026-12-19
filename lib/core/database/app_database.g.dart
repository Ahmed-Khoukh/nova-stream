// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $StreamEntriesTable extends StreamEntries
    with TableInfo<$StreamEntriesTable, StreamEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StreamEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _streamUrlMeta = const VerificationMeta(
    'streamUrl',
  );
  @override
  late final GeneratedColumn<String> streamUrl = GeneratedColumn<String>(
    'stream_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _logoUrlMeta = const VerificationMeta(
    'logoUrl',
  );
  @override
  late final GeneratedColumn<String> logoUrl = GeneratedColumn<String>(
    'logo_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _categoryNameMeta = const VerificationMeta(
    'categoryName',
  );
  @override
  late final GeneratedColumn<String> categoryName = GeneratedColumn<String>(
    'category_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('General'),
  );
  static const VerificationMeta _streamTypeMeta = const VerificationMeta(
    'streamType',
  );
  @override
  late final GeneratedColumn<String> streamType = GeneratedColumn<String>(
    'stream_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ratingMeta = const VerificationMeta('rating');
  @override
  late final GeneratedColumn<double> rating = GeneratedColumn<double>(
    'rating',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _releaseYearMeta = const VerificationMeta(
    'releaseYear',
  );
  @override
  late final GeneratedColumn<int> releaseYear = GeneratedColumn<int>(
    'release_year',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isFavoriteMeta = const VerificationMeta(
    'isFavorite',
  );
  @override
  late final GeneratedColumn<bool> isFavorite = GeneratedColumn<bool>(
    'is_favorite',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_favorite" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lastPositionSecondsMeta =
      const VerificationMeta('lastPositionSeconds');
  @override
  late final GeneratedColumn<int> lastPositionSeconds = GeneratedColumn<int>(
    'last_position_seconds',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _durationSecondsMeta = const VerificationMeta(
    'durationSeconds',
  );
  @override
  late final GeneratedColumn<int> durationSeconds = GeneratedColumn<int>(
    'duration_seconds',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    streamUrl,
    logoUrl,
    categoryName,
    streamType,
    rating,
    releaseYear,
    isFavorite,
    lastPositionSeconds,
    durationSeconds,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stream_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<StreamEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('stream_url')) {
      context.handle(
        _streamUrlMeta,
        streamUrl.isAcceptableOrUnknown(data['stream_url']!, _streamUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_streamUrlMeta);
    }
    if (data.containsKey('logo_url')) {
      context.handle(
        _logoUrlMeta,
        logoUrl.isAcceptableOrUnknown(data['logo_url']!, _logoUrlMeta),
      );
    }
    if (data.containsKey('category_name')) {
      context.handle(
        _categoryNameMeta,
        categoryName.isAcceptableOrUnknown(
          data['category_name']!,
          _categoryNameMeta,
        ),
      );
    }
    if (data.containsKey('stream_type')) {
      context.handle(
        _streamTypeMeta,
        streamType.isAcceptableOrUnknown(data['stream_type']!, _streamTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_streamTypeMeta);
    }
    if (data.containsKey('rating')) {
      context.handle(
        _ratingMeta,
        rating.isAcceptableOrUnknown(data['rating']!, _ratingMeta),
      );
    }
    if (data.containsKey('release_year')) {
      context.handle(
        _releaseYearMeta,
        releaseYear.isAcceptableOrUnknown(
          data['release_year']!,
          _releaseYearMeta,
        ),
      );
    }
    if (data.containsKey('is_favorite')) {
      context.handle(
        _isFavoriteMeta,
        isFavorite.isAcceptableOrUnknown(data['is_favorite']!, _isFavoriteMeta),
      );
    }
    if (data.containsKey('last_position_seconds')) {
      context.handle(
        _lastPositionSecondsMeta,
        lastPositionSeconds.isAcceptableOrUnknown(
          data['last_position_seconds']!,
          _lastPositionSecondsMeta,
        ),
      );
    }
    if (data.containsKey('duration_seconds')) {
      context.handle(
        _durationSecondsMeta,
        durationSeconds.isAcceptableOrUnknown(
          data['duration_seconds']!,
          _durationSecondsMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StreamEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StreamEntry(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      streamUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}stream_url'],
      )!,
      logoUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}logo_url'],
      ),
      categoryName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category_name'],
      )!,
      streamType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}stream_type'],
      )!,
      rating: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rating'],
      ),
      releaseYear: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}release_year'],
      ),
      isFavorite: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_favorite'],
      )!,
      lastPositionSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_position_seconds'],
      )!,
      durationSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_seconds'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $StreamEntriesTable createAlias(String alias) {
    return $StreamEntriesTable(attachedDatabase, alias);
  }
}

class StreamEntry extends DataClass implements Insertable<StreamEntry> {
  final String id;
  final String title;
  final String streamUrl;
  final String? logoUrl;
  final String categoryName;
  final String streamType;
  final double? rating;
  final int? releaseYear;
  final bool isFavorite;
  final int lastPositionSeconds;
  final int durationSeconds;
  final DateTime updatedAt;
  const StreamEntry({
    required this.id,
    required this.title,
    required this.streamUrl,
    this.logoUrl,
    required this.categoryName,
    required this.streamType,
    this.rating,
    this.releaseYear,
    required this.isFavorite,
    required this.lastPositionSeconds,
    required this.durationSeconds,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['stream_url'] = Variable<String>(streamUrl);
    if (!nullToAbsent || logoUrl != null) {
      map['logo_url'] = Variable<String>(logoUrl);
    }
    map['category_name'] = Variable<String>(categoryName);
    map['stream_type'] = Variable<String>(streamType);
    if (!nullToAbsent || rating != null) {
      map['rating'] = Variable<double>(rating);
    }
    if (!nullToAbsent || releaseYear != null) {
      map['release_year'] = Variable<int>(releaseYear);
    }
    map['is_favorite'] = Variable<bool>(isFavorite);
    map['last_position_seconds'] = Variable<int>(lastPositionSeconds);
    map['duration_seconds'] = Variable<int>(durationSeconds);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  StreamEntriesCompanion toCompanion(bool nullToAbsent) {
    return StreamEntriesCompanion(
      id: Value(id),
      title: Value(title),
      streamUrl: Value(streamUrl),
      logoUrl: logoUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(logoUrl),
      categoryName: Value(categoryName),
      streamType: Value(streamType),
      rating: rating == null && nullToAbsent
          ? const Value.absent()
          : Value(rating),
      releaseYear: releaseYear == null && nullToAbsent
          ? const Value.absent()
          : Value(releaseYear),
      isFavorite: Value(isFavorite),
      lastPositionSeconds: Value(lastPositionSeconds),
      durationSeconds: Value(durationSeconds),
      updatedAt: Value(updatedAt),
    );
  }

  factory StreamEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StreamEntry(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      streamUrl: serializer.fromJson<String>(json['streamUrl']),
      logoUrl: serializer.fromJson<String?>(json['logoUrl']),
      categoryName: serializer.fromJson<String>(json['categoryName']),
      streamType: serializer.fromJson<String>(json['streamType']),
      rating: serializer.fromJson<double?>(json['rating']),
      releaseYear: serializer.fromJson<int?>(json['releaseYear']),
      isFavorite: serializer.fromJson<bool>(json['isFavorite']),
      lastPositionSeconds: serializer.fromJson<int>(
        json['lastPositionSeconds'],
      ),
      durationSeconds: serializer.fromJson<int>(json['durationSeconds']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'streamUrl': serializer.toJson<String>(streamUrl),
      'logoUrl': serializer.toJson<String?>(logoUrl),
      'categoryName': serializer.toJson<String>(categoryName),
      'streamType': serializer.toJson<String>(streamType),
      'rating': serializer.toJson<double?>(rating),
      'releaseYear': serializer.toJson<int?>(releaseYear),
      'isFavorite': serializer.toJson<bool>(isFavorite),
      'lastPositionSeconds': serializer.toJson<int>(lastPositionSeconds),
      'durationSeconds': serializer.toJson<int>(durationSeconds),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  StreamEntry copyWith({
    String? id,
    String? title,
    String? streamUrl,
    Value<String?> logoUrl = const Value.absent(),
    String? categoryName,
    String? streamType,
    Value<double?> rating = const Value.absent(),
    Value<int?> releaseYear = const Value.absent(),
    bool? isFavorite,
    int? lastPositionSeconds,
    int? durationSeconds,
    DateTime? updatedAt,
  }) => StreamEntry(
    id: id ?? this.id,
    title: title ?? this.title,
    streamUrl: streamUrl ?? this.streamUrl,
    logoUrl: logoUrl.present ? logoUrl.value : this.logoUrl,
    categoryName: categoryName ?? this.categoryName,
    streamType: streamType ?? this.streamType,
    rating: rating.present ? rating.value : this.rating,
    releaseYear: releaseYear.present ? releaseYear.value : this.releaseYear,
    isFavorite: isFavorite ?? this.isFavorite,
    lastPositionSeconds: lastPositionSeconds ?? this.lastPositionSeconds,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  StreamEntry copyWithCompanion(StreamEntriesCompanion data) {
    return StreamEntry(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      streamUrl: data.streamUrl.present ? data.streamUrl.value : this.streamUrl,
      logoUrl: data.logoUrl.present ? data.logoUrl.value : this.logoUrl,
      categoryName: data.categoryName.present
          ? data.categoryName.value
          : this.categoryName,
      streamType: data.streamType.present
          ? data.streamType.value
          : this.streamType,
      rating: data.rating.present ? data.rating.value : this.rating,
      releaseYear: data.releaseYear.present
          ? data.releaseYear.value
          : this.releaseYear,
      isFavorite: data.isFavorite.present
          ? data.isFavorite.value
          : this.isFavorite,
      lastPositionSeconds: data.lastPositionSeconds.present
          ? data.lastPositionSeconds.value
          : this.lastPositionSeconds,
      durationSeconds: data.durationSeconds.present
          ? data.durationSeconds.value
          : this.durationSeconds,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StreamEntry(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('streamUrl: $streamUrl, ')
          ..write('logoUrl: $logoUrl, ')
          ..write('categoryName: $categoryName, ')
          ..write('streamType: $streamType, ')
          ..write('rating: $rating, ')
          ..write('releaseYear: $releaseYear, ')
          ..write('isFavorite: $isFavorite, ')
          ..write('lastPositionSeconds: $lastPositionSeconds, ')
          ..write('durationSeconds: $durationSeconds, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    streamUrl,
    logoUrl,
    categoryName,
    streamType,
    rating,
    releaseYear,
    isFavorite,
    lastPositionSeconds,
    durationSeconds,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StreamEntry &&
          other.id == this.id &&
          other.title == this.title &&
          other.streamUrl == this.streamUrl &&
          other.logoUrl == this.logoUrl &&
          other.categoryName == this.categoryName &&
          other.streamType == this.streamType &&
          other.rating == this.rating &&
          other.releaseYear == this.releaseYear &&
          other.isFavorite == this.isFavorite &&
          other.lastPositionSeconds == this.lastPositionSeconds &&
          other.durationSeconds == this.durationSeconds &&
          other.updatedAt == this.updatedAt);
}

class StreamEntriesCompanion extends UpdateCompanion<StreamEntry> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> streamUrl;
  final Value<String?> logoUrl;
  final Value<String> categoryName;
  final Value<String> streamType;
  final Value<double?> rating;
  final Value<int?> releaseYear;
  final Value<bool> isFavorite;
  final Value<int> lastPositionSeconds;
  final Value<int> durationSeconds;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const StreamEntriesCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.streamUrl = const Value.absent(),
    this.logoUrl = const Value.absent(),
    this.categoryName = const Value.absent(),
    this.streamType = const Value.absent(),
    this.rating = const Value.absent(),
    this.releaseYear = const Value.absent(),
    this.isFavorite = const Value.absent(),
    this.lastPositionSeconds = const Value.absent(),
    this.durationSeconds = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StreamEntriesCompanion.insert({
    required String id,
    required String title,
    required String streamUrl,
    this.logoUrl = const Value.absent(),
    this.categoryName = const Value.absent(),
    required String streamType,
    this.rating = const Value.absent(),
    this.releaseYear = const Value.absent(),
    this.isFavorite = const Value.absent(),
    this.lastPositionSeconds = const Value.absent(),
    this.durationSeconds = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       streamUrl = Value(streamUrl),
       streamType = Value(streamType);
  static Insertable<StreamEntry> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? streamUrl,
    Expression<String>? logoUrl,
    Expression<String>? categoryName,
    Expression<String>? streamType,
    Expression<double>? rating,
    Expression<int>? releaseYear,
    Expression<bool>? isFavorite,
    Expression<int>? lastPositionSeconds,
    Expression<int>? durationSeconds,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (streamUrl != null) 'stream_url': streamUrl,
      if (logoUrl != null) 'logo_url': logoUrl,
      if (categoryName != null) 'category_name': categoryName,
      if (streamType != null) 'stream_type': streamType,
      if (rating != null) 'rating': rating,
      if (releaseYear != null) 'release_year': releaseYear,
      if (isFavorite != null) 'is_favorite': isFavorite,
      if (lastPositionSeconds != null)
        'last_position_seconds': lastPositionSeconds,
      if (durationSeconds != null) 'duration_seconds': durationSeconds,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StreamEntriesCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String>? streamUrl,
    Value<String?>? logoUrl,
    Value<String>? categoryName,
    Value<String>? streamType,
    Value<double?>? rating,
    Value<int?>? releaseYear,
    Value<bool>? isFavorite,
    Value<int>? lastPositionSeconds,
    Value<int>? durationSeconds,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return StreamEntriesCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      streamUrl: streamUrl ?? this.streamUrl,
      logoUrl: logoUrl ?? this.logoUrl,
      categoryName: categoryName ?? this.categoryName,
      streamType: streamType ?? this.streamType,
      rating: rating ?? this.rating,
      releaseYear: releaseYear ?? this.releaseYear,
      isFavorite: isFavorite ?? this.isFavorite,
      lastPositionSeconds: lastPositionSeconds ?? this.lastPositionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (streamUrl.present) {
      map['stream_url'] = Variable<String>(streamUrl.value);
    }
    if (logoUrl.present) {
      map['logo_url'] = Variable<String>(logoUrl.value);
    }
    if (categoryName.present) {
      map['category_name'] = Variable<String>(categoryName.value);
    }
    if (streamType.present) {
      map['stream_type'] = Variable<String>(streamType.value);
    }
    if (rating.present) {
      map['rating'] = Variable<double>(rating.value);
    }
    if (releaseYear.present) {
      map['release_year'] = Variable<int>(releaseYear.value);
    }
    if (isFavorite.present) {
      map['is_favorite'] = Variable<bool>(isFavorite.value);
    }
    if (lastPositionSeconds.present) {
      map['last_position_seconds'] = Variable<int>(lastPositionSeconds.value);
    }
    if (durationSeconds.present) {
      map['duration_seconds'] = Variable<int>(durationSeconds.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StreamEntriesCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('streamUrl: $streamUrl, ')
          ..write('logoUrl: $logoUrl, ')
          ..write('categoryName: $categoryName, ')
          ..write('streamType: $streamType, ')
          ..write('rating: $rating, ')
          ..write('releaseYear: $releaseYear, ')
          ..write('isFavorite: $isFavorite, ')
          ..write('lastPositionSeconds: $lastPositionSeconds, ')
          ..write('durationSeconds: $durationSeconds, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $StreamEntriesTable streamEntries = $StreamEntriesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [streamEntries];
}

typedef $$StreamEntriesTableCreateCompanionBuilder =
    StreamEntriesCompanion Function({
      required String id,
      required String title,
      required String streamUrl,
      Value<String?> logoUrl,
      Value<String> categoryName,
      required String streamType,
      Value<double?> rating,
      Value<int?> releaseYear,
      Value<bool> isFavorite,
      Value<int> lastPositionSeconds,
      Value<int> durationSeconds,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });
typedef $$StreamEntriesTableUpdateCompanionBuilder =
    StreamEntriesCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<String> streamUrl,
      Value<String?> logoUrl,
      Value<String> categoryName,
      Value<String> streamType,
      Value<double?> rating,
      Value<int?> releaseYear,
      Value<bool> isFavorite,
      Value<int> lastPositionSeconds,
      Value<int> durationSeconds,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$StreamEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $StreamEntriesTable> {
  $$StreamEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get streamUrl => $composableBuilder(
    column: $table.streamUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get logoUrl => $composableBuilder(
    column: $table.logoUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryName => $composableBuilder(
    column: $table.categoryName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get streamType => $composableBuilder(
    column: $table.streamType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rating => $composableBuilder(
    column: $table.rating,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get releaseYear => $composableBuilder(
    column: $table.releaseYear,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastPositionSeconds => $composableBuilder(
    column: $table.lastPositionSeconds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationSeconds => $composableBuilder(
    column: $table.durationSeconds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StreamEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $StreamEntriesTable> {
  $$StreamEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get streamUrl => $composableBuilder(
    column: $table.streamUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get logoUrl => $composableBuilder(
    column: $table.logoUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryName => $composableBuilder(
    column: $table.categoryName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get streamType => $composableBuilder(
    column: $table.streamType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rating => $composableBuilder(
    column: $table.rating,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get releaseYear => $composableBuilder(
    column: $table.releaseYear,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastPositionSeconds => $composableBuilder(
    column: $table.lastPositionSeconds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationSeconds => $composableBuilder(
    column: $table.durationSeconds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StreamEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $StreamEntriesTable> {
  $$StreamEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get streamUrl =>
      $composableBuilder(column: $table.streamUrl, builder: (column) => column);

  GeneratedColumn<String> get logoUrl =>
      $composableBuilder(column: $table.logoUrl, builder: (column) => column);

  GeneratedColumn<String> get categoryName => $composableBuilder(
    column: $table.categoryName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get streamType => $composableBuilder(
    column: $table.streamType,
    builder: (column) => column,
  );

  GeneratedColumn<double> get rating =>
      $composableBuilder(column: $table.rating, builder: (column) => column);

  GeneratedColumn<int> get releaseYear => $composableBuilder(
    column: $table.releaseYear,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastPositionSeconds => $composableBuilder(
    column: $table.lastPositionSeconds,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationSeconds => $composableBuilder(
    column: $table.durationSeconds,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StreamEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StreamEntriesTable,
          StreamEntry,
          $$StreamEntriesTableFilterComposer,
          $$StreamEntriesTableOrderingComposer,
          $$StreamEntriesTableAnnotationComposer,
          $$StreamEntriesTableCreateCompanionBuilder,
          $$StreamEntriesTableUpdateCompanionBuilder,
          (
            StreamEntry,
            BaseReferences<_$AppDatabase, $StreamEntriesTable, StreamEntry>,
          ),
          StreamEntry,
          PrefetchHooks Function()
        > {
  $$StreamEntriesTableTableManager(_$AppDatabase db, $StreamEntriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StreamEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StreamEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StreamEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> streamUrl = const Value.absent(),
                Value<String?> logoUrl = const Value.absent(),
                Value<String> categoryName = const Value.absent(),
                Value<String> streamType = const Value.absent(),
                Value<double?> rating = const Value.absent(),
                Value<int?> releaseYear = const Value.absent(),
                Value<bool> isFavorite = const Value.absent(),
                Value<int> lastPositionSeconds = const Value.absent(),
                Value<int> durationSeconds = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StreamEntriesCompanion(
                id: id,
                title: title,
                streamUrl: streamUrl,
                logoUrl: logoUrl,
                categoryName: categoryName,
                streamType: streamType,
                rating: rating,
                releaseYear: releaseYear,
                isFavorite: isFavorite,
                lastPositionSeconds: lastPositionSeconds,
                durationSeconds: durationSeconds,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                required String streamUrl,
                Value<String?> logoUrl = const Value.absent(),
                Value<String> categoryName = const Value.absent(),
                required String streamType,
                Value<double?> rating = const Value.absent(),
                Value<int?> releaseYear = const Value.absent(),
                Value<bool> isFavorite = const Value.absent(),
                Value<int> lastPositionSeconds = const Value.absent(),
                Value<int> durationSeconds = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StreamEntriesCompanion.insert(
                id: id,
                title: title,
                streamUrl: streamUrl,
                logoUrl: logoUrl,
                categoryName: categoryName,
                streamType: streamType,
                rating: rating,
                releaseYear: releaseYear,
                isFavorite: isFavorite,
                lastPositionSeconds: lastPositionSeconds,
                durationSeconds: durationSeconds,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StreamEntriesTable, StreamEntry>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $StreamEntriesTable,
                    StreamEntry
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StreamEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StreamEntriesTable,
      StreamEntry,
      $$StreamEntriesTableFilterComposer,
      $$StreamEntriesTableOrderingComposer,
      $$StreamEntriesTableAnnotationComposer,
      $$StreamEntriesTableCreateCompanionBuilder,
      $$StreamEntriesTableUpdateCompanionBuilder,
      (
        StreamEntry,
        BaseReferences<_$AppDatabase, $StreamEntriesTable, StreamEntry>,
      ),
      StreamEntry,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$StreamEntriesTableTableManager get streamEntries =>
      $$StreamEntriesTableTableManager(_db, _db.streamEntries);
}
