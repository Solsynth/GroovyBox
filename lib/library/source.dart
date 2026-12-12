import 'package:easy_localization/easy_localization.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'apple_adapter.dart';
import 'http_cache.dart';
import 'jellyfin_adapter.dart';
import 'local_adapter.dart';
import 'lyrics.dart';
import 'models.dart';
import 'provider_options.dart';
import 'subsonic_adapter.dart';
import 'netease_adapter.dart';
import 'ytmusic_adapter.dart';
import 'plugins/plugin_adapter.dart';
import 'plugins/plugin_host.dart';
import 'plugins/plugin_source.dart';
import 'plugins/plugin_schema.dart';

/// The kinds of library GroovyBox can talk to.
enum LibraryKind {
  netease('libraryKindNetease', 'libraryAddressNetease'),
  subsonic('libraryKindSubsonic', 'libraryAddressSubsonic'),
  jellyfin('libraryKindJellyfin', 'libraryAddressJellyfin'),

  /// Apple Music: the account comes from the system, so there is no address
  /// or password to ask for and the setup form shows one button.
  appleMusic('libraryKindAppleMusic', ''),

  /// YouTube Music: talks directly to InnerTube (guest or signed-in cookie),
  /// so there is no server address to ask for.
  youtubeMusic('libraryKindYoutubeMusic', ''),

  /// Files this device owns. A local library is a stored connection like any
  /// other, but it has a folder instead of a server; [LocalAdapter] is its
  /// setup form and `localLibrariesProvider` builds the source with the
  /// database.
  local('libraryKindLocal', ''),

  /// A source implemented by an installed JS plugin. [SourceConfig.baseUrl] is
  /// the plugin's manifest id and [SourceConfig.auth]'s `providerId` names
  /// which provider of that plugin this connection is — which is why this kind
  /// has no entry in [libraryAdapters]: the plugin is a per-config fact, not a
  /// per-kind one.
  plugin('libraryKindPlugin', 'libraryAddressPlugin');

  const LibraryKind(this.labelKey, this.addressHintKey);

  /// Translation keys, resolved on read: the enum is `const`, so the name and
  /// placeholder cannot be translated at definition time.
  final String labelKey;
  final String addressHintKey;

  /// Shown in the setup picker and settings rows.
  String get label => labelKey.tr();

  /// A small mark for this kind, where the name would be too long: the
  /// now-playing line names a track, and a whole library name beside it costs
  /// space the title needs.
  ///
  /// Null for a kind with no mark of its own: a self-hosted server is named,
  /// because two servers called "music" are told apart by their name and not
  /// by a glyph.
  IconData? get mark => switch (this) {
    // The icon set has no Apple mark; the music note is the app's
    // own mark for an account-backed library.
    LibraryKind.appleMusic => Symbols.cloud_rounded,
    LibraryKind.youtubeMusic => Symbols.play_circle_rounded,
    LibraryKind.local => Symbols.smartphone_rounded,
    LibraryKind.plugin => Symbols.extension_rounded,
    LibraryKind.netease || LibraryKind.subsonic || LibraryKind.jellyfin => null,
  };

  /// The glyph beside this kind's name in the setup menu.
  ///
  /// Unlike [mark] this is always set: inside a menu every row has room for a
  /// small symbol, and a row with an icon next to one without reads as a
  /// rendering bug rather than as a distinction.
  IconData get pickerIcon => switch (this) {
    LibraryKind.netease => Symbols.music_note_rounded,
    LibraryKind.subsonic => Symbols.dns_rounded,
    LibraryKind.jellyfin => Symbols.movie_rounded,
    LibraryKind.appleMusic => Symbols.cloud_rounded,
    LibraryKind.youtubeMusic => Symbols.play_circle_rounded,
    LibraryKind.local => Symbols.smartphone_rounded,
    LibraryKind.plugin => Symbols.extension_rounded,
  };

  /// The provider's own mark, shipped with the app.
  ///
  /// A brand mark beats a generic Material symbol wherever the provider is
  /// named: the setup menu, the connected-library rows and the source filter.
  /// [pickerIcon] stays the fallback for a platform or a theme where the asset
  /// cannot be drawn, and for [LibraryKind.plugin], whose icon belongs to the
  /// installed plugin rather than to the kind.
  String? get iconAsset => switch (this) {
    LibraryKind.netease => 'assets/images/providers/netease.svg',
    LibraryKind.subsonic => 'assets/images/providers/subsonic.svg',
    LibraryKind.jellyfin => 'assets/images/providers/jellyfin.svg',
    LibraryKind.appleMusic => 'assets/images/providers/apple-music.svg',
    LibraryKind.youtubeMusic => 'assets/images/providers/youtube-music.svg',
    LibraryKind.local => 'assets/images/providers/local.svg',
    LibraryKind.plugin => null,
  };

  /// Setup field placeholder.
  String get addressHint => addressHintKey.tr();
}

/// A persisted library connection.
///
/// [auth] keys are adapter-specific:
///   subsonic: username, token, salt
///   jellyfin: username, userId, accessToken
class SourceConfig {
  /// Stable instance id, e.g. `'jellyfin-m1k2j3'`.
  final String id;
  final LibraryKind kind;
  final String baseUrl;
  final String displayName;
  final Map<String, String> auth;

