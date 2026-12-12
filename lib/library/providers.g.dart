// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The device's copy of the last answer every list page showed.
///
/// One store for the whole app, built from the database every source already
/// shares. Null without a database, exactly like [libraryCatalogProvider]: a
/// machine that could not open one reads from the network only.

@ProviderFor(snapshotCache)
final snapshotCacheProvider = SnapshotCacheProvider._();

/// The device's copy of the last answer every list page showed.
///
/// One store for the whole app, built from the database every source already
/// shares. Null without a database, exactly like [libraryCatalogProvider]: a
/// machine that could not open one reads from the network only.

final class SnapshotCacheProvider
    extends $FunctionalProvider<SnapshotCache?, SnapshotCache?, SnapshotCache?>
    with $Provider<SnapshotCache?> {
  /// The device's copy of the last answer every list page showed.
  ///
  /// One store for the whole app, built from the database every source already
  /// shares. Null without a database, exactly like [libraryCatalogProvider]: a
  /// machine that could not open one reads from the network only.
  SnapshotCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'snapshotCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$snapshotCacheHash();

  @$internal
  @override
  $ProviderElement<SnapshotCache?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SnapshotCache? create(Ref ref) {
    return snapshotCache(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SnapshotCache? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SnapshotCache?>(value),
    );
  }
}

String _$snapshotCacheHash() => r'7957004b81300570c009e47e75b1dc0970604a03';

/// The app-storage root for Local Files libraries, injected by `main` once the
/// platform has told the app its support directory. Null in tests and on a
/// platform that cannot provide one, which simply means a library created
/// without a chosen folder cannot be made.

@ProviderFor(localLibraryPath)
final localLibraryPathProvider = LocalLibraryPathProvider._();

/// The app-storage root for Local Files libraries, injected by `main` once the
/// platform has told the app its support directory. Null in tests and on a
/// platform that cannot provide one, which simply means a library created
/// without a chosen folder cannot be made.

final class LocalLibraryPathProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  /// The app-storage root for Local Files libraries, injected by `main` once the
  /// platform has told the app its support directory. Null in tests and on a
  /// platform that cannot provide one, which simply means a library created
  /// without a chosen folder cannot be made.
  LocalLibraryPathProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'localLibraryPathProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$localLibraryPathHash();

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    return localLibraryPath(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$localLibraryPathHash() => r'feb22e537a027a5fee048fe0a0b61b1bec4e0cd9';

/// Every Local Files library this device owns, in the order the user created
/// them.
///
/// A local library is a stored [SourceConfig] like a server, so it has a name
/// and a folder the user chose (or one in app storage). It is always readable,
/// even offline, which is why it is not filtered by connectivity.

@ProviderFor(localLibraries)
final localLibrariesProvider = LocalLibrariesProvider._();

/// Every Local Files library this device owns, in the order the user created
/// them.
///
/// A local library is a stored [SourceConfig] like a server, so it has a name
/// and a folder the user chose (or one in app storage). It is always readable,
/// even offline, which is why it is not filtered by connectivity.

final class LocalLibrariesProvider
    extends
        $FunctionalProvider<
          List<LocalLibrarySource>,
          List<LocalLibrarySource>,
          List<LocalLibrarySource>
        >
    with $Provider<List<LocalLibrarySource>> {
  /// Every Local Files library this device owns, in the order the user created
  /// them.
  ///
  /// A local library is a stored [SourceConfig] like a server, so it has a name
  /// and a folder the user chose (or one in app storage). It is always readable,
  /// even offline, which is why it is not filtered by connectivity.
  LocalLibrariesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'localLibrariesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$localLibrariesHash();

  @$internal
  @override
  $ProviderElement<List<LocalLibrarySource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<LocalLibrarySource> create(Ref ref) {
    return localLibraries(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LocalLibrarySource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LocalLibrarySource>>(value),
    );
  }
}

String _$localLibrariesHash() => r'7820247eb22494a123bab77578e6a04fa745b693';

/// Every connected server or account, in the order the user added them.
///
/// Local Files libraries are excluded: [localLibrariesProvider] owns them, and
/// [librarySourcesWithLocalProvider] is what reads from when both should be
/// present.

@ProviderFor(librarySources)
final librarySourcesProvider = LibrarySourcesProvider._();

/// Every connected server or account, in the order the user added them.
///
/// Local Files libraries are excluded: [localLibrariesProvider] owns them, and
/// [librarySourcesWithLocalProvider] is what reads from when both should be
/// present.

final class LibrarySourcesProvider
    extends
        $FunctionalProvider<
          List<LibrarySource>,
          List<LibrarySource>,
          List<LibrarySource>
        >
    with $Provider<List<LibrarySource>> {
  /// Every connected server or account, in the order the user added them.
  ///
  /// Local Files libraries are excluded: [localLibrariesProvider] owns them, and
  /// [librarySourcesWithLocalProvider] is what reads from when both should be
  /// present.
  LibrarySourcesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'librarySourcesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$librarySourcesHash();

  @$internal
  @override
  $ProviderElement<List<LibrarySource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<LibrarySource> create(Ref ref) {
    return librarySources(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LibrarySource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LibrarySource>>(value),
    );
  }
}

String _$librarySourcesHash() => r'e76576661c5bac84a8bea66beb4e07decba1de52';

/// Providers contributed by installed plugins, empty when none is installed.
///
/// Reads the process-wide host and rebuilds when it changes, so installing a
/// plugin mid-session updates the setup picker and the settings card without a
/// restart. Nothing else in the library chain changes: a plugin source is an
/// ordinary stored config, resolved by `librarySourceFromConfig`.

@ProviderFor(pluginProviders)
final pluginProvidersProvider = PluginProvidersProvider._();

/// Providers contributed by installed plugins, empty when none is installed.
///
/// Reads the process-wide host and rebuilds when it changes, so installing a
/// plugin mid-session updates the setup picker and the settings card without a
/// restart. Nothing else in the library chain changes: a plugin source is an
/// ordinary stored config, resolved by `librarySourceFromConfig`.

final class PluginProvidersProvider
    extends
        $FunctionalProvider<
          List<PluginProvider>,
          List<PluginProvider>,
          List<PluginProvider>
        >
    with $Provider<List<PluginProvider>> {
  /// Providers contributed by installed plugins, empty when none is installed.
  ///
  /// Reads the process-wide host and rebuilds when it changes, so installing a
  /// plugin mid-session updates the setup picker and the settings card without a
  /// restart. Nothing else in the library chain changes: a plugin source is an
  /// ordinary stored config, resolved by `librarySourceFromConfig`.
  PluginProvidersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pluginProvidersProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pluginProvidersHash();

  @$internal
  @override
  $ProviderElement<List<PluginProvider>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<PluginProvider> create(Ref ref) {
    return pluginProviders(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<PluginProvider> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<PluginProvider>>(value),
    );
  }
}

String _$pluginProvidersHash() => r'afdd45d1ea4bcd6c68acd0e318ae9fa28466cba5';

/// The servers that can be reached right now.
///
/// Offline, a server is still *connected* — its credentials, its identity and
/// its rows stay exactly as they were — but it cannot answer a read. Removing
/// it from the fan-out is what keeps every list page from spending its first
/// seconds on requests that can only fail.

@ProviderFor(reachableLibrarySources)
final reachableLibrarySourcesProvider = ReachableLibrarySourcesProvider._();

/// The servers that can be reached right now.
///
/// Offline, a server is still *connected* — its credentials, its identity and
/// its rows stay exactly as they were — but it cannot answer a read. Removing
/// it from the fan-out is what keeps every list page from spending its first
/// seconds on requests that can only fail.

final class ReachableLibrarySourcesProvider
    extends
        $FunctionalProvider<
          List<LibrarySource>,
          List<LibrarySource>,
          List<LibrarySource>
        >
    with $Provider<List<LibrarySource>> {
  /// The servers that can be reached right now.
  ///
  /// Offline, a server is still *connected* — its credentials, its identity and
  /// its rows stay exactly as they were — but it cannot answer a read. Removing
  /// it from the fan-out is what keeps every list page from spending its first
  /// seconds on requests that can only fail.
  ReachableLibrarySourcesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reachableLibrarySourcesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reachableLibrarySourcesHash();

  @$internal
  @override
  $ProviderElement<List<LibrarySource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<LibrarySource> create(Ref ref) {
    return reachableLibrarySources(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LibrarySource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LibrarySource>>(value),
    );
  }
}

String _$reachableLibrarySourcesHash() =>
    r'9282a3d39caf0d0c0993bb2036263dbd330f2632';

/// Everything that can serve music right now: Local Files libraries first,
/// then the reachable servers.
///
/// Local files come first because they are the ones guaranteed to answer; a
/// dead server must not push a device's own music down a merged list.

@ProviderFor(librarySourcesWithLocal)
final librarySourcesWithLocalProvider = LibrarySourcesWithLocalProvider._();

/// Everything that can serve music right now: Local Files libraries first,
/// then the reachable servers.
///
/// Local files come first because they are the ones guaranteed to answer; a
/// dead server must not push a device's own music down a merged list.

final class LibrarySourcesWithLocalProvider
    extends
        $FunctionalProvider<
          List<LibrarySource>,
          List<LibrarySource>,
          List<LibrarySource>
        >
    with $Provider<List<LibrarySource>> {
  /// Everything that can serve music right now: Local Files libraries first,
  /// then the reachable servers.
  ///
  /// Local files come first because they are the ones guaranteed to answer; a
  /// dead server must not push a device's own music down a merged list.
  LibrarySourcesWithLocalProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'librarySourcesWithLocalProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$librarySourcesWithLocalHash();

  @$internal
  @override
  $ProviderElement<List<LibrarySource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<LibrarySource> create(Ref ref) {
    return librarySourcesWithLocal(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LibrarySource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LibrarySource>>(value),
    );
  }
}

String _$librarySourcesWithLocalHash() =>
    r'aa5cee3d33b962f92c1f7d1c68965f5772d0a33a';

/// Every connected source keyed by id, reachable or not.
///
/// This is the map for *identifying* things: a pending scrobble's stable track
/// key, a stored row's cover URL, the library a session queue came from. Those
/// answers must not change when the network drops, or an offline play would be
/// recorded under a different identity than the same play online.

@ProviderFor(librarySourceById)
final librarySourceByIdProvider = LibrarySourceByIdProvider._();

/// Every connected source keyed by id, reachable or not.
///
/// This is the map for *identifying* things: a pending scrobble's stable track
/// key, a stored row's cover URL, the library a session queue came from. Those
/// answers must not change when the network drops, or an offline play would be
/// recorded under a different identity than the same play online.

final class LibrarySourceByIdProvider
    extends
        $FunctionalProvider<
          Map<String, LibrarySource>,
          Map<String, LibrarySource>,
          Map<String, LibrarySource>
        >
    with $Provider<Map<String, LibrarySource>> {
  /// Every connected source keyed by id, reachable or not.
  ///
  /// This is the map for *identifying* things: a pending scrobble's stable track
  /// key, a stored row's cover URL, the library a session queue came from. Those
  /// answers must not change when the network drops, or an offline play would be
  /// recorded under a different identity than the same play online.
  LibrarySourceByIdProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'librarySourceByIdProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$librarySourceByIdHash();

  @$internal
  @override
  $ProviderElement<Map<String, LibrarySource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<String, LibrarySource> create(Ref ref) {
    return librarySourceById(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, LibrarySource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, LibrarySource>>(value),
    );
  }
}

String _$librarySourceByIdHash() => r'571e00a7a6093158a613499a407bf06fabde9a69';

/// The device's copy of every library's answers: what makes a screen show
/// what it last showed when the network is gone.
///
/// Built from the database, which every source already shares, so no second
/// storage decision had to be made for it. Null without a database, exactly
/// like [libraryCatalogProvider]: the app then reads from the network only.

@ProviderFor(responseCache)
final responseCacheProvider = ResponseCacheProvider._();

/// The device's copy of every library's answers: what makes a screen show
/// what it last showed when the network is gone.
///
/// Built from the database, which every source already shares, so no second
/// storage decision had to be made for it. Null without a database, exactly
/// like [libraryCatalogProvider]: the app then reads from the network only.

final class ResponseCacheProvider
    extends $FunctionalProvider<ResponseCache?, ResponseCache?, ResponseCache?>
    with $Provider<ResponseCache?> {
  /// The device's copy of every library's answers: what makes a screen show
  /// what it last showed when the network is gone.
  ///
  /// Built from the database, which every source already shares, so no second
  /// storage decision had to be made for it. Null without a database, exactly
  /// like [libraryCatalogProvider]: the app then reads from the network only.
  ResponseCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'responseCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$responseCacheHash();

  @$internal
  @override
  $ProviderElement<ResponseCache?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ResponseCache? create(Ref ref) {
    return responseCache(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ResponseCache? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ResponseCache?>(value),
    );
  }
}

String _$responseCacheHash() => r'b9072489a2b2040c441a76b6b528c696feb02351';

/// How many answers are cached and how many bytes they take, for Settings.
///
/// Both layers count: the per-request answers an adapter replays, and the
/// per-page snapshots a cold start draws. A row that counted one of them would
/// say "nothing saved" while a launch still had something to show.

@ProviderFor(responseCacheTotals)
final responseCacheTotalsProvider = ResponseCacheTotalsProvider._();

/// How many answers are cached and how many bytes they take, for Settings.
///
/// Both layers count: the per-request answers an adapter replays, and the
/// per-page snapshots a cold start draws. A row that counted one of them would
/// say "nothing saved" while a launch still had something to show.

final class ResponseCacheTotalsProvider
    extends
        $FunctionalProvider<
          AsyncValue<({int bytes, int count})>,
          ({int bytes, int count}),
          FutureOr<({int bytes, int count})>
        >
    with
        $FutureModifier<({int bytes, int count})>,
        $FutureProvider<({int bytes, int count})> {
  /// How many answers are cached and how many bytes they take, for Settings.
  ///
  /// Both layers count: the per-request answers an adapter replays, and the
  /// per-page snapshots a cold start draws. A row that counted one of them would
  /// say "nothing saved" while a launch still had something to show.
  ResponseCacheTotalsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'responseCacheTotalsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$responseCacheTotalsHash();

  @$internal
  @override
  $FutureProviderElement<({int bytes, int count})> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<({int bytes, int count})> create(Ref ref) {
    return responseCacheTotals(ref);
  }
}

String _$responseCacheTotalsHash() =>
    r'e6a7a97f8210654a1029cf31c7aa3e83f658831b';

/// The last failure of each source, so settings can show why it went quiet.

@ProviderFor(SourceFailures)
final sourceFailuresProvider = SourceFailuresProvider._();

/// The last failure of each source, so settings can show why it went quiet.
final class SourceFailuresProvider
    extends $NotifierProvider<SourceFailures, Map<String, String>> {
  /// The last failure of each source, so settings can show why it went quiet.
  SourceFailuresProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sourceFailuresProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sourceFailuresHash();

  @$internal
  @override
  SourceFailures create() => SourceFailures();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, String>>(value),
    );
  }
}

