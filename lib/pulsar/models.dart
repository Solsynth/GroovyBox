/// Pulsar wire models, hand-mirrored from LightHouse's
/// `internal/pulsar/model/models.go` and the `collections`, `sessions`,
/// `scrobbles`, `catalog`, `metadata`, `reviews` and `creators` modules'
/// request/response shapes.
///
/// The same rule as `library_sync/models.dart` holds: snake_case keys exactly
/// as the Go JSON tags spell them, no screen ever sees a Pulsar field name.
library;

import '../library/models.dart';

/// Parses an ISO-8601 timestamp the way every Pulsar model does: absent or
/// malformed stays null, never throws.
DateTime? _parseTime(Object? raw) {
  if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
  return null;
}

/// A fleet [ApiError] surfaced as a typed exception.
class PulsarException implements Exception {
  PulsarException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.detail,
    this.traceId,
  });

  final int statusCode;
  final String code;
  final String message;
  final String? detail;
  final String? traceId;

  bool get isUnauthorized => statusCode == 401;
  bool get isNotFound => statusCode == 404;

  @override
  String toString() => 'PulsarException($statusCode $code): $message';
}

/// A 401: the session must be refreshed once and the call retried.
class PulsarUnauthorized extends PulsarException {
  PulsarUnauthorized({
    required super.code,
    required super.message,
    super.detail,
    super.traceId,
  }) : super(statusCode: 401);
}

/// The playlist kinds Pulsar collections can carry. Music uses [playlist].
enum CollectionKind {
  playlist('playlist'),
  watchlist('watchlist'),
  backlog('backlog'),
  favorites('favorites'),
  custom('custom');

  const CollectionKind(this.value);
  final String value;

  static CollectionKind? tryParse(String? value) =>
      value == null ? null : values.where((k) => k.value == value).firstOrNull;
}

/// One thing as every Pulsar write spells it: a playlist upload, a favourite,
/// a share. The catalog record is find-or-created server-side on `provider` +
/// `provider_key`, so the same recording never duplicates.
///
/// [kind] is only meaningful on a favourites write: it says whether the
/// record is a track, an album, a playlist or an artist, and the server
/// stores it with the row so the list can be drawn correctly on any device.
class PulsarTrackPayload {
  const PulsarTrackPayload({
    required this.title,
    this.artist,
    this.album,
    this.artworkUrl,
    this.durationSeconds,
    this.providerKey,
    this.kind,
  });

  /// The name — the one field the server cannot invent.
  final String title;
  final String? artist;

  /// The caption: a track's record, an album's artist, a playlist's owner.
  final String? album;
  final String? artworkUrl;
  final int? durationSeconds;

  /// The thing's identity inside its source, from [pulsarTrackKey]. Absent
  /// when a row is being written from a library that has no stable id.
  final String? providerKey;

  /// What the record is, on a favourites write. Null on a playlist upload,
  /// where every entry is a track.
  final FavouriteKind? kind;

  Map<String, dynamic> toJson() => {
    'domain': 'music',
    'provider': 'groovybox',
    if (providerKey != null && providerKey!.isNotEmpty)
      'provider_key': providerKey,
    'title': title,
    if (artist != null && artist!.isNotEmpty) 'subtitle': artist,
    if (album != null && album!.isNotEmpty) 'caption': album,
    if (artworkUrl != null && artworkUrl!.isNotEmpty) 'artwork_url': artworkUrl,
    'duration_seconds': ?durationSeconds,
    if (kind != null) 'kind': kind!.value,
  };
}

/// The `provider` every catalog row this app writes is stamped with. The
/// fleet also stores rows its own metadata engine resolved (MusicBrainz
/// artists and albums); those are entities, not things an account holds, and
/// a list of "what your devices shared" means the former only.
const pulsarProviderKey = 'groovybox';