  /// Per-connection settings the provider declared (playback engine, region,
  /// etc.). Keys are provider-owned; values are strings so a config survives
  /// the database, a backup and a plugin boundary unchanged.
  final Map<String, String> options;

  /// Whether this connection reaches one catalog whose item ids are global.
  ///
  /// A plugin provider declares it in its manifest; the host persists it so
  /// Library Sync can name the library even when the plugin is not installed
  /// or has not finished loading. Built-in kinds that are streaming services
  /// are recognised by [LibraryKind] instead.
  final bool streaming;

  const SourceConfig({
    required this.id,
    required this.kind,
    required this.baseUrl,
    required this.displayName,
    this.auth = const {},
    this.options = const {},
    this.streaming = false,
  });

  SourceConfig copyWith({
    String? displayName,
    String? baseUrl,
    Map<String, String>? auth,
    Map<String, String>? options,
    bool? streaming,
  }) => SourceConfig(
    id: id,
    kind: kind,
    baseUrl: baseUrl ?? this.baseUrl,
    displayName: displayName ?? this.displayName,
    auth: auth ?? this.auth,
    options: options ?? this.options,
    streaming: streaming ?? this.streaming,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'baseUrl': baseUrl,
    'displayName': displayName,
    'auth': auth,
    if (options.isNotEmpty) 'options': options,
    if (streaming) 'streaming': true,
  };

  /// Returns null for a record that is not a map or names a kind this build
  /// does not know (e.g. a config written by a newer version).
  static SourceConfig? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = LibraryKind.values
        .where((kind) => kind.name == raw['kind'])
        .firstOrNull;
    final id = raw['id'];
    final baseUrl = raw['baseUrl'];
    if (kind == null || id is! String || baseUrl is! String) return null;
    final auth = raw['auth'];
    final options = raw['options'];
    return SourceConfig(
      id: id,
      kind: kind,
      baseUrl: baseUrl,
      displayName: raw['displayName'] is String
          ? raw['displayName'] as String
          : baseUrl,
      auth: auth is Map
          ? {for (final entry in auth.entries) '${entry.key}': '${entry.value}'}
          : const {},
      options: options is Map
          ? {
              for (final entry in options.entries)
                '${entry.key}': '${entry.value}',
            }
          : const {},
      streaming: raw['streaming'] == true,
    );
  }
}

/// Whether [config] reaches a streaming service with one global catalogue.
///
/// Built-in account-backed kinds are streaming by kind. A plugin provider
/// declares it in its manifest, and [SourceConfig.streaming] keeps that
/// declaration even when the plugin is not installed; the live provider is
/// the fallback for configs written before the flag was stored. A self-hosted
/// server or local folder is not streaming: its catalogue is what it owns.
bool isStreamingConfig(SourceConfig config) {
  if (config.streaming) return true;
  if (kStreamingSourceKinds.contains(config.kind.name)) return true;
  if (config.kind != LibraryKind.plugin) return false;
  final providerId = config.auth['providerId'] ?? '';
  // The app's own plugin-shaped declarations are streaming even when the
  // stored flag predates the field or the plugin is not installed.
  if (builtinStreamingProviderKeys.containsKey(
    '${config.baseUrl}/$providerId',
  )) {
    return true;
  }
  final providers = PluginHost.instance?.providers;
  if (providers == null) return false;
  for (final provider in providers) {
    if (provider.pluginId == config.baseUrl &&
        provider.providerId == providerId) {
      return provider.streaming;
    }
  }
  return false;
}

/// The streaming service [config] belongs to, or null for a server/local.
///
/// Every account of one service shares its catalogue, so it shares this key;
/// two different services never do. An automatic lookup uses it to stay
/// inside the service its metadata came from.
String? streamingServiceKeyOfConfig(SourceConfig config) {
  if (!isStreamingConfig(config)) return null;
  if (config.kind != LibraryKind.plugin) return config.kind.name;
  final providerId = config.auth['providerId'] ?? '';
  return builtinStreamingProviderKeys['${config.baseUrl}/$providerId'] ??
      PluginHost.syncSourceIdFor(config.baseUrl, providerId);
}

/// The streaming service [source] belongs to, or null for a server/local.
String? streamingServiceKeyOfSource(LibrarySource source) =>
    streamingServiceKeyOfConfig(source.config);

/// The streaming service a lookup started from [sourceId] must stay inside.
///
/// Null means the origin is a self-hosted server, a local library, or a
/// source this build cannot identify: those may look anywhere. A streaming
/// service whose connection is gone is still recognised by the built-in
/// prefix, because its ids stay global.
String? lookupStreamingScope(
  String sourceId,
  Map<String, LibrarySource> sources,
) {
  final source = sources[sourceId];
  if (source != null) return streamingServiceKeyOfSource(source);
  return isStreamingSourceId(sourceId) ? syncSourceIdOf(sourceId) : null;
}

/// Whether an automatic lookup in [scope] may ask [candidate].
///
/// A streaming origin only asks its own service: another service's row is not
/// a copy of the same recording, and auto-matching across them picked the
/// wrong master (or a cover) as "the same song". A server/local origin has no
/// service to stay inside and may ask everything. The user can still choose a
/// copy from anywhere by hand.
bool lookupAllowsSource(LibrarySource candidate, {String? scope}) =>
    scope == null || streamingServiceKeyOfSource(candidate) == scope;

