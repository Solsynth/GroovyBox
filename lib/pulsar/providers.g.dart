// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The HTTP client, pointed at the one server setting Solarpass already owns.

@ProviderFor(pulsarClient)
final pulsarClientProvider = PulsarClientProvider._();

/// The HTTP client, pointed at the one server setting Solarpass already owns.

final class PulsarClientProvider
    extends $FunctionalProvider<PulsarClient, PulsarClient, PulsarClient>
    with $Provider<PulsarClient> {
  /// The HTTP client, pointed at the one server setting Solarpass already owns.
  PulsarClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pulsarClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pulsarClientHash();

  @$internal
  @override
  $ProviderElement<PulsarClient> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PulsarClient create(Ref ref) {
    return pulsarClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PulsarClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PulsarClient>(value),
    );
  }
}

String _$pulsarClientHash() => r'058da766c8a97d138e6dba2a277055d55576d658';

/// The signed-in session or null, unwrapped once for every Pulsar call.
///
/// Watches the session's state, not its notifier: the notifier's own `build`
/// is a future, so a first read of it is `AsyncLoading` and [validSession]
/// answers null from that. Watched that way the answer was captured once by
/// this `keepAlive` provider and stayed "signed out" for the rest of the
/// process — including right after a successful login — which is why a
/// logged-in user was still told to log in.

@ProviderFor(pulsarSession)
final pulsarSessionProvider = PulsarSessionProvider._();

/// The signed-in session or null, unwrapped once for every Pulsar call.
///
/// Watches the session's state, not its notifier: the notifier's own `build`
/// is a future, so a first read of it is `AsyncLoading` and [validSession]
/// answers null from that. Watched that way the answer was captured once by
/// this `keepAlive` provider and stayed "signed out" for the rest of the
/// process — including right after a successful login — which is why a
/// logged-in user was still told to log in.

final class PulsarSessionProvider
    extends
        $FunctionalProvider<
          AsyncValue<OAuthSession?>,
          OAuthSession?,
          FutureOr<OAuthSession?>
        >
    with $FutureModifier<OAuthSession?>, $FutureProvider<OAuthSession?> {
  /// The signed-in session or null, unwrapped once for every Pulsar call.
  ///
  /// Watches the session's state, not its notifier: the notifier's own `build`
  /// is a future, so a first read of it is `AsyncLoading` and [validSession]
  /// answers null from that. Watched that way the answer was captured once by
  /// this `keepAlive` provider and stayed "signed out" for the rest of the
  /// process — including right after a successful login — which is why a
  /// logged-in user was still told to log in.
  PulsarSessionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pulsarSessionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pulsarSessionHash();

  @$internal
  @override
  $FutureProviderElement<OAuthSession?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<OAuthSession?> create(Ref ref) {
    return pulsarSession(ref);
  }
}

String _$pulsarSessionHash() => r'6b4a082a200191cb58334e884dcbc77f831828d0';

/// The account's playlists, as Pulsar holds them. Empty without a session:
/// a signed-out window has no cloud playlists and that is not an error.

@ProviderFor(PulsarPlaylists)
final pulsarPlaylistsProvider = PulsarPlaylistsProvider._();

/// The account's playlists, as Pulsar holds them. Empty without a session:
/// a signed-out window has no cloud playlists and that is not an error.
final class PulsarPlaylistsProvider
    extends $AsyncNotifierProvider<PulsarPlaylists, List<PulsarPlaylist>> {
  /// The account's playlists, as Pulsar holds them. Empty without a session:
  /// a signed-out window has no cloud playlists and that is not an error.
  PulsarPlaylistsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pulsarPlaylistsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pulsarPlaylistsHash();

  @$internal
  @override
  PulsarPlaylists create() => PulsarPlaylists();
}

String _$pulsarPlaylistsHash() => r'a4542a2f0abe77e53f5acae49aa3546f7212b98d';

/// The account's playlists, as Pulsar holds them. Empty without a session:
/// a signed-out window has no cloud playlists and that is not an error.

