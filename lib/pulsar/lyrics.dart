/// What other listeners know about a recording's words and metadata: the
/// lyrics they picked, and the corrections they proposed for the catalogue
/// record the song resolves to.
///
/// The local library is one device's copy. This is the shared half — Pulsar
/// keeps one row per account, ranks the rows by what other listeners kept, and
/// hands the winner to whoever asks. Mirrors LightHouse's
/// `internal/pulsar/model/lyrics.go`.
library;

/// Where a contributed lyric came from. Mirrors the server's origin column;
/// the local [LyricsOrigin] says where *this device's* copy came from, which is
/// a different question.
enum ContributionOrigin {
  lrclib,
  manual,
  file,
  other;

  static ContributionOrigin parse(String? value) => switch (value) {
    'lrclib' => ContributionOrigin.lrclib,
    'file' => ContributionOrigin.file,
    'other' => ContributionOrigin.other,
    _ => ContributionOrigin.manual,
  };
}

/// One account's lyric for one catalogue record.
class LyricContribution {
  const LyricContribution({
    required this.id,
    required this.catalogId,
    required this.language,
    required this.lines,
    required this.synced,
    required this.origin,
    required this.score,
    required this.adoptionCount,
    required this.upvotes,
    required this.downvotes,
    this.translationLanguage,
    this.translationEngine,
    this.remoteId,
    this.mine = false,
  });

  final String id;
  final String catalogId;

  /// The language of the words themselves; empty when the contributor did not
  /// say.
  final String language;

  /// The client's line JSON: `[{"at":ms,"t":text,"p":pronunciation,"x":translation}]`.
  final String lines;
  final bool synced;
  final ContributionOrigin origin;

  /// The LRCLIB row the words came from, when [origin] is [ContributionOrigin.lrclib].
  final int? remoteId;

  /// The language of the translation layer already inside [lines], when the
  /// contributor's engine wrote one.
  final String? translationLanguage;
  final String? translationEngine;

  /// +1 per adoption or upvote, -1 per downvote.
  final int score;
  final int adoptionCount;
  final int upvotes;
  final int downvotes;

  /// True when the signed-in account contributed this row.
  final bool mine;

  factory LyricContribution.fromJson(Map<String, dynamic> json) =>
      LyricContribution(
        id: json['id']?.toString() ?? '',
        catalogId: json['catalog_id']?.toString() ?? '',
        language: json['language'] as String? ?? '',
        lines: json['lines'] as String? ?? '',
        synced: json['synced'] == true,
        origin: ContributionOrigin.parse(json['origin'] as String?),
        remoteId: (json['remote_id'] as num?)?.toInt(),
        translationLanguage: json['translation_language'] as String?,
        translationEngine: json['translation_engine'] as String?,
        score: (json['score'] as num?)?.toInt() ?? 0,
        adoptionCount: (json['adoption_count'] as num?)?.toInt() ?? 0,
        upvotes: (json['upvotes'] as num?)?.toInt() ?? 0,
        downvotes: (json['downvotes'] as num?)?.toInt() ?? 0,
        mine: json['mine'] == true,
      );

  static List<LyricContribution> listOf(Object? raw) => [
    for (final entry in (raw as List<dynamic>? ?? const []))
      if (entry is Map<String, dynamic>) LyricContribution.fromJson(entry),
  ];
}

/// One value several accounts propose for one field of a catalogue record.
class MetadataSuggestion {
  const MetadataSuggestion({
    required this.id,
    required this.catalogId,
    required this.field,
    required this.value,
    required this.score,
    required this.support,
    required this.upvotes,
    required this.downvotes,
    this.mine = false,
  });

  final String id;
  final String catalogId;

  /// One of `title`, `subtitle`, `caption`, `release_date`, `artwork_url`,
  /// `genre`.
  final String field;
  final String value;

  /// The standing across everything proposed for this field.
  final int score;

  /// How many accounts proposed this exact value — agreement, not just votes.
  final int support;
  final int upvotes;
  final int downvotes;

  /// True when the signed-in account proposed this row.
  final bool mine;

  factory MetadataSuggestion.fromJson(Map<String, dynamic> json) =>
      MetadataSuggestion(
        id: json['id']?.toString() ?? '',
        catalogId: json['catalog_id']?.toString() ?? '',
        field: json['field'] as String? ?? '',
        value: json['value'] as String? ?? '',
        score: (json['score'] as num?)?.toInt() ?? 0,
        support: (json['support'] as num?)?.toInt() ?? 0,
        upvotes: (json['upvotes'] as num?)?.toInt() ?? 0,
        downvotes: (json['downvotes'] as num?)?.toInt() ?? 0,
        mine: json['mine'] == true,
      );

  static List<MetadataSuggestion> listOf(Object? raw) => [
    for (final entry in (raw as List<dynamic>? ?? const []))
      if (entry is Map<String, dynamic>) MetadataSuggestion.fromJson(entry),
  ];
}

/// The value that won agreement for one field, from
/// `GET /pulsar/metadata/suggestions/leaders`.
class MetadataLeader {
  const MetadataLeader({
    required this.field,
    required this.value,
    required this.score,
    required this.support,
  });

  final String field;
  final String value;
  final int score;

  /// How many accounts independently proposed [value]; the server only
  /// reports leaders at two or more.
  final int support;

  factory MetadataLeader.fromJson(Map<String, dynamic> json) => MetadataLeader(
    field: json['field'] as String? ?? '',
    value: json['value'] as String? ?? '',
    score: (json['score'] as num?)?.toInt() ?? 0,
    support: (json['support'] as num?)?.toInt() ?? 0,
  );

  static List<MetadataLeader> listOf(Object? raw) => [
    for (final entry in (raw as List<dynamic>? ?? const []))
      if (entry is Map<String, dynamic>) MetadataLeader.fromJson(entry),
  ];
}