/// One connected library: every read the app performs, in neutral models.
///
/// An abstract class rather than a pure interface so [id], [kind] and
/// [displayName] come from [config] instead of being repeated per adapter.
abstract class LibrarySource {
  SourceConfig get config;

  String get id => config.id;

  LibraryKind get kind => config.kind;

  String get displayName => config.displayName;

  /// A name to show in the now-playing line instead of the kind's mark, when
  /// this source's playback differs from the kind's default — an Apple Music
  /// account signed in through MusicKit JS is the case this exists for.
  ///
  /// Null means the kind's own mark (or name, for a kind without one) is the
  /// right label.
  String? get playSourceLabel => null;

  /// The provider's mark, when this source has one of its own.
  ///
  /// A built-in source borrows its kind's shipped asset; a plugin overrides
  /// [iconSvg] instead, with the SVG its manifest declared. The two are
  /// separate because one is an asset the app owns and the other is text the
  /// plugin supplied.
  String? get iconAsset => kind.iconAsset;

  /// A plugin provider's own SVG, already read from its install folder.
  ///
  /// Null for a built-in source, and for a plugin that declares no icon: the
  /// caller then falls back to [LibraryKind.pickerIcon].
  String? get iconSvg => null;

  /// The per-connection settings this source exposes, with the current values
  /// in [SourceConfig.options].
  ///
  /// A built-in source answers from its adapter's declaration; a plugin from
  /// its manifest. Empty means the source has nothing to configure.
  List<ProviderOption> get optionDefinitions => const [];

  /// The address shown next to a source in Settings. Empty when there is
  /// nothing to show: an Apple Music account has no server address.
  String get addressLabel => config.baseUrl;

  /// Everything that identifies this library, in one line, for a tooltip:
  /// the kind, and the host it lives at when it has one.
  ///
  /// Two Jellyfin installs are told apart by their address, so the name alone
  /// is not the identity; a hover is where that fits without costing the row
  /// its width.
  String get identityLabel {
    final address = addressLabel;
    if (address.isEmpty) return displayName;
    final host = Uri.tryParse(address)?.host ?? address;
    return host.isEmpty ? displayName : '${kind.label} · $host';
  }

  Future<List<LibraryAlbum>> recentlyAdded({int limit});
  Future<List<LibraryAlbum>> albums({int limit, int offset});
  Future<LibraryAlbum?> album(String albumId);
  Future<List<LibrarySong>> albumSongs(String albumId);
  Future<List<LibraryArtist>> artists();
  Future<List<LibraryAlbum>> artistAlbums(String artistId);
  Future<List<LibraryPlaylist>> playlists();
  Future<List<LibrarySong>> playlistSongs(String playlistId);

  /// Everything [query] matches among what this library **holds**: the
  /// account's own playlists, favourites and albums, plus the device's files.
  ///
  /// Never the store's wider catalogue: a provider whose search endpoint
  /// answers the whole cloud (NetEase's `/cloudsearch`) would otherwise offer
  /// rows the user cannot play and never added, and an "in your library"
  /// section full of them is a lie. The wide question is
  /// [CatalogueSource.searchCatalogue], and only the callers that mean it —
  /// playback's fallback, a cloud playlist naming a track — ask it.
  Future<List<LibrarySong>> search(String query, {int limit});

  /// What this library holds whose **artist or album** matches [query].
  ///
  /// The same holdings question as [search], asked about the two groups a
  /// track list cannot answer: a reader looking for an act wants the act, not
  /// nine of their songs. Answered from the library's own lists where the
  /// service offers a search for them, from [artists] and [albums] where it
  /// does not — a server's `search3` names all three kinds in one request.
  ///
  /// Defaults to a case-insensitive filter over the library's own lists, so a
  /// source with nothing special to say still answers.
  Future<LibraryGroups> searchGroups(String query, {int limit = 20}) async {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) return const LibraryGroups();
    bool matches(String? value) =>
        value != null && value.toLowerCase().contains(term);
    final artists = await this.artists();
    final albums = await this.albums(limit: 200, offset: 0);
    return LibraryGroups(
      artists: [
        for (final artist in artists)
          if (matches(artist.name)) artist,
      ].take(limit).toList(),
      albums: [
        for (final album in albums)
          if (matches(album.name) || matches(album.artist)) album,
      ].take(limit).toList(),
    );
  }

  Future<List<LibrarySong>> randomSongs({int size});

  /// Lyrics for [song], synced when the server has a timed version.
  ///
  /// Never throws for "this song has none": an empty [Lyrics] is the answer.
  /// A network failure does throw, so a caller can tell "no lyrics" from
  /// "could not ask".
  Future<Lyrics> lyrics(LibrarySong song);
  Uri streamUri(LibrarySong song);

  /// Extra headers the stream server requires (a `Referer`, a `Range` gate).
  ///
  /// Empty when the URL plays bare, which is every built-in source. A provider
  /// whose CDN refuses requests without one answers from what it already
  /// learned when the URL was resolved: this is asked *after* that, when the
  /// stream is opened, and it cannot perform a request of its own.
  Map<String, String> streamHeaders(LibrarySong song) => const {};
  Uri? artworkUri(String? artId, {int size});
}