abstract class _$PulsarPlaylists extends $AsyncNotifier<List<PulsarPlaylist>> {
  FutureOr<List<PulsarPlaylist>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<List<PulsarPlaylist>>, List<PulsarPlaylist>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<PulsarPlaylist>>,
                List<PulsarPlaylist>
              >,
              AsyncValue<List<PulsarPlaylist>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// One cloud playlist as the detail page reads it: the collection itself
/// with its items preloaded, from the one endpoint that returns both.

@ProviderFor(PulsarPlaylistDetail)
final pulsarPlaylistDetailProvider = PulsarPlaylistDetailFamily._();

/// One cloud playlist as the detail page reads it: the collection itself
/// with its items preloaded, from the one endpoint that returns both.
final class PulsarPlaylistDetailProvider
    extends $AsyncNotifierProvider<PulsarPlaylistDetail, PulsarPlaylist> {
  /// One cloud playlist as the detail page reads it: the collection itself
  /// with its items preloaded, from the one endpoint that returns both.
  PulsarPlaylistDetailProvider._({
    required PulsarPlaylistDetailFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'pulsarPlaylistDetailProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarPlaylistDetailHash();

  @override
  String toString() {
    return r'pulsarPlaylistDetailProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PulsarPlaylistDetail create() => PulsarPlaylistDetail();

  @override
  bool operator ==(Object other) {
    return other is PulsarPlaylistDetailProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarPlaylistDetailHash() =>
    r'2f77ab173498520e6bdf4d5e0c94887a4cbe7031';

/// One cloud playlist as the detail page reads it: the collection itself
/// with its items preloaded, from the one endpoint that returns both.

final class PulsarPlaylistDetailFamily extends $Family
    with
        $ClassFamilyOverride<
          PulsarPlaylistDetail,
          AsyncValue<PulsarPlaylist>,
          PulsarPlaylist,
          FutureOr<PulsarPlaylist>,
          String
        > {
  PulsarPlaylistDetailFamily._()
    : super(
        retry: null,
        name: r'pulsarPlaylistDetailProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One cloud playlist as the detail page reads it: the collection itself
  /// with its items preloaded, from the one endpoint that returns both.

  PulsarPlaylistDetailProvider call(String playlistId) =>
      PulsarPlaylistDetailProvider._(argument: playlistId, from: this);

  @override
  String toString() => r'pulsarPlaylistDetailProvider';
}

/// One cloud playlist as the detail page reads it: the collection itself
/// with its items preloaded, from the one endpoint that returns both.

abstract class _$PulsarPlaylistDetail extends $AsyncNotifier<PulsarPlaylist> {
  late final _$args = ref.$arg as String;
  String get playlistId => _$args;

  FutureOr<PulsarPlaylist> build(String playlistId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<PulsarPlaylist>, PulsarPlaylist>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<PulsarPlaylist>, PulsarPlaylist>,
              AsyncValue<PulsarPlaylist>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// One cover URL per cloud playlist, for lists that draw the item.
///
/// A collection record carries `artwork_url` only when someone set it, and a
/// playlist made by uploading tracks never did: the list response is a bare
/// array with no items, so the row had nothing to draw and every Solar
/// playlist read as a grey cloud. The cover a playlist actually shows is its
/// first track's artwork, which only the detail read knows — so the ones
/// missing a cover ask for it once, and a failure costs a cover, never the
/// list.

@ProviderFor(pulsarPlaylistCovers)
final pulsarPlaylistCoversProvider = PulsarPlaylistCoversProvider._();

/// One cover URL per cloud playlist, for lists that draw the item.
///
/// A collection record carries `artwork_url` only when someone set it, and a
/// playlist made by uploading tracks never did: the list response is a bare
/// array with no items, so the row had nothing to draw and every Solar
/// playlist read as a grey cloud. The cover a playlist actually shows is its
/// first track's artwork, which only the detail read knows — so the ones
/// missing a cover ask for it once, and a failure costs a cover, never the
/// list.

final class PulsarPlaylistCoversProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<String, String>>,
          Map<String, String>,
          FutureOr<Map<String, String>>
        >
    with
        $FutureModifier<Map<String, String>>,
        $FutureProvider<Map<String, String>> {
  /// One cover URL per cloud playlist, for lists that draw the item.
  ///
  /// A collection record carries `artwork_url` only when someone set it, and a
  /// playlist made by uploading tracks never did: the list response is a bare
  /// array with no items, so the row had nothing to draw and every Solar
  /// playlist read as a grey cloud. The cover a playlist actually shows is its
  /// first track's artwork, which only the detail read knows — so the ones
  /// missing a cover ask for it once, and a failure costs a cover, never the
  /// list.
  PulsarPlaylistCoversProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pulsarPlaylistCoversProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pulsarPlaylistCoversHash();

  @$internal
  @override
  $FutureProviderElement<Map<String, String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Map<String, String>> create(Ref ref) {
    return pulsarPlaylistCovers(ref);
  }
}

String _$pulsarPlaylistCoversHash() =>
    r'eb9e0648812dabb2a841866eb29d93aa9a449fa7';

/// The songs of one Pulsar playlist, resolved against the connected library
/// sources. A catalog entry is a record of a track, not a playable stream:
/// matching is on title + artist, which is how the server dedupes too.
///
/// The result is index-aligned with [PulsarPlaylist.items], with null where
/// no library holds the track: the playlist's order is the server's, and a
/// dropped entry would shift every row after it onto the wrong track.

@ProviderFor(PulsarPlaylistSongs)
final pulsarPlaylistSongsProvider = PulsarPlaylistSongsFamily._();

/// The songs of one Pulsar playlist, resolved against the connected library
/// sources. A catalog entry is a record of a track, not a playable stream:
/// matching is on title + artist, which is how the server dedupes too.
///
/// The result is index-aligned with [PulsarPlaylist.items], with null where
/// no library holds the track: the playlist's order is the server's, and a
/// dropped entry would shift every row after it onto the wrong track.
final class PulsarPlaylistSongsProvider
    extends $AsyncNotifierProvider<PulsarPlaylistSongs, List<LibrarySong?>> {
  /// The songs of one Pulsar playlist, resolved against the connected library
  /// sources. A catalog entry is a record of a track, not a playable stream:
  /// matching is on title + artist, which is how the server dedupes too.
  ///
  /// The result is index-aligned with [PulsarPlaylist.items], with null where
  /// no library holds the track: the playlist's order is the server's, and a
  /// dropped entry would shift every row after it onto the wrong track.
  PulsarPlaylistSongsProvider._({
    required PulsarPlaylistSongsFamily super.from,
    required PulsarPlaylist super.argument,
  }) : super(
         retry: null,
         name: r'pulsarPlaylistSongsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarPlaylistSongsHash();

  @override
  String toString() {
    return r'pulsarPlaylistSongsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PulsarPlaylistSongs create() => PulsarPlaylistSongs();

  @override
  bool operator ==(Object other) {
    return other is PulsarPlaylistSongsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarPlaylistSongsHash() =>
    r'bc7b8fd55cafe3de3c881f122e8fba02a938708d';

/// The songs of one Pulsar playlist, resolved against the connected library
/// sources. A catalog entry is a record of a track, not a playable stream:
/// matching is on title + artist, which is how the server dedupes too.
///
/// The result is index-aligned with [PulsarPlaylist.items], with null where
/// no library holds the track: the playlist's order is the server's, and a
/// dropped entry would shift every row after it onto the wrong track.

final class PulsarPlaylistSongsFamily extends $Family
    with
        $ClassFamilyOverride<
          PulsarPlaylistSongs,
          AsyncValue<List<LibrarySong?>>,
          List<LibrarySong?>,
          FutureOr<List<LibrarySong?>>,
          PulsarPlaylist
        > {
  PulsarPlaylistSongsFamily._()
    : super(
        retry: null,
        name: r'pulsarPlaylistSongsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The songs of one Pulsar playlist, resolved against the connected library
  /// sources. A catalog entry is a record of a track, not a playable stream:
  /// matching is on title + artist, which is how the server dedupes too.
  ///
  /// The result is index-aligned with [PulsarPlaylist.items], with null where
  /// no library holds the track: the playlist's order is the server's, and a
  /// dropped entry would shift every row after it onto the wrong track.

  PulsarPlaylistSongsProvider call(PulsarPlaylist playlist) =>
      PulsarPlaylistSongsProvider._(argument: playlist, from: this);

  @override
  String toString() => r'pulsarPlaylistSongsProvider';
}

/// The songs of one Pulsar playlist, resolved against the connected library
/// sources. A catalog entry is a record of a track, not a playable stream:
/// matching is on title + artist, which is how the server dedupes too.
///
/// The result is index-aligned with [PulsarPlaylist.items], with null where
/// no library holds the track: the playlist's order is the server's, and a
/// dropped entry would shift every row after it onto the wrong track.

abstract class _$PulsarPlaylistSongs
    extends $AsyncNotifier<List<LibrarySong?>> {
  late final _$args = ref.$arg as PulsarPlaylist;
  PulsarPlaylist get playlist => _$args;

  FutureOr<List<LibrarySong?>> build(PulsarPlaylist playlist);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibrarySong?>>, List<LibrarySong?>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibrarySong?>>, List<LibrarySong?>>,
              AsyncValue<List<LibrarySong?>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// All of the account's friends and their live presence, from Stargate's
/// friends overview. Empty without a session.

@ProviderFor(FriendsOverview)
final friendsOverviewProvider = FriendsOverviewProvider._();

/// All of the account's friends and their live presence, from Stargate's
/// friends overview. Empty without a session.
final class FriendsOverviewProvider
    extends $AsyncNotifierProvider<FriendsOverview, List<FriendListening>> {
  /// All of the account's friends and their live presence, from Stargate's
  /// friends overview. Empty without a session.
  FriendsOverviewProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'friendsOverviewProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$friendsOverviewHash();

  @$internal
  @override
  FriendsOverview create() => FriendsOverview();
}

String _$friendsOverviewHash() => r'ff7ac21774885729dbab511d83e1dff663bbc3ef';

/// All of the account's friends and their live presence, from Stargate's
/// friends overview. Empty without a session.

abstract class _$FriendsOverview extends $AsyncNotifier<List<FriendListening>> {
  FutureOr<List<FriendListening>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<List<FriendListening>>, List<FriendListening>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<FriendListening>>,
                List<FriendListening>
              >,
              AsyncValue<List<FriendListening>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What the account's friends are listening to right now. Derived from
/// [friendsOverviewProvider] by keeping only friends with a live activity.

@ProviderFor(FriendListeningFeed)
final friendListeningFeedProvider = FriendListeningFeedProvider._();

/// What the account's friends are listening to right now. Derived from
/// [friendsOverviewProvider] by keeping only friends with a live activity.
final class FriendListeningFeedProvider
    extends $AsyncNotifierProvider<FriendListeningFeed, List<FriendListening>> {
  /// What the account's friends are listening to right now. Derived from
  /// [friendsOverviewProvider] by keeping only friends with a live activity.
  FriendListeningFeedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'friendListeningFeedProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$friendListeningFeedHash();

  @$internal
  @override
  FriendListeningFeed create() => FriendListeningFeed();
}

String _$friendListeningFeedHash() =>
    r'7d54ad0b1941236610aeda46e54409e2ab70a7ce';

/// What the account's friends are listening to right now. Derived from
/// [friendsOverviewProvider] by keeping only friends with a live activity.

abstract class _$FriendListeningFeed
    extends $AsyncNotifier<List<FriendListening>> {
  FutureOr<List<FriendListening>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<List<FriendListening>>, List<FriendListening>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<FriendListening>>,
                List<FriendListening>
              >,
              AsyncValue<List<FriendListening>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What the account's friends played recently (Pulsar scrobble history across
/// friends, newest first). Empty without a session.

@ProviderFor(FriendsRecentPlays)
final friendsRecentPlaysProvider = FriendsRecentPlaysProvider._();

/// What the account's friends played recently (Pulsar scrobble history across
/// friends, newest first). Empty without a session.
final class FriendsRecentPlaysProvider
    extends $AsyncNotifierProvider<FriendsRecentPlays, List<PulsarScrobble>> {
  /// What the account's friends played recently (Pulsar scrobble history across
  /// friends, newest first). Empty without a session.
  FriendsRecentPlaysProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'friendsRecentPlaysProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$friendsRecentPlaysHash();

  @$internal
  @override
  FriendsRecentPlays create() => FriendsRecentPlays();
}

String _$friendsRecentPlaysHash() =>
    r'46cd811aa37470627744593473db6c68ad63fb31';

/// What the account's friends played recently (Pulsar scrobble history across
/// friends, newest first). Empty without a session.

abstract class _$FriendsRecentPlays
    extends $AsyncNotifier<List<PulsarScrobble>> {
  FutureOr<List<PulsarScrobble>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<List<PulsarScrobble>>, List<PulsarScrobble>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<PulsarScrobble>>,
                List<PulsarScrobble>
              >,
              AsyncValue<List<PulsarScrobble>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Friends' recent plays paired with their [FriendAccount] profile metadata.

@ProviderFor(friendsRecentPlaysFeed)
final friendsRecentPlaysFeedProvider = FriendsRecentPlaysFeedProvider._();

/// Friends' recent plays paired with their [FriendAccount] profile metadata.

final class FriendsRecentPlaysFeedProvider
    extends
        $FunctionalProvider<
          List<FriendRecentPlay>,
          List<FriendRecentPlay>,
          List<FriendRecentPlay>
        >
    with $Provider<List<FriendRecentPlay>> {
  /// Friends' recent plays paired with their [FriendAccount] profile metadata.
  FriendsRecentPlaysFeedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'friendsRecentPlaysFeedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$friendsRecentPlaysFeedHash();

  @$internal
  @override
  $ProviderElement<List<FriendRecentPlay>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<FriendRecentPlay> create(Ref ref) {
    return friendsRecentPlaysFeed(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<FriendRecentPlay> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<FriendRecentPlay>>(value),
    );
  }
}

String _$friendsRecentPlaysFeedHash() =>
    r'd4c323238860a6a88ac426fe35f3b10f38854435';

/// A friend's public music playlists on Pulsar.

@ProviderFor(friendPlaylists)
final friendPlaylistsProvider = FriendPlaylistsFamily._();

/// A friend's public music playlists on Pulsar.

final class FriendPlaylistsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<PulsarPlaylist>>,
          List<PulsarPlaylist>,
          FutureOr<List<PulsarPlaylist>>
        >
    with
        $FutureModifier<List<PulsarPlaylist>>,
        $FutureProvider<List<PulsarPlaylist>> {
  /// A friend's public music playlists on Pulsar.
  FriendPlaylistsProvider._({
    required FriendPlaylistsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'friendPlaylistsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$friendPlaylistsHash();

  @override
  String toString() {
    return r'friendPlaylistsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<PulsarPlaylist>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<PulsarPlaylist>> create(Ref ref) {
    final argument = this.argument as String;
    return friendPlaylists(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is FriendPlaylistsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$friendPlaylistsHash() => r'c6b51df334d887ce7c62b2a87249af8934b945a7';

/// A friend's public music playlists on Pulsar.

final class FriendPlaylistsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<PulsarPlaylist>>, String> {
  FriendPlaylistsFamily._()
    : super(
        retry: null,
        name: r'friendPlaylistsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A friend's public music playlists on Pulsar.

  FriendPlaylistsProvider call(String accountId) =>
      FriendPlaylistsProvider._(argument: accountId, from: this);

  @override
  String toString() => r'friendPlaylistsProvider';
}

/// A friend's music favourites on Pulsar.

@ProviderFor(friendFavourites)
final friendFavouritesProvider = FriendFavouritesFamily._();

/// A friend's music favourites on Pulsar.

final class FriendFavouritesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<PlaylistItem>>,
          List<PlaylistItem>,
          FutureOr<List<PlaylistItem>>
        >
    with
        $FutureModifier<List<PlaylistItem>>,
        $FutureProvider<List<PlaylistItem>> {
  /// A friend's music favourites on Pulsar.
  FriendFavouritesProvider._({
    required FriendFavouritesFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'friendFavouritesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$friendFavouritesHash();

  @override
  String toString() {
    return r'friendFavouritesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<PlaylistItem>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<PlaylistItem>> create(Ref ref) {
    final argument = this.argument as String;
    return friendFavourites(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is FriendFavouritesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$friendFavouritesHash() => r'd4aa0ba0aed2d16bd6f877fc400bfe6ac3924aa5';

/// A friend's music favourites on Pulsar.

final class FriendFavouritesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<PlaylistItem>>, String> {
  FriendFavouritesFamily._()
    : super(
        retry: null,
        name: r'friendFavouritesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A friend's music favourites on Pulsar.

  FriendFavouritesProvider call(String accountId) =>
      FriendFavouritesProvider._(argument: accountId, from: this);

  @override
  String toString() => r'friendFavouritesProvider';
}

/// A friend's recent music scrobbles on Pulsar.

@ProviderFor(friendRecentHistory)
final friendRecentHistoryProvider = FriendRecentHistoryFamily._();

/// A friend's recent music scrobbles on Pulsar.

final class FriendRecentHistoryProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<PulsarScrobble>>,
          List<PulsarScrobble>,
          FutureOr<List<PulsarScrobble>>
        >
    with
        $FutureModifier<List<PulsarScrobble>>,
        $FutureProvider<List<PulsarScrobble>> {
  /// A friend's recent music scrobbles on Pulsar.
  FriendRecentHistoryProvider._({
    required FriendRecentHistoryFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'friendRecentHistoryProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$friendRecentHistoryHash();

  @override
  String toString() {
    return r'friendRecentHistoryProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<PulsarScrobble>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<PulsarScrobble>> create(Ref ref) {
    final argument = this.argument as String;
    return friendRecentHistory(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is FriendRecentHistoryProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$friendRecentHistoryHash() =>
    r'eae36fc6a7956474ad0af3292e288dc2ec7e78a5';

/// A friend's recent music scrobbles on Pulsar.

final class FriendRecentHistoryFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<PulsarScrobble>>, String> {
  FriendRecentHistoryFamily._()
    : super(
        retry: null,
        name: r'friendRecentHistoryProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A friend's recent music scrobbles on Pulsar.

  FriendRecentHistoryProvider call(String accountId) =>
      FriendRecentHistoryProvider._(argument: accountId, from: this);

  @override
  String toString() => r'friendRecentHistoryProvider';
}

/// Resolves the Pulsar catalog id for a track, if the fleet already holds one.

@ProviderFor(pulsarTrackCatalogId)
final pulsarTrackCatalogIdProvider = PulsarTrackCatalogIdFamily._();

/// Resolves the Pulsar catalog id for a track, if the fleet already holds one.

final class PulsarTrackCatalogIdProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// Resolves the Pulsar catalog id for a track, if the fleet already holds one.
  PulsarTrackCatalogIdProvider._({
    required PulsarTrackCatalogIdFamily super.from,
    required LibrarySong super.argument,
  }) : super(
         retry: null,
         name: r'pulsarTrackCatalogIdProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarTrackCatalogIdHash();

  @override
  String toString() {
    return r'pulsarTrackCatalogIdProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as LibrarySong;
    return pulsarTrackCatalogId(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarTrackCatalogIdProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarTrackCatalogIdHash() =>
    r'1a77a7ac15eab093b4780efd8b5e7b78ccd6ea94';

/// Resolves the Pulsar catalog id for a track, if the fleet already holds one.

final class PulsarTrackCatalogIdFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<String?>, LibrarySong> {
  PulsarTrackCatalogIdFamily._()
    : super(
        retry: null,
        name: r'pulsarTrackCatalogIdProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Resolves the Pulsar catalog id for a track, if the fleet already holds one.

  PulsarTrackCatalogIdProvider call(LibrarySong song) =>
      PulsarTrackCatalogIdProvider._(argument: song, from: this);

  @override
  String toString() => r'pulsarTrackCatalogIdProvider';
}

/// Reviews for one Pulsar catalog item, optionally filtered to friends only.

@ProviderFor(pulsarReviews)
final pulsarReviewsProvider = PulsarReviewsFamily._();

/// Reviews for one Pulsar catalog item, optionally filtered to friends only.

final class PulsarReviewsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<PulsarReview>>,
          List<PulsarReview>,
          FutureOr<List<PulsarReview>>
        >
    with
        $FutureModifier<List<PulsarReview>>,
        $FutureProvider<List<PulsarReview>> {
  /// Reviews for one Pulsar catalog item, optionally filtered to friends only.
  PulsarReviewsProvider._({
    required PulsarReviewsFamily super.from,
    required (String, {bool friendsOnly}) super.argument,
  }) : super(
         retry: null,
         name: r'pulsarReviewsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarReviewsHash();

  @override
  String toString() {
    return r'pulsarReviewsProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<List<PulsarReview>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<PulsarReview>> create(Ref ref) {
    final argument = this.argument as (String, {bool friendsOnly});
    return pulsarReviews(ref, argument.$1, friendsOnly: argument.friendsOnly);
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarReviewsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarReviewsHash() => r'fd820028ad7e4820015f63dbaa9de44b6d5820fe';

/// Reviews for one Pulsar catalog item, optionally filtered to friends only.

final class PulsarReviewsFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<PulsarReview>>,
          (String, {bool friendsOnly})
        > {
  PulsarReviewsFamily._()
    : super(
        retry: null,
        name: r'pulsarReviewsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Reviews for one Pulsar catalog item, optionally filtered to friends only.

  PulsarReviewsProvider call(String catalogId, {bool friendsOnly = false}) =>
      PulsarReviewsProvider._(
        argument: (catalogId, friendsOnly: friendsOnly),
        from: this,
      );

  @override
  String toString() => r'pulsarReviewsProvider';
}

/// Rating average and count for one Pulsar catalog item.

@ProviderFor(pulsarReviewStats)
final pulsarReviewStatsProvider = PulsarReviewStatsFamily._();

/// Rating average and count for one Pulsar catalog item.

final class PulsarReviewStatsProvider
    extends
        $FunctionalProvider<
          AsyncValue<PulsarReviewStats>,
          PulsarReviewStats,
          FutureOr<PulsarReviewStats>
        >
    with
        $FutureModifier<PulsarReviewStats>,
        $FutureProvider<PulsarReviewStats> {
  /// Rating average and count for one Pulsar catalog item.
  PulsarReviewStatsProvider._({
    required PulsarReviewStatsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'pulsarReviewStatsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarReviewStatsHash();

  @override
  String toString() {
    return r'pulsarReviewStatsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<PulsarReviewStats> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PulsarReviewStats> create(Ref ref) {
    final argument = this.argument as String;
    return pulsarReviewStats(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarReviewStatsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarReviewStatsHash() => r'4583cb83eec0f274d5bc6e3999efe343329a3f85';

/// Rating average and count for one Pulsar catalog item.

final class PulsarReviewStatsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<PulsarReviewStats>, String> {
  PulsarReviewStatsFamily._()
    : super(
        retry: null,
        name: r'pulsarReviewStatsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Rating average and count for one Pulsar catalog item.

  PulsarReviewStatsProvider call(String catalogId) =>
      PulsarReviewStatsProvider._(argument: catalogId, from: this);

  @override
  String toString() => r'pulsarReviewStatsProvider';
}

/// The signed-in account's own review for one Pulsar catalog item, or null.

@ProviderFor(pulsarMyReview)
final pulsarMyReviewProvider = PulsarMyReviewFamily._();

/// The signed-in account's own review for one Pulsar catalog item, or null.

final class PulsarMyReviewProvider
    extends
        $FunctionalProvider<
          AsyncValue<PulsarReview?>,
          PulsarReview?,
          FutureOr<PulsarReview?>
        >
    with $FutureModifier<PulsarReview?>, $FutureProvider<PulsarReview?> {
  /// The signed-in account's own review for one Pulsar catalog item, or null.
  PulsarMyReviewProvider._({
    required PulsarMyReviewFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'pulsarMyReviewProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarMyReviewHash();

  @override
  String toString() {
    return r'pulsarMyReviewProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<PulsarReview?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PulsarReview?> create(Ref ref) {
    final argument = this.argument as String;
    return pulsarMyReview(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarMyReviewProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarMyReviewHash() => r'8821c782f86e0b6ec19eb94941573ca20ba2def2';

/// The signed-in account's own review for one Pulsar catalog item, or null.

final class PulsarMyReviewFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<PulsarReview?>, String> {
  PulsarMyReviewFamily._()
    : super(
        retry: null,
        name: r'pulsarMyReviewProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The signed-in account's own review for one Pulsar catalog item, or null.

  PulsarMyReviewProvider call(String catalogId) =>
      PulsarMyReviewProvider._(argument: catalogId, from: this);

  @override
  String toString() => r'pulsarMyReviewProvider';
}

/// The account's taste, aggregated by Pulsar over every scrobble the fleet
/// has. Empty-without-session is silence, not an error: the profile page
/// still shows the local listening story when the account is signed out.

@ProviderFor(pulsarTaste)
final pulsarTasteProvider = PulsarTasteFamily._();

/// The account's taste, aggregated by Pulsar over every scrobble the fleet
/// has. Empty-without-session is silence, not an error: the profile page
/// still shows the local listening story when the account is signed out.

final class PulsarTasteProvider
    extends
        $FunctionalProvider<
          AsyncValue<PulsarMediaStats?>,
          PulsarMediaStats?,
          FutureOr<PulsarMediaStats?>
        >
    with
        $FutureModifier<PulsarMediaStats?>,
        $FutureProvider<PulsarMediaStats?> {
  /// The account's taste, aggregated by Pulsar over every scrobble the fleet
  /// has. Empty-without-session is silence, not an error: the profile page
  /// still shows the local listening story when the account is signed out.
  PulsarTasteProvider._({
    required PulsarTasteFamily super.from,
    required TasteWindow super.argument,
  }) : super(
         retry: null,
         name: r'pulsarTasteProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarTasteHash();

  @override
  String toString() {
    return r'pulsarTasteProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<PulsarMediaStats?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PulsarMediaStats?> create(Ref ref) {
    final argument = this.argument as TasteWindow;
    return pulsarTaste(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarTasteProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarTasteHash() => r'77675a475fa2a4a04b16dd2e0ebbc65b8b1899b8';

/// The account's taste, aggregated by Pulsar over every scrobble the fleet
/// has. Empty-without-session is silence, not an error: the profile page
/// still shows the local listening story when the account is signed out.

final class PulsarTasteFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<PulsarMediaStats?>, TasteWindow> {
  PulsarTasteFamily._()
    : super(
        retry: null,
        name: r'pulsarTasteProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The account's taste, aggregated by Pulsar over every scrobble the fleet
  /// has. Empty-without-session is silence, not an error: the profile page
  /// still shows the local listening story when the account is signed out.

  PulsarTasteProvider call(TasteWindow window) =>
      PulsarTasteProvider._(argument: window, from: this);

  @override
  String toString() => r'pulsarTasteProvider';
}

/// The account's favourites, as Pulsar holds them: the same heart the device
/// keeps, in the fleet where a second device can read it.

@ProviderFor(PulsarFavourites)
final pulsarFavouritesProvider = PulsarFavouritesProvider._();

/// The account's favourites, as Pulsar holds them: the same heart the device
/// keeps, in the fleet where a second device can read it.
final class PulsarFavouritesProvider
    extends $AsyncNotifierProvider<PulsarFavourites, List<PlaylistItem>> {
  /// The account's favourites, as Pulsar holds them: the same heart the device
  /// keeps, in the fleet where a second device can read it.
  PulsarFavouritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pulsarFavouritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pulsarFavouritesHash();

  @$internal
  @override
  PulsarFavourites create() => PulsarFavourites();
}

String _$pulsarFavouritesHash() => r'e7118199b0d82986353eb4fb525c21dd353e4110';

/// The account's favourites, as Pulsar holds them: the same heart the device
/// keeps, in the fleet where a second device can read it.

abstract class _$PulsarFavourites extends $AsyncNotifier<List<PlaylistItem>> {
  FutureOr<List<PlaylistItem>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<PlaylistItem>>, List<PlaylistItem>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<PlaylistItem>>, List<PlaylistItem>>,
              AsyncValue<List<PlaylistItem>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The account's favourite recordings, as the stable keys every Solar write
/// spells a track with. One key set is what the heart reads, so the question
/// costs no request per redraw.

@ProviderFor(solarFavouriteKeys)
final solarFavouriteKeysProvider = SolarFavouriteKeysProvider._();

/// The account's favourite recordings, as the stable keys every Solar write
/// spells a track with. One key set is what the heart reads, so the question
/// costs no request per redraw.

final class SolarFavouriteKeysProvider
    extends
        $FunctionalProvider<
          AsyncValue<Set<String>>,
          Set<String>,
          FutureOr<Set<String>>
        >
    with $FutureModifier<Set<String>>, $FutureProvider<Set<String>> {
  /// The account's favourite recordings, as the stable keys every Solar write
  /// spells a track with. One key set is what the heart reads, so the question
  /// costs no request per redraw.
  SolarFavouriteKeysProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'solarFavouriteKeysProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$solarFavouriteKeysHash();

  @$internal
  @override
  $FutureProviderElement<Set<String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Set<String>> create(Ref ref) {
    return solarFavouriteKeys(ref);
  }
}

String _$solarFavouriteKeysHash() =>
    r'c6b8741201687cd1805877fcbb9ac4952644132e';

/// The account's favourite recordings, as normalized artist+title
/// fingerprints.
///
/// A key only matches when the writing device scoped the recording the way
/// this one does. Devices that wrote under an older connection-scoped key —
/// or a library whose items this device has never linked — are still the
/// same song, and the fingerprint is what says so. The heart checks both.

@ProviderFor(solarFavouriteFingerprints)
final solarFavouriteFingerprintsProvider =
    SolarFavouriteFingerprintsProvider._();

/// The account's favourite recordings, as normalized artist+title
/// fingerprints.
///
/// A key only matches when the writing device scoped the recording the way
/// this one does. Devices that wrote under an older connection-scoped key —
/// or a library whose items this device has never linked — are still the
/// same song, and the fingerprint is what says so. The heart checks both.

final class SolarFavouriteFingerprintsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Set<String>>,
          Set<String>,
          FutureOr<Set<String>>
        >
    with $FutureModifier<Set<String>>, $FutureProvider<Set<String>> {
  /// The account's favourite recordings, as normalized artist+title
  /// fingerprints.
  ///
  /// A key only matches when the writing device scoped the recording the way
  /// this one does. Devices that wrote under an older connection-scoped key —
  /// or a library whose items this device has never linked — are still the
  /// same song, and the fingerprint is what says so. The heart checks both.
  SolarFavouriteFingerprintsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'solarFavouriteFingerprintsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$solarFavouriteFingerprintsHash();

  @$internal
  @override
  $FutureProviderElement<Set<String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Set<String>> create(Ref ref) {
    return solarFavouriteFingerprints(ref);
  }
}

String _$solarFavouriteFingerprintsHash() =>
    r'236239dc43c751f044d19d87c9f6e197072456b4';

/// Whether the account holds [song] as a favourite.
///
/// Solar Network is the record when this device is signed in: a heart set on
/// any device, or imported from another provider, is the answer every surface
/// draws. Signed out there is no account to ask, so the device's own record
/// answers instead of the heart going blank.

@ProviderFor(solarFavouriteState)
final solarFavouriteStateProvider = SolarFavouriteStateFamily._();

/// Whether the account holds [song] as a favourite.
///
/// Solar Network is the record when this device is signed in: a heart set on
/// any device, or imported from another provider, is the answer every surface
/// draws. Signed out there is no account to ask, so the device's own record
/// answers instead of the heart going blank.

final class SolarFavouriteStateProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether the account holds [song] as a favourite.
  ///
  /// Solar Network is the record when this device is signed in: a heart set on
  /// any device, or imported from another provider, is the answer every surface
  /// draws. Signed out there is no account to ask, so the device's own record
  /// answers instead of the heart going blank.
  SolarFavouriteStateProvider._({
    required SolarFavouriteStateFamily super.from,
    required LibrarySong super.argument,
  }) : super(
         retry: null,
         name: r'solarFavouriteStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$solarFavouriteStateHash();

  @override
  String toString() {
    return r'solarFavouriteStateProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    final argument = this.argument as LibrarySong;
    return solarFavouriteState(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SolarFavouriteStateProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$solarFavouriteStateHash() =>
    r'586993514a838eb7c95c748f08715c9f9b0f20c1';

/// Whether the account holds [song] as a favourite.
///
/// Solar Network is the record when this device is signed in: a heart set on
/// any device, or imported from another provider, is the answer every surface
/// draws. Signed out there is no account to ask, so the device's own record
/// answers instead of the heart going blank.

final class SolarFavouriteStateFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<bool>, LibrarySong> {
  SolarFavouriteStateFamily._()
    : super(
        retry: null,
        name: r'solarFavouriteStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether the account holds [song] as a favourite.
  ///
  /// Solar Network is the record when this device is signed in: a heart set on
  /// any device, or imported from another provider, is the answer every surface
  /// draws. Signed out there is no account to ask, so the device's own record
  /// answers instead of the heart going blank.

  SolarFavouriteStateProvider call(LibrarySong song) =>
      SolarFavouriteStateProvider._(argument: song, from: this);

  @override
  String toString() => r'solarFavouriteStateProvider';
}

/// The account's favourites, resolved to the copies this device can play.
///
/// Index-aligned with [pulsarFavouritesProvider]: null where no connected
/// library holds the recording. Dropping the entry instead would shift every
/// row after it onto the wrong track, and the account's order is the truth.
///
/// The list is published as soon as the local lookups answer. The wide search
/// for entries no link or known track could name runs afterwards, one at a
/// time, and updates the list as each answer arrives: a page that waited for
/// every search before drawing its first playable row made a long favourites
/// list look empty until the user had scrolled through it.

@ProviderFor(SolarFavouriteSongs)
final solarFavouriteSongsProvider = SolarFavouriteSongsProvider._();

/// The account's favourites, resolved to the copies this device can play.
///
/// Index-aligned with [pulsarFavouritesProvider]: null where no connected
/// library holds the recording. Dropping the entry instead would shift every
/// row after it onto the wrong track, and the account's order is the truth.
///
/// The list is published as soon as the local lookups answer. The wide search
/// for entries no link or known track could name runs afterwards, one at a
/// time, and updates the list as each answer arrives: a page that waited for
/// every search before drawing its first playable row made a long favourites
/// list look empty until the user had scrolled through it.
final class SolarFavouriteSongsProvider
    extends $AsyncNotifierProvider<SolarFavouriteSongs, List<LibrarySong?>> {
  /// The account's favourites, resolved to the copies this device can play.
  ///
  /// Index-aligned with [pulsarFavouritesProvider]: null where no connected
  /// library holds the recording. Dropping the entry instead would shift every
  /// row after it onto the wrong track, and the account's order is the truth.
  ///
  /// The list is published as soon as the local lookups answer. The wide search
  /// for entries no link or known track could name runs afterwards, one at a
  /// time, and updates the list as each answer arrives: a page that waited for
  /// every search before drawing its first playable row made a long favourites
  /// list look empty until the user had scrolled through it.
  SolarFavouriteSongsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'solarFavouriteSongsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$solarFavouriteSongsHash();

  @$internal
  @override
  SolarFavouriteSongs create() => SolarFavouriteSongs();
}

String _$solarFavouriteSongsHash() =>
    r'0abfebc0c86b63c329308ff143bed40a4716f23c';

/// The account's favourites, resolved to the copies this device can play.
///
/// Index-aligned with [pulsarFavouritesProvider]: null where no connected
/// library holds the recording. Dropping the entry instead would shift every
/// row after it onto the wrong track, and the account's order is the truth.
///
/// The list is published as soon as the local lookups answer. The wide search
/// for entries no link or known track could name runs afterwards, one at a
/// time, and updates the list as each answer arrives: a page that waited for
/// every search before drawing its first playable row made a long favourites
/// list look empty until the user had scrolled through it.

abstract class _$SolarFavouriteSongs
    extends $AsyncNotifier<List<LibrarySong?>> {
  FutureOr<List<LibrarySong?>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibrarySong?>>, List<LibrarySong?>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibrarySong?>>, List<LibrarySong?>>,
              AsyncValue<List<LibrarySong?>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The account's favourite albums, artists and playlists, newest decision first.
///
/// The same list [pulsarFavouritesProvider] holds, narrowed to the entries
/// whose kind is a collection: one read is the truth for every heart in the
/// app, and which of them a page shows is a filter, not a second request.
/// Each key is rewritten to the connected source that answers for its
/// library, so the heart is drawn and the page opens against this device's
/// own copy.

@ProviderFor(solarCollectionFavourites)
final solarCollectionFavouritesProvider = SolarCollectionFavouritesProvider._();

/// The account's favourite albums, artists and playlists, newest decision first.
///
/// The same list [pulsarFavouritesProvider] holds, narrowed to the entries
/// whose kind is a collection: one read is the truth for every heart in the
/// app, and which of them a page shows is a filter, not a second request.
/// Each key is rewritten to the connected source that answers for its
/// library, so the heart is drawn and the page opens against this device's
/// own copy.

final class SolarCollectionFavouritesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<CollectionFavourite>>,
          List<CollectionFavourite>,
          FutureOr<List<CollectionFavourite>>
        >
    with
        $FutureModifier<List<CollectionFavourite>>,
        $FutureProvider<List<CollectionFavourite>> {
  /// The account's favourite albums, artists and playlists, newest decision first.
  ///
  /// The same list [pulsarFavouritesProvider] holds, narrowed to the entries
  /// whose kind is a collection: one read is the truth for every heart in the
  /// app, and which of them a page shows is a filter, not a second request.
  /// Each key is rewritten to the connected source that answers for its
  /// library, so the heart is drawn and the page opens against this device's
  /// own copy.
  SolarCollectionFavouritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'solarCollectionFavouritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$solarCollectionFavouritesHash();

  @$internal
  @override
  $FutureProviderElement<List<CollectionFavourite>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<CollectionFavourite>> create(Ref ref) {
    return solarCollectionFavourites(ref);
  }
}

String _$solarCollectionFavouritesHash() =>
    r'c06ca6984378a6751bf9072d0a6813dc777a5ebf';

/// Whether this album, artist or playlist is a favourite.
///
/// The account is the record when signed in, exactly as it is for a track: a
/// heart set on another device is what every surface draws. Signed out the
/// device's own row answers, so the heart still works with no account.

@ProviderFor(collectionFavouriteState)
final collectionFavouriteStateProvider = CollectionFavouriteStateFamily._();

/// Whether this album, artist or playlist is a favourite.
///
/// The account is the record when signed in, exactly as it is for a track: a
/// heart set on another device is what every surface draws. Signed out the
/// device's own row answers, so the heart still works with no account.

final class CollectionFavouriteStateProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether this album, artist or playlist is a favourite.
  ///
  /// The account is the record when signed in, exactly as it is for a track: a
  /// heart set on another device is what every surface draws. Signed out the
  /// device's own row answers, so the heart still works with no account.
  CollectionFavouriteStateProvider._({
    required CollectionFavouriteStateFamily super.from,
    required CollectionFavouriteKey super.argument,
  }) : super(
         retry: null,
         name: r'collectionFavouriteStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$collectionFavouriteStateHash();

  @override
  String toString() {
    return r'collectionFavouriteStateProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    final argument = this.argument as CollectionFavouriteKey;
    return collectionFavouriteState(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is CollectionFavouriteStateProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$collectionFavouriteStateHash() =>
    r'dae70bc9df1afaaf0eea8c50b213ca87b645cb07';

/// Whether this album, artist or playlist is a favourite.
///
/// The account is the record when signed in, exactly as it is for a track: a
/// heart set on another device is what every surface draws. Signed out the
/// device's own row answers, so the heart still works with no account.

final class CollectionFavouriteStateFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<bool>, CollectionFavouriteKey> {
  CollectionFavouriteStateFamily._()
    : super(
        retry: null,
        name: r'collectionFavouriteStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether this album, artist or playlist is a favourite.
  ///
  /// The account is the record when signed in, exactly as it is for a track: a
  /// heart set on another device is what every surface draws. Signed out the
  /// device's own row answers, so the heart still works with no account.

  CollectionFavouriteStateProvider call(CollectionFavouriteKey key) =>
      CollectionFavouriteStateProvider._(argument: key, from: this);

  @override
  String toString() => r'collectionFavouriteStateProvider';
}

/// The device's own heart for one album or playlist.

@ProviderFor(deviceCollectionFavouriteState)
final deviceCollectionFavouriteStateProvider =
    DeviceCollectionFavouriteStateFamily._();

/// The device's own heart for one album or playlist.

final class DeviceCollectionFavouriteStateProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// The device's own heart for one album or playlist.
  DeviceCollectionFavouriteStateProvider._({
    required DeviceCollectionFavouriteStateFamily super.from,
    required CollectionFavouriteKey super.argument,
  }) : super(
         retry: null,
         name: r'deviceCollectionFavouriteStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$deviceCollectionFavouriteStateHash();

  @override
  String toString() {
    return r'deviceCollectionFavouriteStateProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    final argument = this.argument as CollectionFavouriteKey;
    return deviceCollectionFavouriteState(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is DeviceCollectionFavouriteStateProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$deviceCollectionFavouriteStateHash() =>
    r'd6a783f6610eeadd3b3ad0125586baf7f8c9ac76';

/// The device's own heart for one album or playlist.

final class DeviceCollectionFavouriteStateFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<bool>, CollectionFavouriteKey> {
  DeviceCollectionFavouriteStateFamily._()
    : super(
        retry: null,
        name: r'deviceCollectionFavouriteStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The device's own heart for one album or playlist.

  DeviceCollectionFavouriteStateProvider call(CollectionFavouriteKey key) =>
      DeviceCollectionFavouriteStateProvider._(argument: key, from: this);

  @override
  String toString() => r'deviceCollectionFavouriteStateProvider';
}

/// The fleet's view of [name]. Null when signed out, when nothing matches,
/// or when the fleet is unreachable — each a reason the section stays quiet,
/// never a failure of the page.

@ProviderFor(pulsarArtistMetadata)
final pulsarArtistMetadataProvider = PulsarArtistMetadataFamily._();

/// The fleet's view of [name]. Null when signed out, when nothing matches,
/// or when the fleet is unreachable — each a reason the section stays quiet,
/// never a failure of the page.

final class PulsarArtistMetadataProvider
    extends
        $FunctionalProvider<
          AsyncValue<PulsarArtistMetadata?>,
          PulsarArtistMetadata?,
          FutureOr<PulsarArtistMetadata?>
        >
    with
        $FutureModifier<PulsarArtistMetadata?>,
        $FutureProvider<PulsarArtistMetadata?> {
  /// The fleet's view of [name]. Null when signed out, when nothing matches,
  /// or when the fleet is unreachable — each a reason the section stays quiet,
  /// never a failure of the page.
  PulsarArtistMetadataProvider._({
    required PulsarArtistMetadataFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'pulsarArtistMetadataProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarArtistMetadataHash();

  @override
  String toString() {
    return r'pulsarArtistMetadataProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<PulsarArtistMetadata?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PulsarArtistMetadata?> create(Ref ref) {
    final argument = this.argument as String;
    return pulsarArtistMetadata(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarArtistMetadataProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarArtistMetadataHash() =>
    r'3babe44d7b625c755ef0632e6cf055f535a1f0fd';

/// The fleet's view of [name]. Null when signed out, when nothing matches,
/// or when the fleet is unreachable — each a reason the section stays quiet,
/// never a failure of the page.

final class PulsarArtistMetadataFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<PulsarArtistMetadata?>, String> {
  PulsarArtistMetadataFamily._()
    : super(
        retry: null,
        name: r'pulsarArtistMetadataProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The fleet's view of [name]. Null when signed out, when nothing matches,
  /// or when the fleet is unreachable — each a reason the section stays quiet,
  /// never a failure of the page.

  PulsarArtistMetadataProvider call(String name) =>
      PulsarArtistMetadataProvider._(argument: name, from: this);

  @override
  String toString() => r'pulsarArtistMetadataProvider';
}

/// Apple Music Catalog metadata client, wired with the best available
/// Developer Token (connected Apple Music source, compile-time token, Pulsar
/// cloud-minted token, or native MusicKit) and falling back to the public
/// iTunes Search API when unauthenticated.

@ProviderFor(appleCatalogMetadata)
final appleCatalogMetadataProvider = AppleCatalogMetadataProvider._();

/// Apple Music Catalog metadata client, wired with the best available
/// Developer Token (connected Apple Music source, compile-time token, Pulsar
/// cloud-minted token, or native MusicKit) and falling back to the public
/// iTunes Search API when unauthenticated.

final class AppleCatalogMetadataProvider
    extends
        $FunctionalProvider<
          AppleCatalogMetadataClient,
          AppleCatalogMetadataClient,
          AppleCatalogMetadataClient
        >
    with $Provider<AppleCatalogMetadataClient> {
  /// Apple Music Catalog metadata client, wired with the best available
  /// Developer Token (connected Apple Music source, compile-time token, Pulsar
  /// cloud-minted token, or native MusicKit) and falling back to the public
  /// iTunes Search API when unauthenticated.
  AppleCatalogMetadataProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appleCatalogMetadataProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appleCatalogMetadataHash();

  @$internal
  @override
  $ProviderElement<AppleCatalogMetadataClient> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AppleCatalogMetadataClient create(Ref ref) {
    return appleCatalogMetadata(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppleCatalogMetadataClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppleCatalogMetadataClient>(value),
    );
  }
}

String _$appleCatalogMetadataHash() =>
    r'9b97e813cb529e143c1c691a9d33dd50798c2752';

/// The resolved record for one artist, as the artist page and library cards
/// read it: Apple Music Catalog first (portraits, genres, editorial notes,
/// discography), merged with Pulsar's MusicBrainz record (biography, origin,
/// lifespan, Wikipedia links) as fallback and enrichment.
///
/// Any Apple Music metadata resolved here is also submitted to Pulsar for web
/// previewing when signed in.

@ProviderFor(pulsarArtistProfile)
final pulsarArtistProfileProvider = PulsarArtistProfileFamily._();

/// The resolved record for one artist, as the artist page and library cards
/// read it: Apple Music Catalog first (portraits, genres, editorial notes,
/// discography), merged with Pulsar's MusicBrainz record (biography, origin,
/// lifespan, Wikipedia links) as fallback and enrichment.
///
/// Any Apple Music metadata resolved here is also submitted to Pulsar for web
/// previewing when signed in.

final class PulsarArtistProfileProvider
    extends
        $FunctionalProvider<
          AsyncValue<PulsarEntityMetadata?>,
          PulsarEntityMetadata?,
          FutureOr<PulsarEntityMetadata?>
        >
    with
        $FutureModifier<PulsarEntityMetadata?>,
        $FutureProvider<PulsarEntityMetadata?> {
  /// The resolved record for one artist, as the artist page and library cards
  /// read it: Apple Music Catalog first (portraits, genres, editorial notes,
  /// discography), merged with Pulsar's MusicBrainz record (biography, origin,
  /// lifespan, Wikipedia links) as fallback and enrichment.
  ///
  /// Any Apple Music metadata resolved here is also submitted to Pulsar for web
  /// previewing when signed in.
  PulsarArtistProfileProvider._({
    required PulsarArtistProfileFamily super.from,
    required (String, {String? language, String? catalogId}) super.argument,
  }) : super(
         retry: null,
         name: r'pulsarArtistProfileProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarArtistProfileHash();

  @override
  String toString() {
    return r'pulsarArtistProfileProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<PulsarEntityMetadata?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PulsarEntityMetadata?> create(Ref ref) {
    final argument =
        this.argument as (String, {String? language, String? catalogId});
    return pulsarArtistProfile(
      ref,
      argument.$1,
      language: argument.language,
      catalogId: argument.catalogId,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarArtistProfileProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarArtistProfileHash() =>
    r'd3808864553c7d68783a800011de153c1a0c2023';

/// The resolved record for one artist, as the artist page and library cards
/// read it: Apple Music Catalog first (portraits, genres, editorial notes,
/// discography), merged with Pulsar's MusicBrainz record (biography, origin,
/// lifespan, Wikipedia links) as fallback and enrichment.
///
/// Any Apple Music metadata resolved here is also submitted to Pulsar for web
/// previewing when signed in.

final class PulsarArtistProfileFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<PulsarEntityMetadata?>,
          (String, {String? language, String? catalogId})
        > {
  PulsarArtistProfileFamily._()
    : super(
        retry: null,
        name: r'pulsarArtistProfileProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The resolved record for one artist, as the artist page and library cards
  /// read it: Apple Music Catalog first (portraits, genres, editorial notes,
  /// discography), merged with Pulsar's MusicBrainz record (biography, origin,
  /// lifespan, Wikipedia links) as fallback and enrichment.
  ///
  /// Any Apple Music metadata resolved here is also submitted to Pulsar for web
  /// previewing when signed in.

  PulsarArtistProfileProvider call(
    String name, {
    String? language,
    String? catalogId,
  }) => PulsarArtistProfileProvider._(
    argument: (name, language: language, catalogId: catalogId),
    from: this,
  );

  @override
  String toString() => r'pulsarArtistProfileProvider';
}

/// The resolved record for one album, asked by title and artist: Apple Music
/// Catalog first, merged with Pulsar's MusicBrainz record as fallback and
/// enrichment.

@ProviderFor(pulsarAlbumProfile)
final pulsarAlbumProfileProvider = PulsarAlbumProfileFamily._();

/// The resolved record for one album, asked by title and artist: Apple Music
/// Catalog first, merged with Pulsar's MusicBrainz record as fallback and
/// enrichment.

final class PulsarAlbumProfileProvider
    extends
        $FunctionalProvider<
          AsyncValue<PulsarEntityMetadata?>,
          PulsarEntityMetadata?,
          FutureOr<PulsarEntityMetadata?>
        >
    with
        $FutureModifier<PulsarEntityMetadata?>,
        $FutureProvider<PulsarEntityMetadata?> {
  /// The resolved record for one album, asked by title and artist: Apple Music
  /// Catalog first, merged with Pulsar's MusicBrainz record as fallback and
  /// enrichment.
  PulsarAlbumProfileProvider._({
    required PulsarAlbumProfileFamily super.from,
    required ({
      String title,
      String? artist,
      String? language,
      String? catalogId,
    })
    super.argument,
  }) : super(
         retry: null,
         name: r'pulsarAlbumProfileProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pulsarAlbumProfileHash();

  @override
  String toString() {
    return r'pulsarAlbumProfileProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<PulsarEntityMetadata?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PulsarEntityMetadata?> create(Ref ref) {
    final argument =
        this.argument
            as ({
              String title,
              String? artist,
              String? language,
              String? catalogId,
            });
    return pulsarAlbumProfile(
      ref,
      title: argument.title,
      artist: argument.artist,
      language: argument.language,
      catalogId: argument.catalogId,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PulsarAlbumProfileProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pulsarAlbumProfileHash() =>
    r'c7f366060f45c19f16af733d33f893e06d831fbd';

/// The resolved record for one album, asked by title and artist: Apple Music
/// Catalog first, merged with Pulsar's MusicBrainz record as fallback and
/// enrichment.

final class PulsarAlbumProfileFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<PulsarEntityMetadata?>,
          ({String title, String? artist, String? language, String? catalogId})
        > {
  PulsarAlbumProfileFamily._()
    : super(
        retry: null,
        name: r'pulsarAlbumProfileProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The resolved record for one album, asked by title and artist: Apple Music
  /// Catalog first, merged with Pulsar's MusicBrainz record as fallback and
  /// enrichment.

  PulsarAlbumProfileProvider call({
    required String title,
    String? artist,
    String? language,
    String? catalogId,
  }) => PulsarAlbumProfileProvider._(
    argument: (
      title: title,
      artist: artist,
      language: language,
      catalogId: catalogId,
    ),
    from: this,
  );

  @override
  String toString() => r'pulsarAlbumProfileProvider';
}

/// Fallback portrait URL for a library artist card that has no `artId` from
/// its own source (Apple Music -> Pulsar/MusicBrainz).

@ProviderFor(artistFallbackArtwork)
final artistFallbackArtworkProvider = ArtistFallbackArtworkFamily._();

/// Fallback portrait URL for a library artist card that has no `artId` from
/// its own source (Apple Music -> Pulsar/MusicBrainz).

final class ArtistFallbackArtworkProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// Fallback portrait URL for a library artist card that has no `artId` from
  /// its own source (Apple Music -> Pulsar/MusicBrainz).
  ArtistFallbackArtworkProvider._({
    required ArtistFallbackArtworkFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'artistFallbackArtworkProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$artistFallbackArtworkHash();

  @override
  String toString() {
    return r'artistFallbackArtworkProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as String;
    return artistFallbackArtwork(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ArtistFallbackArtworkProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$artistFallbackArtworkHash() =>
    r'66797eef028a8760f1ecc2706ad0f06884500afc';

/// Fallback portrait URL for a library artist card that has no `artId` from
/// its own source (Apple Music -> Pulsar/MusicBrainz).

final class ArtistFallbackArtworkFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<String?>, String> {
  ArtistFallbackArtworkFamily._()
    : super(
        retry: null,
        name: r'artistFallbackArtworkProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Fallback portrait URL for a library artist card that has no `artId` from
  /// its own source (Apple Music -> Pulsar/MusicBrainz).

  ArtistFallbackArtworkProvider call(String name) =>
      ArtistFallbackArtworkProvider._(argument: name, from: this);

  @override
  String toString() => r'artistFallbackArtworkProvider';
}

/// Fallback cover URL for a library album card that has no `artId` from its
/// own source (Apple Music -> Pulsar/MusicBrainz).

@ProviderFor(albumFallbackArtwork)
final albumFallbackArtworkProvider = AlbumFallbackArtworkFamily._();

/// Fallback cover URL for a library album card that has no `artId` from its
/// own source (Apple Music -> Pulsar/MusicBrainz).

final class AlbumFallbackArtworkProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// Fallback cover URL for a library album card that has no `artId` from its
  /// own source (Apple Music -> Pulsar/MusicBrainz).
  AlbumFallbackArtworkProvider._({
    required AlbumFallbackArtworkFamily super.from,
    required ({String title, String? artist}) super.argument,
  }) : super(
         retry: null,
         name: r'albumFallbackArtworkProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$albumFallbackArtworkHash();

  @override
  String toString() {
    return r'albumFallbackArtworkProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as ({String title, String? artist});
    return albumFallbackArtwork(
      ref,
      title: argument.title,
      artist: argument.artist,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AlbumFallbackArtworkProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$albumFallbackArtworkHash() =>
    r'8eb95bc91a8a26b7602f48a1ecca4242572d6b50';

/// Fallback cover URL for a library album card that has no `artId` from its
/// own source (Apple Music -> Pulsar/MusicBrainz).

final class AlbumFallbackArtworkFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<String?>,
          ({String title, String? artist})
        > {
  AlbumFallbackArtworkFamily._()
    : super(
        retry: null,
        name: r'albumFallbackArtworkProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Fallback cover URL for a library album card that has no `artId` from its
  /// own source (Apple Music -> Pulsar/MusicBrainz).

  AlbumFallbackArtworkProvider call({required String title, String? artist}) =>
      AlbumFallbackArtworkProvider._(
        argument: (title: title, artist: artist),
        from: this,
      );

  @override
  String toString() => r'albumFallbackArtworkProvider';
}

/// Fallback cover URL for a track row (such as Pulsar's Taste top tracks)
/// when the aggregated scrobble row carried no `artwork_url`.

@ProviderFor(trackFallbackArtwork)
final trackFallbackArtworkProvider = TrackFallbackArtworkFamily._();

/// Fallback cover URL for a track row (such as Pulsar's Taste top tracks)
/// when the aggregated scrobble row carried no `artwork_url`.

final class TrackFallbackArtworkProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// Fallback cover URL for a track row (such as Pulsar's Taste top tracks)
  /// when the aggregated scrobble row carried no `artwork_url`.
  TrackFallbackArtworkProvider._({
    required TrackFallbackArtworkFamily super.from,
    required ({String title, String? artist}) super.argument,
  }) : super(
         retry: null,
         name: r'trackFallbackArtworkProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$trackFallbackArtworkHash();

  @override
  String toString() {
    return r'trackFallbackArtworkProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as ({String title, String? artist});
    return trackFallbackArtwork(
      ref,
      title: argument.title,
      artist: argument.artist,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TrackFallbackArtworkProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$trackFallbackArtworkHash() =>
    r'8afd2a87da7ce4bbfc77effea26308d29441fd80';

/// Fallback cover URL for a track row (such as Pulsar's Taste top tracks)
/// when the aggregated scrobble row carried no `artwork_url`.

final class TrackFallbackArtworkFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<String?>,
          ({String title, String? artist})
        > {
  TrackFallbackArtworkFamily._()
    : super(
        retry: null,
        name: r'trackFallbackArtworkProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Fallback cover URL for a track row (such as Pulsar's Taste top tracks)
  /// when the aggregated scrobble row carried no `artwork_url`.

  TrackFallbackArtworkProvider call({required String title, String? artist}) =>
      TrackFallbackArtworkProvider._(
        argument: (title: title, artist: artist),
        from: this,
      );

  @override
  String toString() => r'trackFallbackArtworkProvider';
}
