/// The fleet's answer for one artist or album page: the catalog record a
/// MusicBrainz resolve produced, with the biography, portrait and
/// discography (or tracklist) Pulsar cached alongside it.
///
/// The app never talks to MusicBrainz: the fleet does, once, and every device
/// reads the same row. So this is a read-through mirror of `UnifiedMedia` in
/// LightHouse's `internal/pulsar/metadata/types.go`.
library;

import 'models.dart';

/// A link off the record: MusicBrainz, Wikipedia, the artist's own site.
class PulsarExternalLink {
  const PulsarExternalLink({
    required this.platform,
    required this.label,
    required this.url,
  });

  final String platform;
  final String label;
  final String url;

  Map<String, dynamic> toJson() => {
    'platform': platform,
    'label': label,
    'url': url,
  };

  static List<PulsarExternalLink> listOf(Object? raw) => [
    for (final entry in (raw as List<dynamic>? ?? const []))
      if (entry is Map<String, dynamic>)
        PulsarExternalLink(
          platform: entry['platform'] as String? ?? '',
          label: entry['label'] as String? ?? '',
          url: entry['url'] as String? ?? '',
        ),
  ];

  /// The first link whose platform is in [platforms], or null.
  static PulsarExternalLink? firstOf(
    List<PulsarExternalLink> links,
    Set<String> platforms,
  ) {
    for (final link in links) {
      if (platforms.contains(link.platform)) return link;
    }
    return null;
  }
}

/// What MusicBrainz knows about a person or group beyond the name.
class PulsarArtistProfile {
  const PulsarArtistProfile({
    this.mbid,
    this.type,
    this.sortName,
    this.disambiguation,
    this.country,
    this.area,
    this.beginArea,
    this.born,
    this.died,
    this.genres = const [],
    this.url,
  });

  final String? mbid;

  /// "Person", "Group", "Orchestra", "Choir", or null when untyped.
  final String? type;
  final String? sortName;
  final String? disambiguation;
  final String? country;
  final String? area;
  final String? beginArea;

  /// Full dates ("1981-07-03") or bare years ("1991"): a birth and death for
  /// a person, a formation and dissolution for a group.
  final String? born;
  final String? died;
  final List<String> genres;
  final String? url;

  Map<String, dynamic> toJson() => {
    'mbid': mbid,
    'type': type,
    'sort_name': sortName,
    'disambiguation': disambiguation,
    'country': country,
    'area': area,
    'begin_area': beginArea,
    'born': born,
    'died': died,
    'genres': genres,
    'url': url,
  };