/// A library whose items cannot be streamed: the platform's own player takes
/// the item instead.
///
/// Apple Music is the case this exists for. Reading it and playing it are
/// different questions — the API answers with plain HTTP, while the sound
/// comes from `ApplicationMusicPlayer` — so the split is below [LibrarySource]
/// and every caller asks the capability, never the kind.
abstract interface class PlatformPlayedSource implements LibrarySource {
  /// The resource the platform player starts this item from.
  ///
  /// The player needs the item in its own shape, which is not the neutral
  /// model: a library song and a radio station are resolved differently.
  Map<String, dynamic> platformResource(LibrarySong song);

  /// A usable artwork template for [song], when the platform player only
  /// reported a handle the app cannot load.
  ///
  /// A station's generated tracks report `musicKit://artwork/...`, which the
  /// system player reads from its own cache and nothing else can. This asks
  /// the source to turn what it knows about the item into a real image URL;
  /// null means the app has no way to draw it.
  Future<String?> artworkTemplate(LibrarySong song);

  /// What the source can still say about [song], when the platform player
  /// named it by title alone.
  ///
  /// The player reports a generated track — a station's — and a queue item
  /// resolved by id with little more than a title; the store is what knows the
  /// recording behind that id, including the artist and album pages its ids
  /// open. One read per item, cached by the source. Null when the source has
  /// nothing to add, or knows no id to ask about.
  Future<LibrarySong?> describe(LibrarySong song);

  /// The kind the platform player resolves [song] as (`'songs'`,
  /// `'stations'`). A queue is all of one kind, so this is asked of its first
  /// item.
  ///
  /// Part of the contract rather than defaulted: a source that hands the
  /// platform player items of a new kind must say so, and a silent default
  /// would make it play the wrong collection instead of failing.
  String platformItemType(LibrarySong song);

  /// The storefront the platform player should resolve queue items against.
  ///
  /// MusicKit JS defaults to `us` until a storefront is resolved, so a queue
  /// built from an account in another region fails to resolve its items unless
  /// the source names the storefront its ids came from. Null leaves the choice
  /// to the platform.
  Future<String?> platformStorefront() async => null;
}

/// A library whose tracks can be marked as favourites.
///
/// Every service the app speaks to has this: Subsonic stars a song, Jellyfin
/// sets `IsFavorite`, Apple Music writes a rating. It used to live inside
/// [ExtendableSource], which is a *store* capability — so a Subsonic server,
/// which has no store, silently lost the heart on the player page even though
/// it could have answered. The two are separate questions: what the account
/// can remember, and what the catalogue can sell.
abstract interface class RatedSource implements LibrarySource {
  /// Whether the account has favourited [song].
  ///
  /// A favourite is the account's own opinion, not the library's: it is the
  /// value the service's own app shows, so it stays in step when the count
  /// changes elsewhere. A source that cannot answer says false rather than
  /// throwing — the tap is what reports a failure.
  Future<bool> isFavourite(LibrarySong song);

  /// Sets or clears [song]'s favourite. A write, so it is never done by a
  /// read or a play. Throws [LibraryException] when the service refuses it.
  Future<void> setFavourite(LibrarySong song, {required bool value});

  /// Every track the account has favourited, as this source describes them.
  ///
  /// This is the import half of the capability: Solar Network is where the
  /// app keeps its own hearts, so a provider whose account already has them
  /// (Apple Music's ratings, a Navidrome server's stars) must be able to hand
  /// them over in one read rather than one `isFavourite` call per track.
  /// Throws [LibraryException] when the service refuses the read.
  Future<List<LibrarySong>> favouriteSongs();
}

/// A library that can name tracks like [song], from its own service.
///
/// The capability behind the endless queue: when a queue runs out, the
/// provider that served the last track is asked what to play after it, and it
/// answers from its own catalogue rather than a random draw. Every kind the
/// app speaks to has a version of this — a Subsonic server's
/// `getSimilarSongs2`, a Jellyfin item's `/Similar`, NetEase's
/// `/simi/song`, an Apple account's genre station — so the queue sounds like
/// the track it followed instead of like the library's whole shelf.
///
/// Optional on purpose: a source without it (a plugin that only lists files)
/// simply contributes nothing, and the queue falls back to the shuffle.
abstract interface class SimilarSource implements LibrarySource {
  /// Tracks [song] should lead into, in the service's own relevance order.
  ///
  /// [limit] is a ceiling, not a promise: a service that knows only five
  /// neighbours answers five. The seed itself is filtered out by the caller,
  /// so a service that echoes it back is harmless.
  Future<List<LibrarySong>> similarSongs(LibrarySong song, {int limit = 30});
}

/// A library that can turn a set of chosen tracks into an endless station.
///
/// The capability behind "Create Station": the user names the music, and the
/// service answers with a run that keeps going from there. Apple Music is the
/// case this exists for — its station endpoint takes the seeds and returns a
/// station the platform player resolves itself, so the app never has to know
/// the generated order.
///
/// A station is represented as a [LibrarySong] with `isRadio` set, exactly
/// like the stations a source already lists on its landing shelves. The
/// caller queues that one row and the platform player runs it.
abstract interface class StationSource implements LibrarySource {
  /// Builds a station from [seeds], all belonging to this source.
  ///
  /// The caller filters radio rows and widens the seed set; this method only
  /// has to answer with the station, or throw [LibraryException] when the
  /// service refuses to build one.
  Future<LibrarySong> createStation(List<LibrarySong> seeds);
}