/// A Pulsar catalog item: the server-side record of a track, deduped on
/// `provider` + `provider_key` or `domain` + `title` + `subtitle`.
class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.domain,
    required this.provider,
    this.providerKey,
    required this.title,
    this.subtitle,
    this.caption,
    this.artworkUrl,
    this.durationSeconds,
    this.creators = const [],
  });

  final String id;
  final String domain;
  final String provider;
  final String? providerKey;
  final String title;
  final String? subtitle;

  /// The record the track is on, when the writer knew it. The fleet's own
  /// entities leave this empty; a track pushed by the app fills it.
  final String? caption;
  final String? artworkUrl;
  final int? durationSeconds;

  /// The resolved creators, as `/metadata` resolve and search spell them.
  /// Empty when the endpoint predates creators or none resolved.
  final List<PulsarCreatorCredit> creators;

  Map<String, dynamic> toJson() => {
    'id': id,
    'domain': domain,
    'provider': provider,
    if (providerKey != null) 'provider_key': providerKey,
    'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    if (caption != null) 'caption': caption,
    if (artworkUrl != null) 'artwork_url': artworkUrl,
    if (durationSeconds != null) 'duration_seconds': durationSeconds,
    if (creators.isNotEmpty)
      'creators': [for (final creator in creators) creator.toJson()],
  };

  factory CatalogItem.fromJson(Map<String, dynamic> json) => CatalogItem(
    id: json['id']?.toString() ?? '',
    domain: json['domain'] as String? ?? 'music',
    provider: json['provider'] as String? ?? '',
    providerKey: json['provider_key'] as String?,
    title: json['title'] as String? ?? '',
    subtitle: json['subtitle'] as String?,
    caption: json['caption'] as String?,
    artworkUrl: json['artwork_url'] as String?,
    durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
    creators: PulsarCreatorCredit.listOf(json['creators']),
  );
}

/// One entry inside a [PulsarPlaylist] or the account's favourites.
class PlaylistItem {
  const PlaylistItem({
    required this.id,
    this.catalogId,
    this.position,
    this.catalogItem,
    this.kind = FavouriteKind.track,
    this.decidedAt,
  });

  final String id;
  final String? catalogId;
  final int? position;
  final CatalogItem? catalogItem;

  /// What the entry is. Only the favourites list fills it meaningfully; a
  /// playlist's items are always tracks.
  final FavouriteKind kind;

  /// When the account recorded the decision. The account is the record, so a
  /// device keeps this time rather than the moment it happened to read the
  /// list — otherwise a re-sync would restamp every heart with "now".
  final DateTime? decidedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    if (catalogId != null) 'catalog_id': catalogId,
    if (position != null) 'position': position,
    if (kind != FavouriteKind.track) 'kind': kind.value,
    if (decidedAt != null) 'updated_at': decidedAt!.toUtc().toIso8601String(),
    if (catalogItem != null) 'catalog_item': catalogItem!.toJson(),
  };

  factory PlaylistItem.fromJson(Map<String, dynamic> json) {
    final catalogItem = (json['catalog_item'] as Map<String, dynamic>?) == null
        ? null
        : CatalogItem.fromJson(json['catalog_item'] as Map<String, dynamic>);
    final catalogId = json['catalog_id'];
    return PlaylistItem(
      id: json['id']?.toString() ?? '',
      // The handle a removal names. Older fleet responses spell only the
      // catalogue record's own id; reading it as the entry's is what keeps
      // the trash button working against those.
      catalogId: catalogId is String && catalogId.isNotEmpty
          ? catalogId
          : catalogItem?.id,
      position: (json['position'] as num?)?.toInt(),
      kind: FavouriteKind.parse(json['kind'] as String?),
      decidedAt: DateTime.tryParse(
        (json['updated_at'] ?? json['created_at']) as String? ?? '',
      ),
      catalogItem: catalogItem,
    );
  }
}