String _$sourceFailuresHash() => r'6a04ff6d3a92be569558c3806095321d726b4a99';

/// The last failure of each source, so settings can show why it went quiet.

abstract class _$SourceFailures extends $Notifier<Map<String, String>> {
  Map<String, String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Map<String, String>, Map<String, String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, String>, Map<String, String>>,
              Map<String, String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Folds every read into the local library, so songs are adopted as the user
/// browses rather than waiting for a full sync that does not exist yet.
///
/// Adoption is fire-and-forget: a read must never be slower, or fail, because
/// the local database did, and a song that was not adopted is picked up by the
/// next read that mentions it.

@ProviderFor(libraryAggregator)
final libraryAggregatorProvider = LibraryAggregatorProvider._();

/// Folds every read into the local library, so songs are adopted as the user
/// browses rather than waiting for a full sync that does not exist yet.
///
/// Adoption is fire-and-forget: a read must never be slower, or fail, because
/// the local database did, and a song that was not adopted is picked up by the
/// next read that mentions it.

final class LibraryAggregatorProvider
    extends
        $FunctionalProvider<
          LibraryAggregator,
          LibraryAggregator,
          LibraryAggregator
        >
    with $Provider<LibraryAggregator> {
  /// Folds every read into the local library, so songs are adopted as the user
  /// browses rather than waiting for a full sync that does not exist yet.
  ///
  /// Adoption is fire-and-forget: a read must never be slower, or fail, because
  /// the local database did, and a song that was not adopted is picked up by the
  /// next read that mentions it.
  LibraryAggregatorProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryAggregatorProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryAggregatorHash();

  @$internal
  @override
  $ProviderElement<LibraryAggregator> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LibraryAggregator create(Ref ref) {
    return libraryAggregator(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LibraryAggregator value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LibraryAggregator>(value),
    );
  }
}

String _$libraryAggregatorHash() => r'eee9f2ea764a150151b99989a0532e49ad189996';

/// Recently added albums, merged across every library.
///
/// Snapshot first: the shelf is the page's own headline, and an empty grid for
/// the length of a server round trip is what this avoids.

@ProviderFor(RecentAlbums)
final recentAlbumsProvider = RecentAlbumsProvider._();

/// Recently added albums, merged across every library.
///
/// Snapshot first: the shelf is the page's own headline, and an empty grid for
/// the length of a server round trip is what this avoids.
final class RecentAlbumsProvider
    extends $AsyncNotifierProvider<RecentAlbums, List<LibraryAlbum>> {
  /// Recently added albums, merged across every library.
  ///
  /// Snapshot first: the shelf is the page's own headline, and an empty grid for
  /// the length of a server round trip is what this avoids.
  RecentAlbumsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recentAlbumsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recentAlbumsHash();

  @$internal
  @override
  RecentAlbums create() => RecentAlbums();
}

String _$recentAlbumsHash() => r'bd02d90c00aa8522554033f9c1c7fdae212e37e0';

/// Recently added albums, merged across every library.
///
/// Snapshot first: the shelf is the page's own headline, and an empty grid for
/// the length of a server round trip is what this avoids.

abstract class _$RecentAlbums extends $AsyncNotifier<List<LibraryAlbum>> {
  FutureOr<List<LibraryAlbum>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibraryAlbum>>, List<LibraryAlbum>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibraryAlbum>>, List<LibraryAlbum>>,
              AsyncValue<List<LibraryAlbum>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Songs from a random draw, used as the browse page's instant-play shelf.
///
/// The draw is stored like any other list: a different set on the next launch
/// is what a random shelf means, and having one at all on the first frame is
/// the point.

@ProviderFor(RandomSongs)
final randomSongsProvider = RandomSongsProvider._();

/// Songs from a random draw, used as the browse page's instant-play shelf.
///
/// The draw is stored like any other list: a different set on the next launch
/// is what a random shelf means, and having one at all on the first frame is
/// the point.
final class RandomSongsProvider
    extends $AsyncNotifierProvider<RandomSongs, List<LibrarySong>> {
  /// Songs from a random draw, used as the browse page's instant-play shelf.
  ///
  /// The draw is stored like any other list: a different set on the next launch
  /// is what a random shelf means, and having one at all on the first frame is
  /// the point.
  RandomSongsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'randomSongsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$randomSongsHash();

  @$internal
  @override
  RandomSongs create() => RandomSongs();
}

String _$randomSongsHash() => r'065c32489fc5d77c7898493ff7bf292fe6038b56';

/// Songs from a random draw, used as the browse page's instant-play shelf.
///
/// The draw is stored like any other list: a different set on the next launch
/// is what a random shelf means, and having one at all on the first frame is
/// the point.

abstract class _$RandomSongs extends $AsyncNotifier<List<LibrarySong>> {
  FutureOr<List<LibrarySong>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibrarySong>>, List<LibrarySong>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibrarySong>>, List<LibrarySong>>,
              AsyncValue<List<LibrarySong>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The user's playlists, merged across every library.

@ProviderFor(Playlists)
final playlistsProvider = PlaylistsProvider._();

/// The user's playlists, merged across every library.
final class PlaylistsProvider
    extends $AsyncNotifierProvider<Playlists, List<LibraryPlaylist>> {
  /// The user's playlists, merged across every library.
  PlaylistsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'playlistsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$playlistsHash();

  @$internal
  @override
  Playlists create() => Playlists();
}

String _$playlistsHash() => r'4f420d103ad62bc8c652772b49a75605ffdbf8b9';

/// The user's playlists, merged across every library.

abstract class _$Playlists extends $AsyncNotifier<List<LibraryPlaylist>> {
  FutureOr<List<LibraryPlaylist>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<List<LibraryPlaylist>>, List<LibraryPlaylist>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<LibraryPlaylist>>,
                List<LibraryPlaylist>
              >,
              AsyncValue<List<LibraryPlaylist>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The shelves the connected libraries curate themselves, in source order.
///
/// Only a source that owns a cloud account has anything here (Apple Music's
/// personal mixes, heavy rotation and station suggestions); a server library
/// contributes nothing, and the page's own shelves carry it.

@ProviderFor(LandingShelves)
final landingShelvesProvider = LandingShelvesProvider._();

/// The shelves the connected libraries curate themselves, in source order.
///
/// Only a source that owns a cloud account has anything here (Apple Music's
/// personal mixes, heavy rotation and station suggestions); a server library
/// contributes nothing, and the page's own shelves carry it.
final class LandingShelvesProvider
    extends $AsyncNotifierProvider<LandingShelves, List<LandingShelf>> {
  /// The shelves the connected libraries curate themselves, in source order.
  ///
  /// Only a source that owns a cloud account has anything here (Apple Music's
  /// personal mixes, heavy rotation and station suggestions); a server library
  /// contributes nothing, and the page's own shelves carry it.
  LandingShelvesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'landingShelvesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$landingShelvesHash();

  @$internal
  @override
  LandingShelves create() => LandingShelves();
}

String _$landingShelvesHash() => r'9ecabb0fe459ab225ce2fb50bede01d197f5f843';

/// The shelves the connected libraries curate themselves, in source order.
///
/// Only a source that owns a cloud account has anything here (Apple Music's
/// personal mixes, heavy rotation and station suggestions); a server library
/// contributes nothing, and the page's own shelves carry it.

abstract class _$LandingShelves extends $AsyncNotifier<List<LandingShelf>> {
  FutureOr<List<LandingShelf>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LandingShelf>>, List<LandingShelf>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LandingShelf>>, List<LandingShelf>>,
              AsyncValue<List<LandingShelf>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What each connected account says about itself, for the row that manages
/// that connection. Empty when no source has anything of its own to report.

@ProviderFor(LibraryDigests)
final libraryDigestsProvider = LibraryDigestsProvider._();

/// What each connected account says about itself, for the row that manages
/// that connection. Empty when no source has anything of its own to report.
final class LibraryDigestsProvider
    extends $AsyncNotifierProvider<LibraryDigests, List<LibraryDigest>> {
  /// What each connected account says about itself, for the row that manages
  /// that connection. Empty when no source has anything of its own to report.
  LibraryDigestsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryDigestsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryDigestsHash();

  @$internal
  @override
  LibraryDigests create() => LibraryDigests();
}

String _$libraryDigestsHash() => r'927e5f34009f4e92403dda5730b824f5913a69b8';

/// What each connected account says about itself, for the row that manages
/// that connection. Empty when no source has anything of its own to report.

abstract class _$LibraryDigests extends $AsyncNotifier<List<LibraryDigest>> {
  FutureOr<List<LibraryDigest>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibraryDigest>>, List<LibraryDigest>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibraryDigest>>, List<LibraryDigest>>,
              AsyncValue<List<LibraryDigest>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The stores that can be searched beyond what the account already holds.

@ProviderFor(extendableSources)
final extendableSourcesProvider = ExtendableSourcesProvider._();

/// The stores that can be searched beyond what the account already holds.

final class ExtendableSourcesProvider
    extends
        $FunctionalProvider<
          List<ExtendableSource>,
          List<ExtendableSource>,
          List<ExtendableSource>
        >
    with $Provider<List<ExtendableSource>> {
  /// The stores that can be searched beyond what the account already holds.
  ExtendableSourcesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'extendableSourcesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$extendableSourcesHash();

  @$internal
  @override
  $ProviderElement<List<ExtendableSource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<ExtendableSource> create(Ref ref) {
    return extendableSources(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<ExtendableSource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<ExtendableSource>>(value),
    );
  }
}

String _$extendableSourcesHash() => r'8365582f858d6cd6c675e6b4904907643b1d404f';

/// A store search, fanned out over every library that has a store.
///
/// Empty query = no request: the field is the whole flow, so typing is what
/// asks. Results are emitted as each store answers, so a fast store is not
/// held back by a slow one; the merged empty answer is emitted only once every
/// store has had its say.

@ProviderFor(catalogSearch)
final catalogSearchProvider = CatalogSearchFamily._();

/// A store search, fanned out over every library that has a store.
///
/// Empty query = no request: the field is the whole flow, so typing is what
/// asks. Results are emitted as each store answers, so a fast store is not
/// held back by a slow one; the merged empty answer is emitted only once every
/// store has had its say.

final class CatalogSearchProvider
    extends
        $FunctionalProvider<
          AsyncValue<CatalogSearch>,
          CatalogSearch,
          Stream<CatalogSearch>
        >
    with $FutureModifier<CatalogSearch>, $StreamProvider<CatalogSearch> {
  /// A store search, fanned out over every library that has a store.
  ///
  /// Empty query = no request: the field is the whole flow, so typing is what
  /// asks. Results are emitted as each store answers, so a fast store is not
  /// held back by a slow one; the merged empty answer is emitted only once every
  /// store has had its say.
  CatalogSearchProvider._({
    required CatalogSearchFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'catalogSearchProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$catalogSearchHash();

  @override
  String toString() {
    return r'catalogSearchProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<CatalogSearch> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<CatalogSearch> create(Ref ref) {
    final argument = this.argument as String;
    return catalogSearch(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is CatalogSearchProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$catalogSearchHash() => r'0861a7c02c95d718360ec9d47d06023e9dde836d';

/// A store search, fanned out over every library that has a store.
///
/// Empty query = no request: the field is the whole flow, so typing is what
/// asks. Results are emitted as each store answers, so a fast store is not
/// held back by a slow one; the merged empty answer is emitted only once every
/// store has had its say.

final class CatalogSearchFamily extends $Family
    with $FunctionalFamilyOverride<Stream<CatalogSearch>, String> {
  CatalogSearchFamily._()
    : super(
        retry: null,
        name: r'catalogSearchProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A store search, fanned out over every library that has a store.
  ///
  /// Empty query = no request: the field is the whole flow, so typing is what
  /// asks. Results are emitted as each store answers, so a fast store is not
  /// held back by a slow one; the merged empty answer is emitted only once every
  /// store has had its say.

  CatalogSearchProvider call(String query) =>
      CatalogSearchProvider._(argument: query, from: this);

  @override
  String toString() => r'catalogSearchProvider';
}

/// Adds catalog items to the account that owns the store they came from.
///
/// A write, and the one place the app changes the user's account: it is only
/// ever reached from an explicit action, never from a read or a play.

@ProviderFor(LibraryEditor)
final libraryEditorProvider = LibraryEditorProvider._();

/// Adds catalog items to the account that owns the store they came from.
///
/// A write, and the one place the app changes the user's account: it is only
/// ever reached from an explicit action, never from a read or a play.
final class LibraryEditorProvider
    extends $NotifierProvider<LibraryEditor, void> {
  /// Adds catalog items to the account that owns the store they came from.
  ///
  /// A write, and the one place the app changes the user's account: it is only
  /// ever reached from an explicit action, never from a read or a play.
  LibraryEditorProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryEditorProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryEditorHash();

  @$internal
  @override
  LibraryEditor create() => LibraryEditor();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$libraryEditorHash() => r'9b0b2ae37726c8dc5475901b69dbe4cd1f4be002';

/// Adds catalog items to the account that owns the store they came from.
///
/// A write, and the one place the app changes the user's account: it is only
/// ever reached from an explicit action, never from a read or a play.

abstract class _$LibraryEditor extends $Notifier<void> {
  void build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<void, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<void, void>,
              void,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Every connected library's copy of one song, for the "other versions" sheet.
///
/// The lookup itself is [findCopies]: playback asks the same question when a
/// provider only sells a trial excerpt, so the two answers can never disagree
/// about which libraries hold the track.
///
/// Auto-disposed: the sheet is opened for one track and closed again.

@ProviderFor(songCopies)
final songCopiesProvider = SongCopiesFamily._();

/// Every connected library's copy of one song, for the "other versions" sheet.
///
/// The lookup itself is [findCopies]: playback asks the same question when a
/// provider only sells a trial excerpt, so the two answers can never disagree
/// about which libraries hold the track.
///
/// Auto-disposed: the sheet is opened for one track and closed again.

final class SongCopiesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<TrackCopy>>,
          List<TrackCopy>,
          FutureOr<List<TrackCopy>>
        >
    with $FutureModifier<List<TrackCopy>>, $FutureProvider<List<TrackCopy>> {
  /// Every connected library's copy of one song, for the "other versions" sheet.
  ///
  /// The lookup itself is [findCopies]: playback asks the same question when a
  /// provider only sells a trial excerpt, so the two answers can never disagree
  /// about which libraries hold the track.
  ///
  /// Auto-disposed: the sheet is opened for one track and closed again.
  SongCopiesProvider._({
    required SongCopiesFamily super.from,
    required TrackLookup super.argument,
  }) : super(
         retry: null,
         name: r'songCopiesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$songCopiesHash();

  @override
  String toString() {
    return r'songCopiesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<TrackCopy>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<TrackCopy>> create(Ref ref) {
    final argument = this.argument as TrackLookup;
    return songCopies(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SongCopiesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$songCopiesHash() => r'c034a606ed6de8ecc77c692b051ab79e95d4f7f1';

/// Every connected library's copy of one song, for the "other versions" sheet.
///
/// The lookup itself is [findCopies]: playback asks the same question when a
/// provider only sells a trial excerpt, so the two answers can never disagree
/// about which libraries hold the track.
///
/// Auto-disposed: the sheet is opened for one track and closed again.

final class SongCopiesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<TrackCopy>>, TrackLookup> {
  SongCopiesFamily._()
    : super(
        retry: null,
        name: r'songCopiesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Every connected library's copy of one song, for the "other versions" sheet.
  ///
  /// The lookup itself is [findCopies]: playback asks the same question when a
  /// provider only sells a trial excerpt, so the two answers can never disagree
  /// about which libraries hold the track.
  ///
  /// Auto-disposed: the sheet is opened for one track and closed again.

  SongCopiesProvider call(TrackLookup lookup) =>
      SongCopiesProvider._(argument: lookup, from: this);

  @override
  String toString() => r'songCopiesProvider';
}

/// Songs of one album, read straight from its own source.
///
/// A stored copy answers first: a record page is often opened on a cold start
/// (a share link, a shelf drawn off a snapshot), and its own source is the one
/// call the page cannot do without.

@ProviderFor(AlbumSongs)
final albumSongsProvider = AlbumSongsFamily._();

/// Songs of one album, read straight from its own source.
///
/// A stored copy answers first: a record page is often opened on a cold start
/// (a share link, a shelf drawn off a snapshot), and its own source is the one
/// call the page cannot do without.
final class AlbumSongsProvider
    extends $AsyncNotifierProvider<AlbumSongs, List<LibrarySong>> {
  /// Songs of one album, read straight from its own source.
  ///
  /// A stored copy answers first: a record page is often opened on a cold start
  /// (a share link, a shelf drawn off a snapshot), and its own source is the one
  /// call the page cannot do without.
  AlbumSongsProvider._({
    required AlbumSongsFamily super.from,
    required LibraryRef super.argument,
  }) : super(
         retry: null,
         name: r'albumSongsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$albumSongsHash();

  @override
  String toString() {
    return r'albumSongsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  AlbumSongs create() => AlbumSongs();

  @override
  bool operator ==(Object other) {
    return other is AlbumSongsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$albumSongsHash() => r'e788d6f941b5c34021df98070f47a4bf9c7d3f0e';

/// Songs of one album, read straight from its own source.
///
/// A stored copy answers first: a record page is often opened on a cold start
/// (a share link, a shelf drawn off a snapshot), and its own source is the one
/// call the page cannot do without.

final class AlbumSongsFamily extends $Family
    with
        $ClassFamilyOverride<
          AlbumSongs,
          AsyncValue<List<LibrarySong>>,
          List<LibrarySong>,
          FutureOr<List<LibrarySong>>,
          LibraryRef
        > {
  AlbumSongsFamily._()
    : super(
        retry: null,
        name: r'albumSongsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Songs of one album, read straight from its own source.
  ///
  /// A stored copy answers first: a record page is often opened on a cold start
  /// (a share link, a shelf drawn off a snapshot), and its own source is the one
  /// call the page cannot do without.

  AlbumSongsProvider call(LibraryRef album) =>
      AlbumSongsProvider._(argument: album, from: this);

  @override
  String toString() => r'albumSongsProvider';
}

/// Songs of one album, read straight from its own source.
///
/// A stored copy answers first: a record page is often opened on a cold start
/// (a share link, a shelf drawn off a snapshot), and its own source is the one
/// call the page cannot do without.

abstract class _$AlbumSongs extends $AsyncNotifier<List<LibrarySong>> {
  late final _$args = ref.$arg as LibraryRef;
  LibraryRef get album => _$args;

  FutureOr<List<LibrarySong>> build(LibraryRef album);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibrarySong>>, List<LibrarySong>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibrarySong>>, List<LibrarySong>>,
              AsyncValue<List<LibrarySong>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// One album as its own source describes it, independent of its tracks.
///
/// A store album the account never added answers with no tracklist but is
/// still a record with a name, a year and a cover — which is what the album
/// page's hero needs to draw when the library has nothing to list. Null when
/// the source is gone or does not know the id; the page then falls back to
/// what its route carried.

@ProviderFor(albumInfo)
final albumInfoProvider = AlbumInfoFamily._();

/// One album as its own source describes it, independent of its tracks.
///
/// A store album the account never added answers with no tracklist but is
/// still a record with a name, a year and a cover — which is what the album
/// page's hero needs to draw when the library has nothing to list. Null when
/// the source is gone or does not know the id; the page then falls back to
/// what its route carried.

final class AlbumInfoProvider
    extends
        $FunctionalProvider<
          AsyncValue<LibraryAlbum?>,
          LibraryAlbum?,
          FutureOr<LibraryAlbum?>
        >
    with $FutureModifier<LibraryAlbum?>, $FutureProvider<LibraryAlbum?> {
  /// One album as its own source describes it, independent of its tracks.
  ///
  /// A store album the account never added answers with no tracklist but is
  /// still a record with a name, a year and a cover — which is what the album
  /// page's hero needs to draw when the library has nothing to list. Null when
  /// the source is gone or does not know the id; the page then falls back to
  /// what its route carried.
  AlbumInfoProvider._({
    required AlbumInfoFamily super.from,
    required LibraryRef super.argument,
  }) : super(
         retry: null,
         name: r'albumInfoProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$albumInfoHash();

  @override
  String toString() {
    return r'albumInfoProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<LibraryAlbum?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LibraryAlbum?> create(Ref ref) {
    final argument = this.argument as LibraryRef;
    return albumInfo(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AlbumInfoProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$albumInfoHash() => r'46b912f077d6f4b4c90f833d746fa839488171ff';

/// One album as its own source describes it, independent of its tracks.
///
/// A store album the account never added answers with no tracklist but is
/// still a record with a name, a year and a cover — which is what the album
/// page's hero needs to draw when the library has nothing to list. Null when
/// the source is gone or does not know the id; the page then falls back to
/// what its route carried.

final class AlbumInfoFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<LibraryAlbum?>, LibraryRef> {
  AlbumInfoFamily._()
    : super(
        retry: null,
        name: r'albumInfoProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One album as its own source describes it, independent of its tracks.
  ///
  /// A store album the account never added answers with no tracklist but is
  /// still a record with a name, a year and a cover — which is what the album
  /// page's hero needs to draw when the library has nothing to list. Null when
  /// the source is gone or does not know the id; the page then falls back to
  /// what its route carried.

  AlbumInfoProvider call(LibraryRef album) =>
      AlbumInfoProvider._(argument: album, from: this);

  @override
  String toString() => r'albumInfoProvider';
}

@ProviderFor(albumTracks)
final albumTracksProvider = AlbumTracksFamily._();

final class AlbumTracksProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<LibrarySong>>,
          List<LibrarySong>,
          FutureOr<List<LibrarySong>>
        >
    with
        $FutureModifier<List<LibrarySong>>,
        $FutureProvider<List<LibrarySong>> {
  AlbumTracksProvider._({
    required AlbumTracksFamily super.from,
    required AlbumTracksTarget super.argument,
  }) : super(
         retry: null,
         name: r'albumTracksProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$albumTracksHash();

  @override
  String toString() {
    return r'albumTracksProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<LibrarySong>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<LibrarySong>> create(Ref ref) {
    final argument = this.argument as AlbumTracksTarget;
    return albumTracks(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AlbumTracksProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$albumTracksHash() => r'dfb125d67e1f27fc35ef6cd6892f2275c4fa9f0b';

final class AlbumTracksFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<LibrarySong>>,
          AlbumTracksTarget
        > {
  AlbumTracksFamily._()
    : super(
        retry: null,
        name: r'albumTracksProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  AlbumTracksProvider call(AlbumTracksTarget target) =>
      AlbumTracksProvider._(argument: target, from: this);

  @override
  String toString() => r'albumTracksProvider';
}

/// Songs of one playlist, read straight from its own source.
///
/// Pinned playlists are dashboard sections, so this is one of the reads that
/// has to answer before the page does.

@ProviderFor(PlaylistSongs)
final playlistSongsProvider = PlaylistSongsFamily._();

/// Songs of one playlist, read straight from its own source.
///
/// Pinned playlists are dashboard sections, so this is one of the reads that
/// has to answer before the page does.
final class PlaylistSongsProvider
    extends $AsyncNotifierProvider<PlaylistSongs, List<LibrarySong>> {
  /// Songs of one playlist, read straight from its own source.
  ///
  /// Pinned playlists are dashboard sections, so this is one of the reads that
  /// has to answer before the page does.
  PlaylistSongsProvider._({
    required PlaylistSongsFamily super.from,
    required LibraryRef super.argument,
  }) : super(
         retry: null,
         name: r'playlistSongsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$playlistSongsHash();

  @override
  String toString() {
    return r'playlistSongsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PlaylistSongs create() => PlaylistSongs();

  @override
  bool operator ==(Object other) {
    return other is PlaylistSongsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$playlistSongsHash() => r'714d967f617d232ca5a807189d5771cad91aece2';

/// Songs of one playlist, read straight from its own source.
///
/// Pinned playlists are dashboard sections, so this is one of the reads that
/// has to answer before the page does.

final class PlaylistSongsFamily extends $Family
    with
        $ClassFamilyOverride<
          PlaylistSongs,
          AsyncValue<List<LibrarySong>>,
          List<LibrarySong>,
          FutureOr<List<LibrarySong>>,
          LibraryRef
        > {
  PlaylistSongsFamily._()
    : super(
        retry: null,
        name: r'playlistSongsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Songs of one playlist, read straight from its own source.
  ///
  /// Pinned playlists are dashboard sections, so this is one of the reads that
  /// has to answer before the page does.

  PlaylistSongsProvider call(LibraryRef playlist) =>
      PlaylistSongsProvider._(argument: playlist, from: this);

  @override
  String toString() => r'playlistSongsProvider';
}

/// Songs of one playlist, read straight from its own source.
///
/// Pinned playlists are dashboard sections, so this is one of the reads that
/// has to answer before the page does.

abstract class _$PlaylistSongs extends $AsyncNotifier<List<LibrarySong>> {
  late final _$args = ref.$arg as LibraryRef;
  LibraryRef get playlist => _$args;

  FutureOr<List<LibrarySong>> build(LibraryRef playlist);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibrarySong>>, List<LibrarySong>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibrarySong>>, List<LibrarySong>>,
              AsyncValue<List<LibrarySong>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// Every artist the connected libraries list, merged in source order.
///
/// An artist is a native id plus a name, and ids are only unique within one
/// source — so the artist page is addressed by [LibraryRef], and the same
/// name on two servers stays two rows rather than collapsing into one the
/// way a merged album list would want it to.
///
/// The portrait an artist listing carries is whatever the service filed
/// *for the artist*, and servers commonly file none: Jellyfin only tags an
/// artist with a primary image when somebody uploaded one, so a library whose
/// portraits were never filled in lists hundreds of acts that draw a person
/// icon forever. The recordings are filed under the act, though, and their
/// covers are already on this device — so a row with no portrait borrows the
/// newest cover its own tracks carry, by name. That is a picture of the music
/// rather than of the person, and a tile with one is legible where a wall of
/// identical placeholders is not.

@ProviderFor(LibraryArtists)
final libraryArtistsProvider = LibraryArtistsProvider._();

/// Every artist the connected libraries list, merged in source order.
///
/// An artist is a native id plus a name, and ids are only unique within one
/// source — so the artist page is addressed by [LibraryRef], and the same
/// name on two servers stays two rows rather than collapsing into one the
/// way a merged album list would want it to.
///
/// The portrait an artist listing carries is whatever the service filed
/// *for the artist*, and servers commonly file none: Jellyfin only tags an
/// artist with a primary image when somebody uploaded one, so a library whose
/// portraits were never filled in lists hundreds of acts that draw a person
/// icon forever. The recordings are filed under the act, though, and their
/// covers are already on this device — so a row with no portrait borrows the
/// newest cover its own tracks carry, by name. That is a picture of the music
/// rather than of the person, and a tile with one is legible where a wall of
/// identical placeholders is not.
final class LibraryArtistsProvider
    extends $AsyncNotifierProvider<LibraryArtists, List<LibraryArtist>> {
  /// Every artist the connected libraries list, merged in source order.
  ///
  /// An artist is a native id plus a name, and ids are only unique within one
  /// source — so the artist page is addressed by [LibraryRef], and the same
  /// name on two servers stays two rows rather than collapsing into one the
  /// way a merged album list would want it to.
  ///
  /// The portrait an artist listing carries is whatever the service filed
  /// *for the artist*, and servers commonly file none: Jellyfin only tags an
  /// artist with a primary image when somebody uploaded one, so a library whose
  /// portraits were never filled in lists hundreds of acts that draw a person
  /// icon forever. The recordings are filed under the act, though, and their
  /// covers are already on this device — so a row with no portrait borrows the
  /// newest cover its own tracks carry, by name. That is a picture of the music
  /// rather than of the person, and a tile with one is legible where a wall of
  /// identical placeholders is not.
  LibraryArtistsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryArtistsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryArtistsHash();

  @$internal
  @override
  LibraryArtists create() => LibraryArtists();
}

String _$libraryArtistsHash() => r'46766c7ceb324e74cf275e312053d4bd43679af2';

/// Every artist the connected libraries list, merged in source order.
///
/// An artist is a native id plus a name, and ids are only unique within one
/// source — so the artist page is addressed by [LibraryRef], and the same
/// name on two servers stays two rows rather than collapsing into one the
/// way a merged album list would want it to.
///
/// The portrait an artist listing carries is whatever the service filed
/// *for the artist*, and servers commonly file none: Jellyfin only tags an
/// artist with a primary image when somebody uploaded one, so a library whose
/// portraits were never filled in lists hundreds of acts that draw a person
/// icon forever. The recordings are filed under the act, though, and their
/// covers are already on this device — so a row with no portrait borrows the
/// newest cover its own tracks carry, by name. That is a picture of the music
/// rather than of the person, and a tile with one is legible where a wall of
/// identical placeholders is not.

abstract class _$LibraryArtists extends $AsyncNotifier<List<LibraryArtist>> {
  FutureOr<List<LibraryArtist>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<LibraryArtist>>, List<LibraryArtist>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<LibraryArtist>>, List<LibraryArtist>>,
              AsyncValue<List<LibraryArtist>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The albums one source says an artist recorded.
///
/// Asked of the artist's own library, not fanned out: an artist id is only
/// meaningful there, and another source's answer would describe a different
/// person who happens to share the name.

@ProviderFor(artistAlbums)
final artistAlbumsProvider = ArtistAlbumsFamily._();

/// The albums one source says an artist recorded.
///
/// Asked of the artist's own library, not fanned out: an artist id is only
/// meaningful there, and another source's answer would describe a different
/// person who happens to share the name.

final class ArtistAlbumsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<LibraryAlbum>>,
          List<LibraryAlbum>,
          FutureOr<List<LibraryAlbum>>
        >
    with
        $FutureModifier<List<LibraryAlbum>>,
        $FutureProvider<List<LibraryAlbum>> {
  /// The albums one source says an artist recorded.
  ///
  /// Asked of the artist's own library, not fanned out: an artist id is only
  /// meaningful there, and another source's answer would describe a different
  /// person who happens to share the name.
  ArtistAlbumsProvider._({
    required ArtistAlbumsFamily super.from,
    required LibraryRef super.argument,
  }) : super(
         retry: null,
         name: r'artistAlbumsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$artistAlbumsHash();

  @override
  String toString() {
    return r'artistAlbumsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<LibraryAlbum>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<LibraryAlbum>> create(Ref ref) {
    final argument = this.argument as LibraryRef;
    return artistAlbums(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ArtistAlbumsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$artistAlbumsHash() => r'45189a1be18296cff5d551a429426e8f20019a43';

/// The albums one source says an artist recorded.
///
/// Asked of the artist's own library, not fanned out: an artist id is only
/// meaningful there, and another source's answer would describe a different
/// person who happens to share the name.

final class ArtistAlbumsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<LibraryAlbum>>, LibraryRef> {
  ArtistAlbumsFamily._()
    : super(
        retry: null,
        name: r'artistAlbumsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The albums one source says an artist recorded.
  ///
  /// Asked of the artist's own library, not fanned out: an artist id is only
  /// meaningful there, and another source's answer would describe a different
  /// person who happens to share the name.

  ArtistAlbumsProvider call(LibraryRef artist) =>
      ArtistAlbumsProvider._(argument: artist, from: this);

  @override
  String toString() => r'artistAlbumsProvider';
}

@ProviderFor(discoveredAlbum)
final discoveredAlbumProvider = DiscoveredAlbumFamily._();

final class DiscoveredAlbumProvider
    extends
        $FunctionalProvider<
          AsyncValue<LibraryAlbum?>,
          LibraryAlbum?,
          FutureOr<LibraryAlbum?>
        >
    with $FutureModifier<LibraryAlbum?>, $FutureProvider<LibraryAlbum?> {
  DiscoveredAlbumProvider._({
    required DiscoveredAlbumFamily super.from,
    required DiscoveredAlbumTarget super.argument,
  }) : super(
         retry: null,
         name: r'discoveredAlbumProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$discoveredAlbumHash();

  @override
  String toString() {
    return r'discoveredAlbumProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<LibraryAlbum?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LibraryAlbum?> create(Ref ref) {
    final argument = this.argument as DiscoveredAlbumTarget;
    return discoveredAlbum(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is DiscoveredAlbumProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$discoveredAlbumHash() => r'428597833663bf991f2bac92d4ae92a6e9c87204';

final class DiscoveredAlbumFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<LibraryAlbum?>,
          DiscoveredAlbumTarget
        > {
  DiscoveredAlbumFamily._()
    : super(
        retry: null,
        name: r'discoveredAlbumProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  DiscoveredAlbumProvider call(DiscoveredAlbumTarget target) =>
      DiscoveredAlbumProvider._(argument: target, from: this);

  @override
  String toString() => r'discoveredAlbumProvider';
}

/// The songs the libraries hold that match [query], emitted as each answers.
///
/// A stream rather than a future: a search page that waited for every library
/// before drawing anything felt as slow as its slowest server. The aggregator
/// appends each source's hits as they land, while an empty answer still waits
/// for the last source so "nothing found" is never printed early.

@ProviderFor(searchSongs)
final searchSongsProvider = SearchSongsFamily._();

/// The songs the libraries hold that match [query], emitted as each answers.
///
/// A stream rather than a future: a search page that waited for every library
/// before drawing anything felt as slow as its slowest server. The aggregator
/// appends each source's hits as they land, while an empty answer still waits
/// for the last source so "nothing found" is never printed early.

final class SearchSongsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<LibrarySong>>,
          List<LibrarySong>,
          Stream<List<LibrarySong>>
        >
    with
        $FutureModifier<List<LibrarySong>>,
        $StreamProvider<List<LibrarySong>> {
  /// The songs the libraries hold that match [query], emitted as each answers.
  ///
  /// A stream rather than a future: a search page that waited for every library
  /// before drawing anything felt as slow as its slowest server. The aggregator
  /// appends each source's hits as they land, while an empty answer still waits
  /// for the last source so "nothing found" is never printed early.
  SearchSongsProvider._({
    required SearchSongsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'searchSongsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$searchSongsHash();

  @override
  String toString() {
    return r'searchSongsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<List<LibrarySong>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<LibrarySong>> create(Ref ref) {
    final argument = this.argument as String;
    return searchSongs(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SearchSongsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$searchSongsHash() => r'c386a7894cbadb69a616d527107ef452e3350341';

/// The songs the libraries hold that match [query], emitted as each answers.
///
/// A stream rather than a future: a search page that waited for every library
/// before drawing anything felt as slow as its slowest server. The aggregator
/// appends each source's hits as they land, while an empty answer still waits
/// for the last source so "nothing found" is never printed early.

final class SearchSongsFamily extends $Family
    with $FunctionalFamilyOverride<Stream<List<LibrarySong>>, String> {
  SearchSongsFamily._()
    : super(
        retry: null,
        name: r'searchSongsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The songs the libraries hold that match [query], emitted as each answers.
  ///
  /// A stream rather than a future: a search page that waited for every library
  /// before drawing anything felt as slow as its slowest server. The aggregator
  /// appends each source's hits as they land, while an empty answer still waits
  /// for the last source so "nothing found" is never printed early.

  SearchSongsProvider call(String query) =>
      SearchSongsProvider._(argument: query, from: this);

  @override
  String toString() => r'searchSongsProvider';
}

/// The artists and albums the libraries hold that match [query].
///
/// The search page's other two sections: one search field answers three
/// kinds, and only the songs were ever asked for. Kept as its own provider so
/// a page section can fold without costing the songs their answer, and so the
/// two requests can land in either order.
///
/// Additive by design: a library that cannot enumerate its artists (a plugin
/// without the capability, a server mid-restart) answers here with nothing
/// rather than failing the page. The songs still carry the failure, and the
/// search field still answered the question the reader asked.
///
/// Emitted progressively, like [searchSongs]: the first server with an act or
/// a record to show is drawn without waiting for the others.

@ProviderFor(searchGroups)
final searchGroupsProvider = SearchGroupsFamily._();

/// The artists and albums the libraries hold that match [query].
///
/// The search page's other two sections: one search field answers three
/// kinds, and only the songs were ever asked for. Kept as its own provider so
/// a page section can fold without costing the songs their answer, and so the
/// two requests can land in either order.
///
/// Additive by design: a library that cannot enumerate its artists (a plugin
/// without the capability, a server mid-restart) answers here with nothing
/// rather than failing the page. The songs still carry the failure, and the
/// search field still answered the question the reader asked.
///
/// Emitted progressively, like [searchSongs]: the first server with an act or
/// a record to show is drawn without waiting for the others.

final class SearchGroupsProvider
    extends
        $FunctionalProvider<
          AsyncValue<LibraryGroups>,
          LibraryGroups,
          Stream<LibraryGroups>
        >
    with $FutureModifier<LibraryGroups>, $StreamProvider<LibraryGroups> {
  /// The artists and albums the libraries hold that match [query].
  ///
  /// The search page's other two sections: one search field answers three
  /// kinds, and only the songs were ever asked for. Kept as its own provider so
  /// a page section can fold without costing the songs their answer, and so the
  /// two requests can land in either order.
  ///
  /// Additive by design: a library that cannot enumerate its artists (a plugin
  /// without the capability, a server mid-restart) answers here with nothing
  /// rather than failing the page. The songs still carry the failure, and the
  /// search field still answered the question the reader asked.
  ///
  /// Emitted progressively, like [searchSongs]: the first server with an act or
  /// a record to show is drawn without waiting for the others.
  SearchGroupsProvider._({
    required SearchGroupsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'searchGroupsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$searchGroupsHash();

  @override
  String toString() {
    return r'searchGroupsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<LibraryGroups> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<LibraryGroups> create(Ref ref) {
    final argument = this.argument as String;
    return searchGroups(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SearchGroupsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$searchGroupsHash() => r'0caa04a37f675ddcd3b6e935c8e9a43a475f3434';

/// The artists and albums the libraries hold that match [query].
///
/// The search page's other two sections: one search field answers three
/// kinds, and only the songs were ever asked for. Kept as its own provider so
/// a page section can fold without costing the songs their answer, and so the
/// two requests can land in either order.
///
/// Additive by design: a library that cannot enumerate its artists (a plugin
/// without the capability, a server mid-restart) answers here with nothing
/// rather than failing the page. The songs still carry the failure, and the
/// search field still answered the question the reader asked.
///
/// Emitted progressively, like [searchSongs]: the first server with an act or
/// a record to show is drawn without waiting for the others.

final class SearchGroupsFamily extends $Family
    with $FunctionalFamilyOverride<Stream<LibraryGroups>, String> {
  SearchGroupsFamily._()
    : super(
        retry: null,
        name: r'searchGroupsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The artists and albums the libraries hold that match [query].
  ///
  /// The search page's other two sections: one search field answers three
  /// kinds, and only the songs were ever asked for. Kept as its own provider so
  /// a page section can fold without costing the songs their answer, and so the
  /// two requests can land in either order.
  ///
  /// Additive by design: a library that cannot enumerate its artists (a plugin
  /// without the capability, a server mid-restart) answers here with nothing
  /// rather than failing the page. The songs still carry the failure, and the
  /// search field still answered the question the reader asked.
  ///
  /// Emitted progressively, like [searchSongs]: the first server with an act or
  /// a record to show is drawn without waiting for the others.

  SearchGroupsProvider call(String query) =>
      SearchGroupsProvider._(argument: query, from: this);

  @override
  String toString() => r'searchGroupsProvider';
}

/// The local library, opened in `main` and injected into the container.
///
/// Overriding it keeps the catalog and the lyrics store synchronous to read,
/// and keeps the database out of widget tests, which have no platform channel
/// to open one through. A machine where it could not be opened gets null:
/// playback and lyrics still work, they just ask the network every time and
/// keep no history.

@ProviderFor(libraryDatabase)
final libraryDatabaseProvider = LibraryDatabaseProvider._();

/// The local library, opened in `main` and injected into the container.
///
/// Overriding it keeps the catalog and the lyrics store synchronous to read,
/// and keeps the database out of widget tests, which have no platform channel
/// to open one through. A machine where it could not be opened gets null:
/// playback and lyrics still work, they just ask the network every time and
/// keep no history.

final class LibraryDatabaseProvider
    extends
        $FunctionalProvider<
          LibraryDatabase?,
          LibraryDatabase?,
          LibraryDatabase?
        >
    with $Provider<LibraryDatabase?> {
  /// The local library, opened in `main` and injected into the container.
  ///
  /// Overriding it keeps the catalog and the lyrics store synchronous to read,
  /// and keeps the database out of widget tests, which have no platform channel
  /// to open one through. A machine where it could not be opened gets null:
  /// playback and lyrics still work, they just ask the network every time and
  /// keep no history.
  LibraryDatabaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryDatabaseProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryDatabaseHash();

  @$internal
  @override
  $ProviderElement<LibraryDatabase?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LibraryDatabase? create(Ref ref) {
    return libraryDatabase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LibraryDatabase? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LibraryDatabase?>(value),
    );
  }
}

String _$libraryDatabaseHash() => r'f5bf2d6304e0234366ad3d24af380df86624a09a';

/// The app's view of the local library.
///
/// Its deletion callbacks queue the matching tombstones for Library Sync, so a
/// forgotten source or a dropped lyric propagates to the other devices.

@ProviderFor(libraryCatalog)
final libraryCatalogProvider = LibraryCatalogProvider._();

/// The app's view of the local library.
///
/// Its deletion callbacks queue the matching tombstones for Library Sync, so a
/// forgotten source or a dropped lyric propagates to the other devices.

final class LibraryCatalogProvider
    extends
        $FunctionalProvider<LibraryCatalog?, LibraryCatalog?, LibraryCatalog?>
    with $Provider<LibraryCatalog?> {
  /// The app's view of the local library.
  ///
  /// Its deletion callbacks queue the matching tombstones for Library Sync, so a
  /// forgotten source or a dropped lyric propagates to the other devices.
  LibraryCatalogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryCatalogProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryCatalogHash();

  @$internal
  @override
  $ProviderElement<LibraryCatalog?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LibraryCatalog? create(Ref ref) {
    return libraryCatalog(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LibraryCatalog? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LibraryCatalog?>(value),
    );
  }
}

String _$libraryCatalogHash() => r'ad0896080b8a866b137c667a42b6faee3c7d6588';

/// The stored lyrics of each track.

@ProviderFor(lyricsStore)
final lyricsStoreProvider = LyricsStoreProvider._();

/// The stored lyrics of each track.

final class LyricsStoreProvider
    extends $FunctionalProvider<LyricsStore?, LyricsStore?, LyricsStore?>
    with $Provider<LyricsStore?> {
  /// The stored lyrics of each track.
  LyricsStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsStoreHash();

  @$internal
  @override
  $ProviderElement<LyricsStore?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LyricsStore? create(Ref ref) {
    return lyricsStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LyricsStore? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LyricsStore?>(value),
    );
  }
}

String _$lyricsStoreHash() => r'e3ca18d1b54d16998bfade223ae93e351ac4a700';

/// The LRCLIB client, pointed at Pulsar's proxy so the fleet keeps the shared
/// request gap and rate-limit window in one place.

@ProviderFor(lrclib)
final lrclibProvider = LrclibProvider._();

/// The LRCLIB client, pointed at Pulsar's proxy so the fleet keeps the shared
/// request gap and rate-limit window in one place.

final class LrclibProvider extends $FunctionalProvider<Lrclib, Lrclib, Lrclib>
    with $Provider<Lrclib> {
  /// The LRCLIB client, pointed at Pulsar's proxy so the fleet keeps the shared
  /// request gap and rate-limit window in one place.
  LrclibProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lrclibProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lrclibHash();

  @$internal
  @override
  $ProviderElement<Lrclib> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Lrclib create(Ref ref) {
    return lrclib(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Lrclib value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Lrclib>(value),
    );
  }
}

String _$lrclibHash() => r'd071ff81bd6cf5f192f9d3215f4b0230e6016ec6';

/// Direct unauthenticated NetEase Cloud Music lyrics client, used when no
/// signed-in NetEase library is connected.

@ProviderFor(neteaseLyrics)
final neteaseLyricsProvider = NeteaseLyricsProvider._();

/// Direct unauthenticated NetEase Cloud Music lyrics client, used when no
/// signed-in NetEase library is connected.

final class NeteaseLyricsProvider
    extends $FunctionalProvider<NeteaseLyrics, NeteaseLyrics, NeteaseLyrics>
    with $Provider<NeteaseLyrics> {
  /// Direct unauthenticated NetEase Cloud Music lyrics client, used when no
  /// signed-in NetEase library is connected.
  NeteaseLyricsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'neteaseLyricsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$neteaseLyricsHash();

  @$internal
  @override
  $ProviderElement<NeteaseLyrics> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NeteaseLyrics create(Ref ref) {
    return neteaseLyrics(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NeteaseLyrics value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NeteaseLyrics>(value),
    );
  }
}

String _$neteaseLyricsHash() => r'c76235d653feb52c4f21df28dc5cb63d9a56cf82';

/// Every service that can find a song's words by title and artist.
///
/// The list is the chain's tie-break order, not its ranking: the resolver asks
/// by `LyricsWeights` first (NetEase, then LRCLIB/Apple Music, then the fleet)
/// and compares `weight * accuracy`, so a signed-in NetEase account's CJK
/// release wins over an equally accurate LRCLIB block, while an accurate
/// LRCLIB answer still beats an inaccurate NetEase one. When no signed-in
/// NetEase library is connected, the direct unauthenticated [NeteaseLyrics]
/// client takes that slot as a best-effort lookup. LRCLIB answers for everything
/// NetEase cannot — a rate limit, an expired session, a release NetEase has
/// never carried — and the fleet's listener contributions exist for the
/// recordings no service carries at all. Adding a service here is what puts it
/// in the chain; the resolver never names one.

@ProviderFor(lyricsQuerySources)
final lyricsQuerySourcesProvider = LyricsQuerySourcesProvider._();

/// Every service that can find a song's words by title and artist.
///
/// The list is the chain's tie-break order, not its ranking: the resolver asks
/// by `LyricsWeights` first (NetEase, then LRCLIB/Apple Music, then the fleet)
/// and compares `weight * accuracy`, so a signed-in NetEase account's CJK
/// release wins over an equally accurate LRCLIB block, while an accurate
/// LRCLIB answer still beats an inaccurate NetEase one. When no signed-in
/// NetEase library is connected, the direct unauthenticated [NeteaseLyrics]
/// client takes that slot as a best-effort lookup. LRCLIB answers for everything
/// NetEase cannot — a rate limit, an expired session, a release NetEase has
/// never carried — and the fleet's listener contributions exist for the
/// recordings no service carries at all. Adding a service here is what puts it
/// in the chain; the resolver never names one.

final class LyricsQuerySourcesProvider
    extends
        $FunctionalProvider<
          List<LyricsQuerySource>,
          List<LyricsQuerySource>,
          List<LyricsQuerySource>
        >
    with $Provider<List<LyricsQuerySource>> {
  /// Every service that can find a song's words by title and artist.
  ///
  /// The list is the chain's tie-break order, not its ranking: the resolver asks
  /// by `LyricsWeights` first (NetEase, then LRCLIB/Apple Music, then the fleet)
  /// and compares `weight * accuracy`, so a signed-in NetEase account's CJK
  /// release wins over an equally accurate LRCLIB block, while an accurate
  /// LRCLIB answer still beats an inaccurate NetEase one. When no signed-in
  /// NetEase library is connected, the direct unauthenticated [NeteaseLyrics]
  /// client takes that slot as a best-effort lookup. LRCLIB answers for everything
  /// NetEase cannot — a rate limit, an expired session, a release NetEase has
  /// never carried — and the fleet's listener contributions exist for the
  /// recordings no service carries at all. Adding a service here is what puts it
  /// in the chain; the resolver never names one.
  LyricsQuerySourcesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsQuerySourcesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsQuerySourcesHash();

  @$internal
  @override
  $ProviderElement<List<LyricsQuerySource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<LyricsQuerySource> create(Ref ref) {
    return lyricsQuerySources(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LyricsQuerySource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LyricsQuerySource>>(value),
    );
  }
}

String _$lyricsQuerySourcesHash() =>
    r'5f2938e873d346a20906707eed8d914886775c1d';

/// Resolves lyrics: stored answer first, then the library, then the query
/// sources ordered for the playing library.

@ProviderFor(lyricsResolver)
final lyricsResolverProvider = LyricsResolverProvider._();

/// Resolves lyrics: stored answer first, then the library, then the query
/// sources ordered for the playing library.

final class LyricsResolverProvider
    extends
        $FunctionalProvider<
          AsyncValue<LyricsResolver>,
          LyricsResolver,
          FutureOr<LyricsResolver>
        >
    with $FutureModifier<LyricsResolver>, $FutureProvider<LyricsResolver> {
  /// Resolves lyrics: stored answer first, then the library, then the query
  /// sources ordered for the playing library.
  LyricsResolverProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsResolverProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsResolverHash();

  @$internal
  @override
  $FutureProviderElement<LyricsResolver> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LyricsResolver> create(Ref ref) {
    return lyricsResolver(ref);
  }
}

String _$lyricsResolverHash() => r'711a1558b4605a5611596234339856ef1cdc5d84';

/// The words of one song, and their readings: from the local library or the
/// network, never waiting for a translation.
///
/// Auto-disposed so previously played tracks do not accumulate in RAM across a
/// long session: the active song stays alive while any lyric pane watches it,
/// and resolved lyrics are already persisted in [LyricsStore].

@ProviderFor(songLyrics)
final songLyricsProvider = SongLyricsFamily._();

/// The words of one song, and their readings: from the local library or the
/// network, never waiting for a translation.
///
/// Auto-disposed so previously played tracks do not accumulate in RAM across a
/// long session: the active song stays alive while any lyric pane watches it,
/// and resolved lyrics are already persisted in [LyricsStore].

final class SongLyricsProvider
    extends $FunctionalProvider<AsyncValue<Lyrics>, Lyrics, FutureOr<Lyrics>>
    with $FutureModifier<Lyrics>, $FutureProvider<Lyrics> {
  /// The words of one song, and their readings: from the local library or the
  /// network, never waiting for a translation.
  ///
  /// Auto-disposed so previously played tracks do not accumulate in RAM across a
  /// long session: the active song stays alive while any lyric pane watches it,
  /// and resolved lyrics are already persisted in [LyricsStore].
  SongLyricsProvider._({
    required SongLyricsFamily super.from,
    required LyricsRequest super.argument,
  }) : super(
         retry: null,
         name: r'songLyricsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$songLyricsHash();

  @override
  String toString() {
    return r'songLyricsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<Lyrics> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<Lyrics> create(Ref ref) {
    final argument = this.argument as LyricsRequest;
    return songLyrics(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SongLyricsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$songLyricsHash() => r'3b00a64bf47d38694761edaa5b7dea4bf60ec2d0';

/// The words of one song, and their readings: from the local library or the
/// network, never waiting for a translation.
///
/// Auto-disposed so previously played tracks do not accumulate in RAM across a
/// long session: the active song stays alive while any lyric pane watches it,
/// and resolved lyrics are already persisted in [LyricsStore].

final class SongLyricsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<Lyrics>, LyricsRequest> {
  SongLyricsFamily._()
    : super(
        retry: null,
        name: r'songLyricsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The words of one song, and their readings: from the local library or the
  /// network, never waiting for a translation.
  ///
  /// Auto-disposed so previously played tracks do not accumulate in RAM across a
  /// long session: the active song stays alive while any lyric pane watches it,
  /// and resolved lyrics are already persisted in [LyricsStore].

  SongLyricsProvider call(LyricsRequest song) =>
      SongLyricsProvider._(argument: song, from: this);

  @override
  String toString() => r'songLyricsProvider';
}

/// The translation layer for [songLyrics]'s words, in the app's language.
///
/// Auto-disposed: the pane watching it is the only thing that wants it, and a
/// finished translation is already in the stored row, so the next read is a
/// cache hit rather than a second request. Kept out of [songLyrics] on purpose
/// — a server completing a page of lyrics takes seconds, and the words must not
/// wait behind that.
///
/// [languageCode] is the app's current language: a language change gives the
/// family a new argument, which translates again instead of serving the old
/// language.

@ProviderFor(songLyricsTranslation)
final songLyricsTranslationProvider = SongLyricsTranslationFamily._();

/// The translation layer for [songLyrics]'s words, in the app's language.
///
/// Auto-disposed: the pane watching it is the only thing that wants it, and a
/// finished translation is already in the stored row, so the next read is a
/// cache hit rather than a second request. Kept out of [songLyrics] on purpose
/// — a server completing a page of lyrics takes seconds, and the words must not
/// wait behind that.
///
/// [languageCode] is the app's current language: a language change gives the
/// family a new argument, which translates again instead of serving the old
/// language.

final class SongLyricsTranslationProvider
    extends $FunctionalProvider<AsyncValue<Lyrics>, Lyrics, FutureOr<Lyrics>>
    with $FutureModifier<Lyrics>, $FutureProvider<Lyrics> {
  /// The translation layer for [songLyrics]'s words, in the app's language.
  ///
  /// Auto-disposed: the pane watching it is the only thing that wants it, and a
  /// finished translation is already in the stored row, so the next read is a
  /// cache hit rather than a second request. Kept out of [songLyrics] on purpose
  /// — a server completing a page of lyrics takes seconds, and the words must not
  /// wait behind that.
  ///
  /// [languageCode] is the app's current language: a language change gives the
  /// family a new argument, which translates again instead of serving the old
  /// language.
  SongLyricsTranslationProvider._({
    required SongLyricsTranslationFamily super.from,
    required (LyricsRequest, {String? languageCode}) super.argument,
  }) : super(
         retry: null,
         name: r'songLyricsTranslationProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$songLyricsTranslationHash();

  @override
  String toString() {
    return r'songLyricsTranslationProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<Lyrics> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<Lyrics> create(Ref ref) {
    final argument = this.argument as (LyricsRequest, {String? languageCode});
    return songLyricsTranslation(
      ref,
      argument.$1,
      languageCode: argument.languageCode,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SongLyricsTranslationProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$songLyricsTranslationHash() =>
    r'15537d1bd1e8f1b65f019230d3c32f903a416397';

/// The translation layer for [songLyrics]'s words, in the app's language.
///
/// Auto-disposed: the pane watching it is the only thing that wants it, and a
/// finished translation is already in the stored row, so the next read is a
/// cache hit rather than a second request. Kept out of [songLyrics] on purpose
/// — a server completing a page of lyrics takes seconds, and the words must not
/// wait behind that.
///
/// [languageCode] is the app's current language: a language change gives the
/// family a new argument, which translates again instead of serving the old
/// language.

final class SongLyricsTranslationFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<Lyrics>,
          (LyricsRequest, {String? languageCode})
        > {
  SongLyricsTranslationFamily._()
    : super(
        retry: null,
        name: r'songLyricsTranslationProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The translation layer for [songLyrics]'s words, in the app's language.
  ///
  /// Auto-disposed: the pane watching it is the only thing that wants it, and a
  /// finished translation is already in the stored row, so the next read is a
  /// cache hit rather than a second request. Kept out of [songLyrics] on purpose
  /// — a server completing a page of lyrics takes seconds, and the words must not
  /// wait behind that.
  ///
  /// [languageCode] is the app's current language: a language change gives the
  /// family a new argument, which translates again instead of serving the old
  /// language.

  SongLyricsTranslationProvider call(
    LyricsRequest song, {
    String? languageCode,
  }) => SongLyricsTranslationProvider._(
    argument: (song, languageCode: languageCode),
    from: this,
  );

  @override
  String toString() => r'songLyricsTranslationProvider';
}

/// How many tracks have a stored lyric, for the settings row.
///
/// Auto-disposed rather than kept: a count read when the page opened would be
/// wrong once a track has played, and re-reading is one `COUNT(*)`.

@ProviderFor(storedLyrics)
final storedLyricsProvider = StoredLyricsProvider._();

/// How many tracks have a stored lyric, for the settings row.
///
/// Auto-disposed rather than kept: a count read when the page opened would be
/// wrong once a track has played, and re-reading is one `COUNT(*)`.

final class StoredLyricsProvider
    extends $FunctionalProvider<AsyncValue<int>, int, FutureOr<int>>
    with $FutureModifier<int>, $FutureProvider<int> {
  /// How many tracks have a stored lyric, for the settings row.
  ///
  /// Auto-disposed rather than kept: a count read when the page opened would be
  /// wrong once a track has played, and re-reading is one `COUNT(*)`.
  StoredLyricsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'storedLyricsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$storedLyricsHash();

  @$internal
  @override
  $FutureProviderElement<int> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<int> create(Ref ref) {
    return storedLyrics(ref);
  }
}

String _$storedLyricsHash() => r'b6779c52adea3ab45e43e37d1dc12b3e297586ce';

/// How many songs the local library knows, and how many of them no connected
/// source can play any more, for the settings row.

@ProviderFor(libraryStats)
final libraryStatsProvider = LibraryStatsProvider._();

/// How many songs the local library knows, and how many of them no connected
/// source can play any more, for the settings row.

final class LibraryStatsProvider
    extends
        $FunctionalProvider<
          AsyncValue<({int orphaned, int tracks})>,
          ({int orphaned, int tracks}),
          FutureOr<({int orphaned, int tracks})>
        >
    with
        $FutureModifier<({int orphaned, int tracks})>,
        $FutureProvider<({int orphaned, int tracks})> {
  /// How many songs the local library knows, and how many of them no connected
  /// source can play any more, for the settings row.
  LibraryStatsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryStatsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryStatsHash();

  @$internal
  @override
  $FutureProviderElement<({int orphaned, int tracks})> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<({int orphaned, int tracks})> create(Ref ref) {
    return libraryStats(ref);
  }
}

String _$libraryStatsHash() => r'0a527cb92be47e3406957d0381d87a38215b738a';

/// What the play history says, for the stats page.
///
/// Auto-disposed and rebuilt on open: the page is a summary of a database that
/// changes as music plays, and re-reading it is a handful of aggregate
/// queries, not a sync.

@ProviderFor(listeningStats)
final listeningStatsProvider = ListeningStatsProvider._();

/// What the play history says, for the stats page.
///
/// Auto-disposed and rebuilt on open: the page is a summary of a database that
/// changes as music plays, and re-reading it is a handful of aggregate
/// queries, not a sync.

final class ListeningStatsProvider
    extends
        $FunctionalProvider<
          AsyncValue<ListeningStats>,
          ListeningStats,
          FutureOr<ListeningStats>
        >
    with $FutureModifier<ListeningStats>, $FutureProvider<ListeningStats> {
  /// What the play history says, for the stats page.
  ///
  /// Auto-disposed and rebuilt on open: the page is a summary of a database that
  /// changes as music plays, and re-reading it is a handful of aggregate
  /// queries, not a sync.
  ListeningStatsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'listeningStatsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$listeningStatsHash();

  @$internal
  @override
  $FutureProviderElement<ListeningStats> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ListeningStats> create(Ref ref) {
    return listeningStats(ref);
  }
}

String _$listeningStatsHash() => r'793553a868ec243c59e38e569d130ffb81505740';

/// What the smart shuffle draws from: every playable track the device knows,
/// its hearts and its play history, plus the account's own recommendations.
///
/// Kept alive because it is a whole-library read and a queue is planned from
/// it: rebuilding it on every press would make the second press as slow as
/// the first.

@ProviderFor(ShuffleSeeds)
final shuffleSeedsProvider = ShuffleSeedsProvider._();

/// What the smart shuffle draws from: every playable track the device knows,
/// its hearts and its play history, plus the account's own recommendations.
///
/// Kept alive because it is a whole-library read and a queue is planned from
/// it: rebuilding it on every press would make the second press as slow as
/// the first.
final class ShuffleSeedsProvider
    extends $AsyncNotifierProvider<ShuffleSeeds, List<ShuffleSeed>> {
  /// What the smart shuffle draws from: every playable track the device knows,
  /// its hearts and its play history, plus the account's own recommendations.
  ///
  /// Kept alive because it is a whole-library read and a queue is planned from
  /// it: rebuilding it on every press would make the second press as slow as
  /// the first.
  ShuffleSeedsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shuffleSeedsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shuffleSeedsHash();

  @$internal
  @override
  ShuffleSeeds create() => ShuffleSeeds();
}

String _$shuffleSeedsHash() => r'7ee3d2e7358300b209b42df8cb50720ce0f12607';

/// What the smart shuffle draws from: every playable track the device knows,
/// its hearts and its play history, plus the account's own recommendations.
///
/// Kept alive because it is a whole-library read and a queue is planned from
/// it: rebuilding it on every press would make the second press as slow as
/// the first.

abstract class _$ShuffleSeeds extends $AsyncNotifier<List<ShuffleSeed>> {
  FutureOr<List<ShuffleSeed>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<ShuffleSeed>>, List<ShuffleSeed>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<ShuffleSeed>>, List<ShuffleSeed>>,
              AsyncValue<List<ShuffleSeed>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The mix the smart shuffle currently plans, shared by its page and the
/// dashboard shelf: one plan means the shelf and the page always show the same
/// queue, and "shuffle again" on either moves both.
///
/// Kept alive so a trip to the page and back does not redraw the mix under a
/// card the user was about to press; [shuffle] is the one way to redraw it.

@ProviderFor(ShufflePlan)
final shufflePlanProvider = ShufflePlanProvider._();

/// The mix the smart shuffle currently plans, shared by its page and the
/// dashboard shelf: one plan means the shelf and the page always show the same
/// queue, and "shuffle again" on either moves both.
///
/// Kept alive so a trip to the page and back does not redraw the mix under a
/// card the user was about to press; [shuffle] is the one way to redraw it.
final class ShufflePlanProvider
    extends $AsyncNotifierProvider<ShufflePlan, SmartShuffle> {
  /// The mix the smart shuffle currently plans, shared by its page and the
  /// dashboard shelf: one plan means the shelf and the page always show the same
  /// queue, and "shuffle again" on either moves both.
  ///
  /// Kept alive so a trip to the page and back does not redraw the mix under a
  /// card the user was about to press; [shuffle] is the one way to redraw it.
  ShufflePlanProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shufflePlanProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shufflePlanHash();

  @$internal
  @override
  ShufflePlan create() => ShufflePlan();
}

String _$shufflePlanHash() => r'c585dd35dda3b154322de9f546be8d5d3ee5d664';

/// The mix the smart shuffle currently plans, shared by its page and the
/// dashboard shelf: one plan means the shelf and the page always show the same
/// queue, and "shuffle again" on either moves both.
///
/// Kept alive so a trip to the page and back does not redraw the mix under a
/// card the user was about to press; [shuffle] is the one way to redraw it.

abstract class _$ShufflePlan extends $AsyncNotifier<SmartShuffle> {
  FutureOr<SmartShuffle> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<SmartShuffle>, SmartShuffle>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<SmartShuffle>, SmartShuffle>,
              AsyncValue<SmartShuffle>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Actions the library UI needs beyond reading: re-ask the network, forget a
/// removed source, empty the stored lyrics.

@ProviderFor(LyricsMaintenance)
final lyricsMaintenanceProvider = LyricsMaintenanceProvider._();

/// Actions the library UI needs beyond reading: re-ask the network, forget a
/// removed source, empty the stored lyrics.
final class LyricsMaintenanceProvider
    extends $NotifierProvider<LyricsMaintenance, void> {
  /// Actions the library UI needs beyond reading: re-ask the network, forget a
  /// removed source, empty the stored lyrics.
  LyricsMaintenanceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsMaintenanceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsMaintenanceHash();

  @$internal
  @override
  LyricsMaintenance create() => LyricsMaintenance();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$lyricsMaintenanceHash() => r'86b8505de3c7b41ff8d9dff59e75a4e51fa55d68';

/// Actions the library UI needs beyond reading: re-ask the network, forget a
/// removed source, empty the stored lyrics.

abstract class _$LyricsMaintenance extends $Notifier<void> {
  void build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<void, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<void, void>,
              void,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(favourites)
final favouritesProvider = FavouritesProvider._();

final class FavouritesProvider
    extends $FunctionalProvider<Favourites, Favourites, Favourites>
    with $Provider<Favourites> {
  FavouritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'favouritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$favouritesHash();

  @$internal
  @override
  $ProviderElement<Favourites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Favourites create(Ref ref) {
    return favourites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Favourites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Favourites>(value),
    );
  }
}

String _$favouritesHash() => r'e24140a5aac76425baf6f8072789915c19f3e024';

/// Albums and playlists this device remembers liking.
///
/// The same shape as [Favourites] and for the same reason: the database is
/// the record, the widget asks a provider, and the fleet copy is forwarded by
/// the caller that is allowed to know about Pulsar.

@ProviderFor(collectionFavourites)
final collectionFavouritesProvider = CollectionFavouritesProvider._();

/// Albums and playlists this device remembers liking.
///
/// The same shape as [Favourites] and for the same reason: the database is
/// the record, the widget asks a provider, and the fleet copy is forwarded by
/// the caller that is allowed to know about Pulsar.

final class CollectionFavouritesProvider
    extends
        $FunctionalProvider<
          CollectionFavourites,
          CollectionFavourites,
          CollectionFavourites
        >
    with $Provider<CollectionFavourites> {
  /// Albums and playlists this device remembers liking.
  ///
  /// The same shape as [Favourites] and for the same reason: the database is
  /// the record, the widget asks a provider, and the fleet copy is forwarded by
  /// the caller that is allowed to know about Pulsar.
  CollectionFavouritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'collectionFavouritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$collectionFavouritesHash();

  @$internal
  @override
  $ProviderElement<CollectionFavourites> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  CollectionFavourites create(Ref ref) {
    return collectionFavourites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CollectionFavourites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CollectionFavourites>(value),
    );
  }
}

String _$collectionFavouritesHash() =>
    r'3af55c1ede9fffbe27beed087b4b4b0fe8bb4651';

/// The device's own playlists, and the source's when the account has any.
///
/// Device playlists exist before a library does and survive every server being
/// swapped, so they are the primary list. A source that can edit its own
/// playlists is a second section, not a replacement: adding there writes to
/// that account, which the app does not own.

@ProviderFor(OwnedPlaylists)
final ownedPlaylistsProvider = OwnedPlaylistsProvider._();

/// The device's own playlists, and the source's when the account has any.
///
/// Device playlists exist before a library does and survive every server being
/// swapped, so they are the primary list. A source that can edit its own
/// playlists is a second section, not a replacement: adding there writes to
/// that account, which the app does not own.
final class OwnedPlaylistsProvider
    extends $AsyncNotifierProvider<OwnedPlaylists, List<OwnedPlaylist>> {
  /// The device's own playlists, and the source's when the account has any.
  ///
  /// Device playlists exist before a library does and survive every server being
  /// swapped, so they are the primary list. A source that can edit its own
  /// playlists is a second section, not a replacement: adding there writes to
  /// that account, which the app does not own.
  OwnedPlaylistsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownedPlaylistsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownedPlaylistsHash();

  @$internal
  @override
  OwnedPlaylists create() => OwnedPlaylists();
}

String _$ownedPlaylistsHash() => r'c3c8be2e45817d322531ce7138be7192c9f9518e';

/// The device's own playlists, and the source's when the account has any.
///
/// Device playlists exist before a library does and survive every server being
/// swapped, so they are the primary list. A source that can edit its own
/// playlists is a second section, not a replacement: adding there writes to
/// that account, which the app does not own.

abstract class _$OwnedPlaylists extends $AsyncNotifier<List<OwnedPlaylist>> {
  FutureOr<List<OwnedPlaylist>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<OwnedPlaylist>>, List<OwnedPlaylist>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<OwnedPlaylist>>, List<OwnedPlaylist>>,
              AsyncValue<List<OwnedPlaylist>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The entries of one owned playlist, in the order the user put them.

@ProviderFor(ownedPlaylistEntries)
final ownedPlaylistEntriesProvider = OwnedPlaylistEntriesFamily._();

/// The entries of one owned playlist, in the order the user put them.

final class OwnedPlaylistEntriesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<OwnedPlaylistEntry>>,
          List<OwnedPlaylistEntry>,
          FutureOr<List<OwnedPlaylistEntry>>
        >
    with
        $FutureModifier<List<OwnedPlaylistEntry>>,
        $FutureProvider<List<OwnedPlaylistEntry>> {
  /// The entries of one owned playlist, in the order the user put them.
  OwnedPlaylistEntriesProvider._({
    required OwnedPlaylistEntriesFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'ownedPlaylistEntriesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$ownedPlaylistEntriesHash();

  @override
  String toString() {
    return r'ownedPlaylistEntriesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<OwnedPlaylistEntry>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<OwnedPlaylistEntry>> create(Ref ref) {
    final argument = this.argument as int;
    return ownedPlaylistEntries(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is OwnedPlaylistEntriesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$ownedPlaylistEntriesHash() =>
    r'b789620ecd913dd8f1ef1a3df401008f6f320d98';

/// The entries of one owned playlist, in the order the user put them.

final class OwnedPlaylistEntriesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<OwnedPlaylistEntry>>, int> {
  OwnedPlaylistEntriesFamily._()
    : super(
        retry: null,
        name: r'ownedPlaylistEntriesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The entries of one owned playlist, in the order the user put them.

  OwnedPlaylistEntriesProvider call(int playlistId) =>
      OwnedPlaylistEntriesProvider._(argument: playlistId, from: this);

  @override
  String toString() => r'ownedPlaylistEntriesProvider';
}

/// Where the playing track's words come from, as a translation key resolved
/// by the caller.
///
/// Reads the stored answer directly — no fetch — so a sheet showing it opens
/// instantly and describes only what the track already has. Whether LRCLIB
/// *could* answer is a question for the lyrics pane, which asks on demand.

@ProviderFor(lyricsOrigin)
final lyricsOriginProvider = LyricsOriginFamily._();

/// Where the playing track's words come from, as a translation key resolved
/// by the caller.
///
/// Reads the stored answer directly — no fetch — so a sheet showing it opens
/// instantly and describes only what the track already has. Whether LRCLIB
/// *could* answer is a question for the lyrics pane, which asks on demand.

final class LyricsOriginProvider
    extends
        $FunctionalProvider<
          AsyncValue<LyricsOrigin>,
          LyricsOrigin,
          FutureOr<LyricsOrigin>
        >
    with $FutureModifier<LyricsOrigin>, $FutureProvider<LyricsOrigin> {
  /// Where the playing track's words come from, as a translation key resolved
  /// by the caller.
  ///
  /// Reads the stored answer directly — no fetch — so a sheet showing it opens
  /// instantly and describes only what the track already has. Whether LRCLIB
  /// *could* answer is a question for the lyrics pane, which asks on demand.
  LyricsOriginProvider._({
    required LyricsOriginFamily super.from,
    required LibrarySong super.argument,
  }) : super(
         retry: null,
         name: r'lyricsOriginProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$lyricsOriginHash();

  @override
  String toString() {
    return r'lyricsOriginProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<LyricsOrigin> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LyricsOrigin> create(Ref ref) {
    final argument = this.argument as LibrarySong;
    return lyricsOrigin(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is LyricsOriginProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$lyricsOriginHash() => r'132ed1503e51ffca943715acfe84c205cc5d9788';

/// Where the playing track's words come from, as a translation key resolved
/// by the caller.
///
/// Reads the stored answer directly — no fetch — so a sheet showing it opens
/// instantly and describes only what the track already has. Whether LRCLIB
/// *could* answer is a question for the lyrics pane, which asks on demand.

final class LyricsOriginFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<LyricsOrigin>, LibrarySong> {
  LyricsOriginFamily._()
    : super(
        retry: null,
        name: r'lyricsOriginProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Where the playing track's words come from, as a translation key resolved
  /// by the caller.
  ///
  /// Reads the stored answer directly — no fetch — so a sheet showing it opens
  /// instantly and describes only what the track already has. Whether LRCLIB
  /// *could* answer is a question for the lyrics pane, which asks on demand.

  LyricsOriginProvider call(LibrarySong song) =>
      LyricsOriginProvider._(argument: song, from: this);

  @override
  String toString() => r'lyricsOriginProvider';
}

/// Whether the device remembers [song] as a favourite.
///
/// A FutureProvider, not a Notifier: the database is the record and writes
/// invalidate this family, so every surface showing the answer rebuilds from
/// the same source of truth instead of each caching its own.

@ProviderFor(favouriteState)
final favouriteStateProvider = FavouriteStateFamily._();

/// Whether the device remembers [song] as a favourite.
///
/// A FutureProvider, not a Notifier: the database is the record and writes
/// invalidate this family, so every surface showing the answer rebuilds from
/// the same source of truth instead of each caching its own.

final class FavouriteStateProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether the device remembers [song] as a favourite.
  ///
  /// A FutureProvider, not a Notifier: the database is the record and writes
  /// invalidate this family, so every surface showing the answer rebuilds from
  /// the same source of truth instead of each caching its own.
  FavouriteStateProvider._({
    required FavouriteStateFamily super.from,
    required LibrarySong super.argument,
  }) : super(
         retry: null,
         name: r'favouriteStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$favouriteStateHash();

  @override
  String toString() {
    return r'favouriteStateProvider'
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
    return favouriteState(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is FavouriteStateProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$favouriteStateHash() => r'b8db3c043ba60412043e86a29ff60455b8ce29b4';

/// Whether the device remembers [song] as a favourite.
///
/// A FutureProvider, not a Notifier: the database is the record and writes
/// invalidate this family, so every surface showing the answer rebuilds from
/// the same source of truth instead of each caching its own.

final class FavouriteStateFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<bool>, LibrarySong> {
  FavouriteStateFamily._()
    : super(
        retry: null,
        name: r'favouriteStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether the device remembers [song] as a favourite.
  ///
  /// A FutureProvider, not a Notifier: the database is the record and writes
  /// invalidate this family, so every surface showing the answer rebuilds from
  /// the same source of truth instead of each caching its own.

  FavouriteStateProvider call(LibrarySong song) =>
      FavouriteStateProvider._(argument: song, from: this);

  @override
  String toString() => r'favouriteStateProvider';
}