/// A server library whose whole catalogue can be enumerated, for the
/// "download the library" action.
///
/// An account-backed store has no such list: what the account holds is one
/// question, what the store sells is another, and downloading both is not a
/// thing a person asks for. A Subsonic or Jellyfin server, by contrast, *is*
/// the shelf, so its albums can be walked and every track queued.
abstract interface class WholeLibrarySource implements LibrarySource {
  /// The library's tracks, album by album, in the server's browse order.
  ///
  /// A stream because a large library is many requests: the caller queues each
  /// batch while the next album is read, instead of holding the whole
  /// catalogue in memory and showing nothing until the last one.
  Stream<List<LibrarySong>> allSongBatches();
}

/// A library whose search can reach past what the account holds.
///
/// A server's library and its search are the same set: a Subsonic `search3`
/// only answers the files the server carries, which is exactly what the user
/// connected it for. A cloud account is the other shape — NetEase's
/// `/cloudsearch` answers the whole service, so its hits include tracks the
/// user never added and may not be able to play at all. Asking the two the
/// same question is what made "In your libraries" list strangers.
///
/// This capability is the wide question, asked only where "find this exact
/// recording somewhere I can play it from" is the point: playback's fallback
/// through `findCopies`, and resolving a track a cloud playlist names. The
/// library search a page shows does not read it.
abstract interface class CatalogueSource implements LibrarySource {
  /// Everything [query] matches in the service's catalogue, held or not.
  Future<List<LibrarySong>> searchCatalogue(String query, {int limit});
}

/// A stream URL that has to be fetched before it exists.
///
/// Subsonic and Jellyfin answer [LibrarySource.streamUri] from the item they
/// already described; a provider that mints per-request playback URLs has to
/// be *asked* first. The transport awaits this when the source has it and
/// falls back to the plain URL when it does not, so adding a minting provider
/// touches nothing but the source itself.
abstract interface class ResolvedStreamSource implements LibrarySource {
  /// The playback URL for [song], resolved now.
  ///
  /// Minted URLs expire, so implementations cache against their own TTL.
  /// Throws [LibraryException] when the provider refuses the track (no
  /// entitlement, or the region has no licence).
  Future<Uri> resolveStreamUri(LibrarySong song);
}

/// A video stream resolved for the player's video mode.
///
/// The URL must carry its own audio, because the video surface plays it as one
/// media item: a DASH video-only URL would leave the picture silent.
class ResolvedVideoStream {
  final Uri uri;
  final Map<String, String> headers;

  /// The stream's own width-over-height ratio, when the source knows it.
  final double? aspectRatio;

  const ResolvedVideoStream(
    this.uri, {
    this.headers = const {},
    this.aspectRatio,
  });
}

/// A library whose tracks can also be watched, not only heard.
///
/// The audio URL and the video URL are separate on purpose: the app streams
/// audio through libmpv all day, while video mode uses the platform's own
/// video surface (and may be unavailable on a platform). A source that has no
/// video for [song] answers null; the player then shows no video control.
abstract interface class VideoStreamSource implements LibrarySource {
  /// A playable audio+video URL for [song], or null when this item has no
  /// video. Throws [LibraryException] when it has one but cannot be resolved.
  Future<ResolvedVideoStream?> resolveVideoStream(LibrarySong song);
}

/// A library backed by a store the user can browse and add from.
///
/// Apple Music's account library is a subset of a much larger catalog: the
/// app could only show what was already added. This capability is the other
/// half — search what the store has, and put a result into the account's
/// library so it becomes playable like everything else.
///
/// Adding is a *write*: it changes the user's account, so it is never done
/// implicitly by a read or a play.
///
/// A store always answers the wide question too: what it sells is the set
/// [CatalogueSource.searchCatalogue] reads, and [searchCatalog] is the same
/// search shaped for the page that offers adds.
abstract interface class ExtendableSource
    implements RatedSource, CatalogueSource {
  /// Search the store, not just the account. [limit] is per kind.
  Future<CatalogSearch> searchCatalog(String query, {int limit});

  /// Adds the catalog items [ids] to the account's library.
  ///
  /// Returns how many the store accepted. Throws [LibraryException] when the
  /// account cannot add (no subscription, or a token that lost its write
  /// scope).
  Future<int> addToLibrary(CatalogKind kind, List<String> ids);

  /// Puts [song] into one of the account's own [playlist]s.
  ///
  /// Only a playlist the account owns can be edited, so the picker offers the
  /// ones [editablePlaylists] returns. Throws [LibraryException] when the
  /// store refuses the write.
  Future<void> addToPlaylist(LibraryPlaylist playlist, LibrarySong song);

  /// The account's playlists it can still add to, in the order the account
  /// lists them. The favourites mix is excluded by the service itself, so
  /// this filter is the only thing that keeps the picker honest.
  Future<List<LibraryPlaylist>> editablePlaylists();
}

/// What a store search found, in the app's own models.
///
/// Songs and albums come back as the same shapes the library reads return, so
/// a result row is the row the rest of the app already knows how to draw.
class CatalogSearch {
  final List<LibrarySong> songs;
  final List<LibraryAlbum> albums;
  final List<LibraryPlaylist> playlists;

  const CatalogSearch({
    this.songs = const [],
    this.albums = const [],
    this.playlists = const [],
  });