/// A Pulsar collection with kind playlist. The server's list response is a
/// bare array and never preloads items; [items] is filled only by a detail
/// read.
class PulsarPlaylist {
  const PulsarPlaylist({
    required this.id,
    this.accountId,
    required this.name,
    this.description,
    required this.isPublic,
    this.artworkUrl,
    this.items = const [],
  });

  final String id;
  final String? accountId;
  final String name;
  final String? description;
  final bool isPublic;
  final String? artworkUrl;
  final List<PlaylistItem> items;

  String get subtitle {
    final artist = items.firstOrNull?.catalogItem?.subtitle;
    return artist ?? description ?? '';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (accountId != null) 'account_id': accountId,
    'name': name,
    if (description != null) 'description': description,
    'is_public': isPublic,
    if (artworkUrl != null) 'artwork_url': artworkUrl,
    // Only a detail read fills these; the list response is a bare array. A
    // snapshot of a detail page needs them, and an empty list writes nothing.
    if (items.isNotEmpty) 'items': [for (final item in items) item.toJson()],
  };

  factory PulsarPlaylist.fromJson(Map<String, dynamic> json) => PulsarPlaylist(
    id: json['id']?.toString() ?? '',
    accountId: json['account_id']?.toString(),
    name: json['name'] as String? ?? '',
    description: json['description'] as String?,
    isPublic: json['is_public'] as bool? ?? true,
    artworkUrl: json['artwork_url'] as String?,
    items: ((json['items'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PlaylistItem.fromJson)
        .toList(),
  );
}

/// One completed playback event from Pulsar's scrobble history
/// (`GET /pulsar/history/friends` or `GET /pulsar/users/:id/history`).
class PulsarScrobble {
  const PulsarScrobble({
    required this.id,
    required this.accountId,
    this.catalogId,
    required this.domain,
    required this.title,
    this.subtitle,
    this.caption,
    this.artworkUrl,
    this.durationSeconds,
    this.listenedSeconds,
    required this.playedAt,
    this.catalogItem,
  });

  final String id;
  final String accountId;
  final String? catalogId;
  final String domain;
  final String title;
  final String? subtitle;
  final String? caption;
  final String? artworkUrl;
  final int? durationSeconds;
  final int? listenedSeconds;
  final DateTime playedAt;
  final CatalogItem? catalogItem;

  String? get effectiveArtworkUrl {
    if (artworkUrl != null && artworkUrl!.isNotEmpty) return artworkUrl;
    final catArt = catalogItem?.artworkUrl;
    return catArt != null && catArt.isNotEmpty ? catArt : null;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'account_id': accountId,
    if (catalogId != null) 'catalog_id': catalogId,
    'domain': domain,
    'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    if (caption != null) 'caption': caption,
    if (artworkUrl != null) 'artwork_url': artworkUrl,
    if (durationSeconds != null) 'duration_seconds': durationSeconds,
    if (listenedSeconds != null) 'listened_seconds': listenedSeconds,
    'played_at': playedAt.toUtc().toIso8601String(),
    if (catalogItem != null) 'catalog_item': catalogItem!.toJson(),
  };

  factory PulsarScrobble.fromJson(Map<String, dynamic> json) => PulsarScrobble(
    id: json['id']?.toString() ?? '',
    accountId: json['account_id']?.toString() ?? '',
    catalogId: json['catalog_id']?.toString(),
    domain: json['domain'] as String? ?? 'music',
    title: json['title'] as String? ?? '',
    subtitle: json['subtitle'] as String?,
    caption: json['caption'] as String?,
    artworkUrl: json['artwork_url'] as String?,
    durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
    listenedSeconds: (json['listened_seconds'] as num?)?.toInt(),
    playedAt:
        _parseTime(json['played_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    catalogItem: json['catalog_item'] is Map<String, dynamic>
        ? CatalogItem.fromJson(json['catalog_item'] as Map<String, dynamic>)
        : null,
  );
}

/// One friend's recent scrobble paired with their account profile for display.
class FriendRecentPlay {
  const FriendRecentPlay({required this.scrobble, this.account});

  final PulsarScrobble scrobble;
  final FriendAccount? account;
}

/// A friend's live listening state, merged from Stargate's
/// `GET /api/friends/overview` (account + status + presence activities).
class FriendListening {
  const FriendListening({required this.account, required this.activities});

  final FriendAccount account;
  final List<PresenceActivity> activities;

  /// The most recent, still-live activity, or null when the friend is not
  /// listening to anything.
  PresenceActivity? get nowPlaying {
    final live =
        activities
            .where((a) => !a.isExpired && (a.type == null || a.type == 'music'))
            .toList()
          ..sort(
            (a, b) => (b.startedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                .compareTo(
                  a.startedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
                ),
          );
    return live.firstOrNull;
  }

  /// The fleet's own shape, so a snapshot of the shelf is restored by the same
  /// parser that read the wire.
  Map<String, dynamic> toJson() => {
    'account': account.toJson(),
    'activities': [for (final activity in activities) activity.toJson()],
  };

  factory FriendListening.fromJson(
    Map<String, dynamic> json, {
    String? baseUrl,
  }) => FriendListening(
    account: FriendAccount.fromJson(
      (json['account'] as Map<String, dynamic>?) ?? const {},
      baseUrl: baseUrl,
    ),
    activities: ((json['activities'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PresenceActivity.fromJson)
        .toList(),
  );
}

/// The slice of a Stargate account this screen renders.
class FriendAccount {
  const FriendAccount({
    required this.id,
    required this.name,
    this.nick,
    this.avatarUrl,
  });

  final String id;
  final String name;
  final String? nick;
  final String? avatarUrl;

  String get displayName =>
      (nick != null && nick!.trim().isNotEmpty) ? nick!.trim() : name;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (nick != null) 'nick': nick,
    if (avatarUrl != null)
      'profile': {
        'picture': {'url': avatarUrl},
      },
  };

  factory FriendAccount.fromJson(
    Map<String, dynamic> json, {
    String? baseUrl,
  }) {
    String? avatar;
    final profile = json['profile'] as Map<String, dynamic>?;
    final picture = profile?['picture'];
    if (picture is Map<String, dynamic>) {
      avatar = picture['url'] as String?;
    }
    final name = json['name'] as String? ?? '';
    if ((avatar == null || avatar.isEmpty) &&
        baseUrl != null &&
        baseUrl.isNotEmpty &&
        name.isNotEmpty) {
      final cleanBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
      avatar = '$cleanBase/stargate/accounts/$name/picture';
    }
    return FriendAccount(
      id: json['id']?.toString() ?? '',
      name: name,
      nick: json['nick'] as String?,
      avatarUrl: avatar,
    );
  }
}

/// One presence activity, mirrored from Stargate's
/// `model.PresenceActivity` (the shape `/api/friends/overview` returns).
class PresenceActivity {
  const PresenceActivity({
    required this.id,
    this.type,
    required this.accountId,
    this.title,
    this.subtitle,
    this.caption,
    this.artworkUrl,
    this.startedAt,
    this.leaseExpiresAt,
  });

  final String id;
  final String? type;
  final String accountId;
  final String? title;
  final String? subtitle;
  final String? caption;
  final String? artworkUrl;
  final DateTime? startedAt;
  final DateTime? leaseExpiresAt;

  bool get isExpired {
    final expiry = leaseExpiresAt;
    return expiry != null && expiry.isBefore(DateTime.now());
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (type != null) 'type': type,
    'account_id': accountId,
    if (title != null) 'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    if (caption != null) 'caption': caption,
    if (artworkUrl != null) 'artwork_url': artworkUrl,
    if (startedAt != null) 'started_at': startedAt!.toUtc().toIso8601String(),
    if (leaseExpiresAt != null)
      'lease_expires_at': leaseExpiresAt!.toUtc().toIso8601String(),
  };

  factory PresenceActivity.fromJson(Map<String, dynamic> json) =>
      PresenceActivity(
        id: json['id']?.toString() ?? '',
        type: (json['type'] ?? json['domain']) as String?,
        accountId: json['account_id']?.toString() ?? '',
        title: json['title'] as String?,
        subtitle: json['subtitle'] as String?,
        caption: json['caption'] as String?,
        artworkUrl:
            json['artwork_url'] as String? ?? json['large_image'] as String?,
        startedAt: _parseTime(json['started_at']),
        leaseExpiresAt: _parseTime(json['lease_expires_at']),
      );

  static DateTime? _parseTime(Object? raw) {
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }
}

/// A resolved share target: a [CatalogItem] plus the public OpenGraph page
/// Blade serves at `/m/:id`.
class MusicShare {
  const MusicShare({required this.item, required this.shareUrl});

  final CatalogItem item;
  final String shareUrl;
}

/// One row of a Pulsar taste summary: a track or a creator, with how many
/// scrobbles and seconds it accounts for in the window.
class PulsarTopEntity {
  const PulsarTopEntity({
    required this.name,
    this.subtitle,
    required this.count,
    required this.seconds,
    this.artworkUrl,
  });

  final String name;
  final String? subtitle;
  final int count;
  final int seconds;

  /// The cover the fleet's aggregated scrobbles carried, when it sent one.
  ///
  /// Null is the honest answer for a creator, and for a track whose plays all
  /// came from a client that could not resolve a cover when it scrobbled. The
  /// row draws its placeholder then, not an empty box.
  final String? artworkUrl;

  factory PulsarTopEntity.fromJson(Map<String, dynamic> json) =>
      PulsarTopEntity(
        name: json['name'] as String? ?? '',
        subtitle: json['subtitle'] as String?,
        count: (json['count'] as num?)?.toInt() ?? 0,
        seconds: (json['seconds'] as num?)?.toInt() ?? 0,
        artworkUrl: switch (json['artwork_url']) {
          final String url when url.isNotEmpty => url,
          _ => null,
        },
      );
}

/// The account's listening profile from Pulsar's rewind service
/// (`GET /pulsar/stats?domain=music`). Aggregates every scrobble the fleet
/// has: any device, any window the query names.
class PulsarMediaStats {
  const PulsarMediaStats({
    required this.totalScrobbles,
    required this.totalSeconds,
    required this.topItems,
    required this.topCreators,
    required this.daysActive,
  });

  final int totalScrobbles;
  final int totalSeconds;
  final List<PulsarTopEntity> topItems;
  final List<PulsarTopEntity> topCreators;

  /// How many distinct days carry at least one scrobble in the window.
  final int daysActive;

  static List<PulsarTopEntity> _topItems(Object? raw) => [
    for (final entry in (raw as List<dynamic>? ?? const []))
      if (entry is Map<String, dynamic>) PulsarTopEntity.fromJson(entry),
  ];

  factory PulsarMediaStats.fromJson(Map<String, dynamic> json) =>
      PulsarMediaStats(
        totalScrobbles: (json['total_scrobbles'] as num?)?.toInt() ?? 0,
        totalSeconds: (json['total_seconds'] as num?)?.toInt() ?? 0,
        topItems: _topItems(json['top_items']),
        topCreators: _topItems(json['top_creators']),
        daysActive: (json['days_active'] as num?)?.toInt() ?? 0,
      );
}

/// One creator credit as `/metadata` resolve and search spell it: just the
/// name and role, no id — the server dedupes to a [PulsarCreator] later.
class PulsarCreatorCredit {
  const PulsarCreatorCredit({required this.name, required this.role});

  final String name;
  final String role;

  Map<String, dynamic> toJson() => {'name': name, 'role': role};

  static List<PulsarCreatorCredit> listOf(Object? raw) => [
    for (final entry in (raw as List<dynamic>? ?? const []))
      if (entry is Map<String, dynamic>)
        PulsarCreatorCredit(
          name: entry['name'] as String? ?? '',
          role: entry['role'] as String? ?? '',
        ),
  ];
}

/// A Pulsar creator: one name in one domain. The same name in two domains is
/// two creators — roles are per-domain, so "Aoi Tada" the singer and any
/// same-named voice actor never share an id.
class PulsarCreator {
  const PulsarCreator({
    required this.id,
    required this.domain,
    required this.name,
    required this.itemCount,
  });

  final String id;
  final String domain;
  final String name;

  /// How many catalog items credit this creator.
  final int itemCount;

  factory PulsarCreator.fromJson(Map<String, dynamic> json) => PulsarCreator(
    id: json['id']?.toString() ?? '',
    domain: json['domain'] as String? ?? 'music',
    name: json['name'] as String? ?? '',
    itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
  );
}

/// One review on a catalog item, from Pulsar's review endpoints.
///
/// The server keeps rating and body independently: either can be absent, so
/// a comment-only review has no [rating] and a bare star row has no [body].
class PulsarReview {
  const PulsarReview({
    required this.id,
    required this.accountId,
    required this.catalogId,
    this.rating,
    this.body,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String accountId;
  final String catalogId;

  /// 1–10. Null on a comment-only review.
  final int? rating;
  final String? body;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory PulsarReview.fromJson(Map<String, dynamic> json) => PulsarReview(
    id: json['id']?.toString() ?? '',
    accountId: json['account_id']?.toString() ?? '',
    catalogId: json['catalog_id']?.toString() ?? '',
    rating: (json['rating'] as num?)?.toInt(),
    body: json['body'] as String?,
    createdAt: _parseTime(json['created_at']),
    updatedAt: _parseTime(json['updated_at']),
  );
}

/// `GET /reviews/stats`: the rating average and how many ratings it counts.
/// Comment-only reviews raise neither — they have nothing to average.
class PulsarReviewStats {
  const PulsarReviewStats({required this.average, required this.count});

  final double average;
  final int count;

  factory PulsarReviewStats.fromJson(Map<String, dynamic> json) =>
      PulsarReviewStats(
        average: (json['average'] as num?)?.toDouble() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

/// The body of `PATCH /collections/:id/items/:itemId`: only the fields the
/// caller names move; the rest keep their server values.
class PulsarItemPatch {
  const PulsarItemPatch({this.status, this.rating, this.note});

  /// One of `plan_to_watch` / `watching` / `completed` / `on_hold` /
  /// `dropped`. Anything else the server answers 400 to, so [validStatus]
  /// is the gate before a call is spent.
  final String? status;

  /// 1–10, the same scale reviews use.
  final int? rating;
  final String? note;

  static const statuses = {
    'plan_to_watch',
    'watching',
    'completed',
    'on_hold',
    'dropped',
  };

  bool get validStatus => status == null || statuses.contains(status);

  /// True when nothing was named: a no-op patch the server would still
  /// round-trip, but the caller should never send.
  bool get isEmpty => status == null && rating == null && note == null;

  Map<String, dynamic> toJson() => {
    'status': ?status,
    'rating': ?rating,
    'note': ?note,
  };
}

/// The body of `PUT /reviews`: at least one of rating or body, rating 1–10.
/// Sending it again updates in place — one review per account per item.
class PulsarReviewPayload {
  const PulsarReviewPayload({required this.catalogId, this.rating, this.body});

  final String catalogId;

  /// 1–10. Null on a comment-only review.
  final int? rating;
  final String? body;

  bool get isValid =>
      (rating != null || (body != null && body!.isNotEmpty)) &&
      (rating == null || (rating! >= 1 && rating! <= 10));

  Map<String, dynamic> toJson() => {
    'catalog_id': catalogId,
    'rating': ?rating,
    'body': ?body,
  };
}