  factory PulsarArtistProfile.fromJson(Map<String, dynamic> json) =>
      PulsarArtistProfile(
        mbid: json['mbid'] as String?,
        type: json['type'] as String?,
        sortName: json['sort_name'] as String?,
        disambiguation: json['disambiguation'] as String?,
        country: json['country'] as String?,
        area: json['area'] as String?,
        beginArea: json['begin_area'] as String?,
        born: json['born'] as String?,
        died: json['died'] as String?,
        genres: ((json['genres'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
        url: json['url'] as String?,
      );
}

/// One track of an album, in disc and track order.
class PulsarAlbumTrack {
  const PulsarAlbumTrack({
    this.recordingMbid,
    required this.title,
    this.artist,
    this.disc = 1,
    this.position = 0,
    this.lengthMs = 0,
  });

  final String? recordingMbid;
  final String title;
  final String? artist;
  final int disc;
  final int position;
  final int lengthMs;

  Duration get length => Duration(milliseconds: lengthMs);

  Map<String, dynamic> toJson() => {
    'recording_mbid': recordingMbid,
    'title': title,
    'artist': artist,
    'disc': disc,
    'position': position,
    'length_ms': lengthMs,
  };

  factory PulsarAlbumTrack.fromJson(Map<String, dynamic> json) =>
      PulsarAlbumTrack(
        recordingMbid: json['recording_mbid'] as String?,
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String?,
        disc: (json['disc'] as num?)?.toInt() ?? 1,
        position: (json['position'] as num?)?.toInt() ?? 0,
        lengthMs: (json['length_ms'] as num?)?.toInt() ?? 0,
      );
}

/// One record in an artist's discography.
class PulsarAlbumSummary {
  const PulsarAlbumSummary({
    required this.mbid,
    required this.title,
    this.year,
    this.type,
    this.artworkUrl,
  });

  final String mbid;
  final String title;
  final int? year;

  /// "Album", "Single", "EP", or a compound like "Album + Live".
  final String? type;
  final String? artworkUrl;

  Map<String, dynamic> toJson() => {
    'mbid': mbid,
    'title': title,
    'year': year,
    'type': type,
    'artwork_url': artworkUrl,
  };

  factory PulsarAlbumSummary.fromJson(Map<String, dynamic> json) =>
      PulsarAlbumSummary(
        mbid: json['mbid'] as String? ?? '',
        title: json['title'] as String? ?? '',
        year: (json['year'] as num?)?.toInt(),
        type: json['type'] as String?,
        artworkUrl: json['artwork_url'] as String?,
      );
}

/// A resolved artist or album, as `GET /pulsar/metadata/artist|album`
/// answers it.
///
/// One type for both: the two pages draw the same record, and they differ
/// only in which of [albums], [tracks] and [artist] are filled.
class PulsarEntityMetadata {
  const PulsarEntityMetadata({
    this.id,
    this.urn,
    this.domain = 'music',
    this.slug,
    required this.title,
    this.subtitle,
    this.caption,
    this.description,
    this.artworkUrl,
    this.imageUrl,
    this.bannerUrl,
    this.durationSeconds,
    this.releaseDate,
    this.genres = const [],
    this.creators = const [],
    this.externalLinks = const [],
    this.artist,
    this.tracks = const [],
    this.albums = const [],
    this.releaseGroupCount = 0,
    this.bio,
    this.bioSource,
    this.shareUrl,
    this.scrobbleCount = 0,
    this.activeListenerCount = 0,
  });

  final String? id;
  final String? urn;
  final String domain;
  final String? slug;
  final String title;
  final String? subtitle;
  final String? caption;

  /// The album's own description, when it has one.
  final String? description;

  /// The cover: an album's front image, or an artist's portrait.
  final String? artworkUrl;
  final String? imageUrl;
  final String? bannerUrl;
  final int? durationSeconds;
  final String? releaseDate;
  final List<String> genres;
  final List<PulsarCreatorCredit> creators;
  final List<PulsarExternalLink> externalLinks;

  /// Filled on an artist resolve.
  final PulsarArtistProfile? artist;

  /// Filled on an album resolve.
  final List<PulsarAlbumTrack> tracks;
  final List<PulsarAlbumSummary> albums;
  final int releaseGroupCount;

  /// The prose a page shows: an artist's biography, an album's summary.
  final String? bio;
  final String? bioSource;
  final String? shareUrl;
  final int scrobbleCount;
  final int activeListenerCount;

  /// The longest description the record carries: the biography on an artist,
  /// the article extract on an album.
  String? get prose {
    if (bio != null && bio!.trim().isNotEmpty) return bio;
    if (description != null && description!.trim().isNotEmpty) {
      return description;
    }
    return null;
  }

  /// Who wrote the prose, e.g. "EN Wikipedia"; null when it has no source.
  String? get proseSource =>
      (bio != null && bio!.trim().isNotEmpty) ? bioSource : null;

  /// "1981" or "1985 – 1991": a life span, or a group's years together.
  String? get lifespan {
    final profile = artist;
    final born = profile?.born;
    if (born == null || born.trim().isEmpty) return null;
    final died = profile?.died;
    if (died == null || died.trim().isEmpty) return born;
    return '$born – $died';
  }

  /// Where the act is from: an area, else a country code.
  String? get origin {
    final profile = artist;
    final area = profile?.area;
    if (area != null && area.trim().isNotEmpty) return area;
    final country = profile?.country;
    return (country != null && country.trim().isNotEmpty) ? country : null;
  }

  /// The link a "read more" opens, when the record carries one.
  PulsarExternalLink? get wikipedia =>
      PulsarExternalLink.firstOf(externalLinks, const {'wikipedia'});

  /// Combines this record (primary) with [fallback], keeping every non-empty
  /// field here and letting [fallback] fill whatever is missing.
  ///
  /// Used when Apple Music answers with artwork, editorial notes, and
  /// discography while Pulsar/MusicBrainz carries biographical facts (type,
  /// origin, lifespan), Wikipedia links, or a catalog id.
  PulsarEntityMetadata mergeWith(PulsarEntityMetadata fallback) {
    String? pick(String? primary, String? secondary) =>
        (primary != null && primary.trim().isNotEmpty) ? primary : secondary;

    final mergedGenres = <String>[];
    final seenGenres = <String>{};
    for (final genre in [...genres, ...fallback.genres]) {
      final key = genre.trim().toLowerCase();
      if (key.isNotEmpty && seenGenres.add(key)) mergedGenres.add(genre.trim());
    }

    final mergedLinks = <PulsarExternalLink>[];
    final seenLinks = <String>{};
    for (final link in [...externalLinks, ...fallback.externalLinks]) {
      final key = '${link.platform.toLowerCase()}|${link.url.trim()}';
      if (link.url.trim().isNotEmpty && seenLinks.add(key)) {
        mergedLinks.add(link);
      }
    }

    final mergedAlbums = <PulsarAlbumSummary>[];
    final seenAlbums = <String>{};
    for (final album in [...albums, ...fallback.albums]) {
      final key = album.title.trim().toLowerCase();
      if (key.isNotEmpty && seenAlbums.add(key)) mergedAlbums.add(album);
    }

    final mergedArtist = switch ((artist, fallback.artist)) {
      (final a?, final b?) => PulsarArtistProfile(
        mbid: pick(a.mbid, b.mbid),
        type: pick(a.type, b.type),
        sortName: pick(a.sortName, b.sortName),
        disambiguation: pick(a.disambiguation, b.disambiguation),
        country: pick(a.country, b.country),
        area: pick(a.area, b.area),
        beginArea: pick(a.beginArea, b.beginArea),
        born: pick(a.born, b.born),
        died: pick(a.died, b.died),
        genres: mergedGenres,
        url: pick(a.url, b.url),
      ),
      (final a?, null) => a,
      (null, final b?) => b,
      (null, null) => null,
    };

    final chosenBio = pick(bio, fallback.bio);
    final chosenBioSource = (bio != null && bio!.trim().isNotEmpty)
        ? bioSource
        : fallback.bioSource;

    return PulsarEntityMetadata(
      // Preserve Pulsar's catalog id when the primary source (e.g. Apple Music)
      // has none of its own, so suggestions and shares still target the row.
      id: pick(id, fallback.id),
      urn: pick(urn, fallback.urn),
      domain: domain.isNotEmpty ? domain : fallback.domain,
      slug: pick(slug, fallback.slug),
      title: title.trim().isNotEmpty ? title : fallback.title,
      subtitle: pick(subtitle, fallback.subtitle),
      caption: pick(caption, fallback.caption),
      description: pick(description, fallback.description),
      artworkUrl: pick(artworkUrl, fallback.artworkUrl),
      imageUrl: pick(imageUrl, fallback.imageUrl),
      bannerUrl: pick(bannerUrl, fallback.bannerUrl),
      durationSeconds: durationSeconds ?? fallback.durationSeconds,
      releaseDate: pick(releaseDate, fallback.releaseDate),
      genres: mergedGenres,
      creators: creators.isNotEmpty ? creators : fallback.creators,
      externalLinks: mergedLinks,
      artist: mergedArtist,
      tracks: tracks.isNotEmpty ? tracks : fallback.tracks,
      albums: mergedAlbums,
      releaseGroupCount: releaseGroupCount > fallback.releaseGroupCount
          ? releaseGroupCount
          : fallback.releaseGroupCount,
      bio: chosenBio,
      bioSource: chosenBioSource,
      shareUrl: pick(shareUrl, fallback.shareUrl),
      scrobbleCount: scrobbleCount > fallback.scrobbleCount
          ? scrobbleCount
          : fallback.scrobbleCount,
      activeListenerCount: activeListenerCount > fallback.activeListenerCount
          ? activeListenerCount
          : fallback.activeListenerCount,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'urn': urn,
    'domain': domain,
    'slug': slug,
    'title': title,
    'subtitle': subtitle,
    'caption': caption,
    'description': description,
    'artwork_url': artworkUrl,
    'image_url': imageUrl,
    'banner_url': bannerUrl,
    'duration_seconds': durationSeconds,
    'release_date': releaseDate,
    'genres': genres,
    'creators': [for (final creator in creators) creator.toJson()],
    'external_links': [for (final link in externalLinks) link.toJson()],
    'artist': artist?.toJson(),
    'tracks': [for (final track in tracks) track.toJson()],
    'albums': [for (final album in albums) album.toJson()],
    'release_group_count': releaseGroupCount,
    'bio': bio,
    'bio_source': bioSource,
    'share_url': shareUrl,
    'scrobble_count': scrobbleCount,
    'active_listener_count': activeListenerCount,
  };

  factory PulsarEntityMetadata.fromJson(Map<String, dynamic> json) =>
      PulsarEntityMetadata(
        id: json['id']?.toString(),
        urn: json['urn'] as String?,
        domain: json['domain'] as String? ?? 'music',
        slug: json['slug'] as String?,
        title: json['title'] as String? ?? '',
        subtitle: json['subtitle'] as String?,
        caption: json['caption'] as String?,
        description: json['description'] as String?,
        artworkUrl: json['artwork_url'] as String?,
        imageUrl: json['image_url'] as String?,
        bannerUrl: json['banner_url'] as String?,
        durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
        releaseDate: json['release_date'] as String?,
        genres: ((json['genres'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
        creators: PulsarCreatorCredit.listOf(json['creators']),
        externalLinks: PulsarExternalLink.listOf(json['external_links']),
        artist: switch (json['artist']) {
          final Map<String, dynamic> profile => PulsarArtistProfile.fromJson(
            profile,
          ),
          final Map profile => PulsarArtistProfile.fromJson(
            Map<String, dynamic>.from(profile),
          ),
          _ => null,
        },
        tracks: ((json['tracks'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PulsarAlbumTrack.fromJson)
            .toList(),
        albums: ((json['albums'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PulsarAlbumSummary.fromJson)
            .toList(),
        releaseGroupCount: (json['release_group_count'] as num?)?.toInt() ?? 0,
        bio: json['bio'] as String?,
        bioSource: json['bio_source'] as String?,
        shareUrl: json['share_url'] as String?,
        scrobbleCount: (json['scrobble_count'] as num?)?.toInt() ?? 0,
        activeListenerCount:
            (json['active_listener_count'] as num?)?.toInt() ?? 0,
      );
}