  bool get isEmpty => songs.isEmpty && albums.isEmpty && playlists.isEmpty;

  CatalogSearch merge(CatalogSearch other) => CatalogSearch(
    songs: [...songs, ...other.songs],
    albums: [...albums, ...other.albums],
    playlists: [...playlists, ...other.playlists],
  );
}

/// The kinds a library can hold, as a store search names them.
enum CatalogKind { songs, albums, playlists }

/// A library that curates its landing page itself.
///
/// Only an account-backed service has anything to say here: a server's
/// landing shelves are the app's merged reads, while Apple Music has personal
/// mixes and station suggestions no other provider has a word for.
abstract interface class CuratedSource implements LibrarySource {
  /// The shelves this source wants on the landing page, in display order.
  Future<List<LandingShelf>> landingShelves();

  /// What the source wants to say about itself where its connection is
  /// managed: who is signed in, and how many tracks the account holds. Null
  /// when there is nothing to say.
  Future<LibraryDigest?> digest();
}

/// The per-kind entry point: turns credentials into a stored config and turns
/// a stored config back into a [LibrarySource].
abstract interface class LibraryAdapter {
  LibraryKind get kind;

  /// Round-trips credentials against the server and returns a ready-to-store
  /// config. Throws [LibraryException] on bad address, bad credentials or an
  /// unreachable host. Used by both "Test connection" and "Connect".
  ///
  /// An empty [SourceConfig.displayName] means "use the server host".
  Future<SourceConfig> connect({
    required String baseUrl,
    required String username,
    required String password,
  });

  /// Cheap, offline: builds the source object from a stored config.
  ///
  /// [cache] is the device's response cache. A source that takes it answers
  /// its reads from disk when the network is gone; one that does not (a test
  /// double, an adapter with nothing to cache) ignores it.
  LibrarySource sourceFor(SourceConfig config, {ResponseCache? cache});

  /// Whether this platform can run the adapter at all.
  ///
  /// A provider whose backend is missing from this platform is hidden from
  /// the setup picker rather than offered as a connection that can only fail.
  bool get isAvailable => true;

  /// Whether this adapter's form takes an address, a username and a password.
  ///
  /// Apple Music signs in through the system, so the setup screen hides the
  /// three fields instead of showing inputs it would ignore.
  bool get needsCredentials => true;
}

/// A login that cannot be typed into a form: it runs as a sequence the user
/// follows (scan a QR code, confirm on the phone, wait for the poll to say
/// yes) rather than a single credential check.
///
/// The setup screen renders the steps this capability yields and never asks
/// the adapter's kind, so the next interactive provider plugs in without a
/// special case. [connect] stays the contract for an adapter whose login is
/// one synchronous call with an address and a secret.
abstract interface class InteractiveLoginAdapter implements LibraryAdapter {
  /// Whether this connection actually signs in through [loginSteps].
  ///
  /// A plugin adapter implements this interface for every provider so the
  /// setup page has one type to cast, but only a QR provider answers true.
  /// NetEase, whose login is always a scan, keeps the default.
  bool get usesInteractiveLogin => true;

  /// The login steps, in display order.
  ///
  /// Each step is one of the shapes [LoginStep] names. The screen walks the
  /// list once and redraws as the stream updates the last step's state.
  List<LoginStep> loginSteps(String baseUrl);

  /// Completes the login and returns the config to store, or throws
  /// [LibraryException] when the user aborted or the service refused.
  Future<SourceConfig> completeLogin(String baseUrl, List<LoginStep> steps);
}

/// A provider whose sign-in form is declared rather than fixed in code.
///
/// A plugin declares its login in its manifest (`credentials`, `token`,
/// `cookie` or a `webview` page and the cookies that prove the sign-in
/// finished). The setup page and a connected library's own page render those
/// fields from this interface, so a new provider needs no screen change.
abstract interface class DeclaredSignInAdapter implements LibraryAdapter {
  /// What the provider asks for.
  ProviderAuthType get authType;

  /// The typed inputs for a credentials, token or cookie login.
  List<ProviderAuthField> get authFields;

  /// An explanation shown above the form; empty when there is none.
  String get authNote;

  /// The key a user-typed server address is stored under, if this provider
  /// needs one. Null for a provider that talks to a fixed service.
  String? get authAddressKey;

  String get authAddressLabel;
  String get authAddressHint;

  /// Connects from values keyed by [ProviderAuthField.key].
  Future<SourceConfig> connectWithFields({
    required String baseUrl,
    required Map<String, String> values,
  });

  /// Opens the provider's own page and returns the signed-in config, or null
  /// when the user closed the sheet.
  Future<SourceConfig?> connectWithWebView({String baseUrl = ''});
}

/// A connection that can re-run a native WebView sign-in.
///
/// Separate from [DeclaredSignInAdapter] because YouTube Music has done this
/// since before plugins could: the library page offers the same button
/// wherever the capability exists, without naming a concrete adapter.
abstract interface class WebSignInAdapter implements LibraryAdapter {
  bool get supportsWebSignIn;

  Future<SourceConfig?> connectViaWebView({String baseUrl = ''});
}

/// One interactive login step.
///
/// A step is declarative on purpose: the screen draws a spinner, a QR image
/// or a text prompt from the shape alone, and the adapter stays free to
/// reorder or extend steps without the screen learning about them.
sealed class LoginStep {
  const LoginStep();

  /// Stable identity within one adapter's step list.
  String get id;

  /// What the step asks of the user, already localized by the adapter (the
  /// adapter knows the service's own vocabulary; the screen only draws).
  String get prompt;
}

/// A step that shows a QR code and watches it being scanned.
///
/// The adapter owns the state the code is minted against (a unikey, a
/// session), so [prepare] produces the code and [poll] watches it. The screen
/// only draws what it is handed: it never learns a service's vocabulary.
class QrLoginStep extends LoginStep {
  @override
  final String id;
  @override
  final String prompt;

  /// Mints the code and returns it: a `data:` URL for an image the adapter
  /// has already rendered. Throws [LibraryException] when the service
  /// refuses.
  final Future<String> Function() prepare;

  /// Polls the service for the scan state. Yields `800` (expired), `801`
  /// (waiting), `802` (scanned, awaiting confirm) and `803` (authorized).
  /// Done when it yields 803, or throws when it yields 800.
  final Stream<int> Function() poll;

  const QrLoginStep({
    required this.id,
    required this.prompt,
    required this.prepare,
    required this.poll,
  });
}

/// A step that only reports progress while the adapter works.
class BusyLoginStep extends LoginStep {
  @override
  final String id;
  @override
  final String prompt;
  const BusyLoginStep({required this.id, required this.prompt});
}

/// A cloud service that works anonymously or with an optional session cookie
/// (no server address or username/password form).
///
/// The setup screen shows [setupNote] and an optional cookie input; leaving
/// it blank connects as a guest, while pasting a cookie signs into the
/// account.
abstract interface class OptionalCookieAdapter implements LibraryAdapter {
  /// Explains what works without signing in and how to optionally sign in.
  String get setupNote;

  /// Label for the optional cookie field.
  String get cookieFieldLabel;

  /// Placeholder for the optional cookie field.
  String get cookieFieldHint;
}

/// A provider that exposes per-connection settings.
///
/// The setup screen renders [options] from the same shapes a plugin declares
/// in its manifest, and stores the chosen values in [SourceConfig.options].
/// A source reads them back through its own [SourceConfig]; a plugin also
/// receives them as `__groovybox_config__.options`.
abstract interface class ConfigurableAdapter implements LibraryAdapter {
  /// The settings this provider offers, in display order.
  List<ProviderOption> get options;
}

/// One adapter per kind.
final Map<LibraryKind, LibraryAdapter> libraryAdapters = {
  LibraryKind.subsonic: SubsonicAdapter(),
  LibraryKind.jellyfin: JellyfinAdapter(),
  LibraryKind.netease: NeteaseAdapter(),
  LibraryKind.youtubeMusic: YoutubeMusicAdapter(),
  LibraryKind.appleMusic: AppleMusicAdapter(),
  LibraryKind.local: const LocalAdapter(),
};

/// Kinds that are now offered through the plugin picker instead of the
/// built-in one.
///
/// Their adapters stay in [libraryAdapters] for two jobs: a stored config from
/// before the move still resolves, and the plugin declaration delegates to the
/// same code. The picker enumerates the declarations, so a new connection is
/// stored as [LibraryKind.plugin] with the same auth inside.
const pluginProvidedKinds = {LibraryKind.netease, LibraryKind.youtubeMusic};

/// The built-in streaming providers the plugin picker offers, keyed by
/// `pluginId/providerId`, and the built-in service key each stands for.
///
/// Their connections are stored as [LibraryKind.plugin] but must share the
/// built-in kind's Library Sync mirror, or an old typed connection and a new
/// plugin-shaped one would look like two services.
const builtinStreamingProviderKeys = {
  'dev.groovybox.netease/netease': 'netease',
  'dev.groovybox.youtube-music/youtube-music': 'youtubeMusic',
};

/// The app's own plugin-shaped declarations for [pluginProvidedKinds].
///
/// A function rather than a constant because the labels are translated, and a
/// language switch has to reach the picker without a restart.
List<PluginProvider> builtinPluginProviders() => [
  PluginProvider(
    pluginId: 'dev.groovybox.netease',
    providerId: 'netease',
    name: LibraryKind.netease.label,
    version: 'built-in',
    builtinKind: LibraryKind.netease.name,
    functions: const {},
    streaming: true,
    auth: PluginAuth(
      type: ProviderAuthType.qr,
      addressKey: 'bridge',
      addressLabel: 'setupServerAddress',
      addressHint: LibraryKind.netease.addressHintKey,
      prompt: 'setupNeteaseScanQr',
    ),
  ),
  PluginProvider(
    pluginId: 'dev.groovybox.youtube-music',
    providerId: 'youtube-music',
    name: LibraryKind.youtubeMusic.label,
    version: 'built-in',
    builtinKind: LibraryKind.youtubeMusic.name,
    functions: const {},
    streaming: true,
    auth: const PluginAuth(
      type: ProviderAuthType.webView,
      webUrl: 'https://music.youtube.com',
      targetHost: 'music.youtube.com',
      requiredCookies: ['SAPISID', '__Secure-3PAPISID'],
      cookieName: 'cookie',
      note: 'setupYoutubeMusicNote',
      fields: [
        ProviderAuthField(
          key: 'cookie',
          label: 'setupYoutubeMusicCookieLabel',
          hint: 'setupYoutubeMusicCookieHint',
        ),
      ],
    ),
  ),
];

/// Every plugin declaration this build can offer, installed plugins first.
///
/// A JS plugin that names the same `pluginId/providerId` as one of the app's
/// built-in declarations shadows it. That is what makes moving a provider into
/// `plugins/` a real extraction: the installed implementation serves both new
/// connections and every stored config, while the declaration stays as a
/// fallback for a device that has not installed the plugin yet.
List<PluginProvider> pluginProvidersWithBuiltins(
  Iterable<PluginProvider> installed,
) {
  final installedKeys = {
    for (final provider in installed)
      '${provider.pluginId}/${provider.providerId}',
  };
  return [
    ...installed,
    for (final provider in builtinPluginProviders())
      if (!installedKeys.contains(
        '${provider.pluginId}/${provider.providerId}',
      ))
        provider,
  ];
}

/// One row of the setup picker: a built-in kind, or a provider an installed
/// plugin contributes.
///
/// One sealed type rather than two dropdowns, because the choice is a single
/// question — "which library am I adding" — and a plugin's provider answers it
/// exactly as a Subsonic server does.
sealed class SetupOption {
  const SetupOption();

  String get label;

  /// The icon the picker should draw; [icon] is the fallback.
  IconData get icon;

  String? get iconAsset;

  String? get iconSvg;
}

class BuiltInOption extends SetupOption {
  const BuiltInOption(this.kind);

  final LibraryKind kind;

  @override
  String get label => kind.label;

  @override
  IconData get icon => kind.pickerIcon;

  @override
  String? get iconAsset => kind.iconAsset;

  @override
  String? get iconSvg => null;

  /// The dropdown compares its value by equality, and the selected option is
  /// rebuilt on every frame; identity would make it look unselected.
  @override
  bool operator ==(Object other) =>
      other is BuiltInOption && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}

class PluginOption extends SetupOption {
  const PluginOption(this.provider);

  final PluginProvider provider;

  @override
  String get label => provider.displayName;

  @override
  IconData get icon => Symbols.extension_rounded;

  /// A plugin without an icon of its own falls back to the extension mark,
  /// not to another provider's asset.
  @override
  String? get iconAsset => null;

  @override
  String? get iconSvg => provider.iconSvg;

  /// The dropdown holds one of these as its selected value and compares by
  /// equality, so two options for one provider must be the same option.
  @override
  bool operator ==(Object other) =>
      other is PluginOption && other.provider == provider;

  @override
  int get hashCode => provider.hashCode;
}

/// Everything the setup picker can offer, built-ins first.
///
/// [libraryAdapters] is enumerated rather than [LibraryKind.values]: every kind
/// with an entry has a form the setup screen knows how to draw, including
/// [LibraryKind.local], which asks for a folder instead of credentials.
/// `plugin` has no entry because the plugin is a per-config fact.
List<SetupOption> setupOptions(List<PluginProvider> plugins) => [
  for (final entry in libraryAdapters.entries)
    if (entry.value.isAvailable && !pluginProvidedKinds.contains(entry.key))
      BuiltInOption(entry.key),
  for (final provider in plugins) PluginOption(provider),
];

/// A stored config's source.
///
/// A plugin-backed config branches before the adapter map is indexed: which
/// plugin it belongs to is a per-config fact (`auth['providerId']`), so
/// [libraryAdapters] has no `plugin` entry and means it. The branch is what
/// folds an installed plugin into `librarySourcesWithLocal`, and therefore
/// into search, `findCopies` and playback, with no further change.

LibrarySource librarySourceFromConfig(
  SourceConfig config, {
  ResponseCache? cache,
}) {
  if (config.kind == LibraryKind.local) {
    // A local library needs the database to read its rows, which this pure
    // factory does not have. `localLibrariesProvider` builds these.
    throw UnsupportedError(
      'Local libraries are built by localLibrariesProvider, not from a config.',
    );
  }
  if (config.kind == LibraryKind.plugin) {
    final host = PluginHost.instance;
    final provider = pluginProviderForConfig(config);
    if (provider != null) {
      return PluginAdapter(
        provider,
        host: host,
      ).sourceFor(config, cache: cache);
    }
    // No runtime (an unsupported platform), a plugin that was uninstalled, or
    // a manifest that no longer declares the provider is a source that reports
    // itself missing, never a crash at resolve time.
    return pluginSourceFor(config, host: host, missing: true);
  }
  return libraryAdapters[config.kind]!.sourceFor(config, cache: cache);
}

/// The declaration a stored plugin config names, when this build has it.
///
/// An installed plugin wins over the app's own declaration of the same
/// provider, so a config written before the service was extracted starts using
/// the plugin as soon as it is installed. Without the plugin, the built-in
/// declaration still resolves the stored config through its adapter.
PluginProvider? pluginProviderForConfig(SourceConfig config) {
  final providerId = config.auth['providerId'];
  return pluginProvidersWithBuiltins(PluginHost.instance?.providers ?? const [])
      .where(
        (provider) =>
            provider.pluginId == config.baseUrl &&
            provider.providerId == providerId,
      )
      .firstOrNull;
}

/// `'<kind>-<base36 microseconds>'`; collision-free within a device.
String newSourceId(LibraryKind kind) =>
    '${kind.name}-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
