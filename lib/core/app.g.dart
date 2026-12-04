// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The platform prefs store, opened in `main` and injected into the container.
///
/// Overriding it (instead of calling `getInstance` inside providers) keeps the
/// store synchronous to read, so the first frame already knows the theme and
/// whether a server is configured.

@ProviderFor(sharedPreferences)
final sharedPreferencesProvider = SharedPreferencesProvider._();

/// The platform prefs store, opened in `main` and injected into the container.
///
/// Overriding it (instead of calling `getInstance` inside providers) keeps the
/// store synchronous to read, so the first frame already knows the theme and
/// whether a server is configured.

final class SharedPreferencesProvider
    extends
        $FunctionalProvider<
          SharedPreferences,
          SharedPreferences,
          SharedPreferences
        >
    with $Provider<SharedPreferences> {
  /// The platform prefs store, opened in `main` and injected into the container.
  ///
  /// Overriding it (instead of calling `getInstance` inside providers) keeps the
  /// store synchronous to read, so the first frame already knows the theme and
  /// whether a server is configured.
  SharedPreferencesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sharedPreferencesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sharedPreferencesHash();

  @$internal
  @override
  $ProviderElement<SharedPreferences> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SharedPreferences create(Ref ref) {
    return sharedPreferences(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SharedPreferences value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SharedPreferences>(value),
    );
  }
}

String _$sharedPreferencesHash() => r'202c01c26ca87869b7483dea241401711caea82b';

/// Which sections the user has folded away, per page.
///
/// Pages are one long scroll of shelves, and someone who came for their
/// playlists should not have to scroll past every album to reach them. A
/// folded section keeps its header — so the way back is always visible — and
/// the set is remembered: folding once is a decision about how this user
/// reads their own dashboard, not a gesture repeated every launch.
///
/// Keys are `page:id` — see [FoldableSection] — so a fold on one page never
/// moves a section on another. The old library-only set is still read once
/// and folded in: a user's existing folds are a decision already made.

@ProviderFor(CollapsedSections)
final collapsedSectionsProvider = CollapsedSectionsProvider._();

/// Which sections the user has folded away, per page.
///
/// Pages are one long scroll of shelves, and someone who came for their
/// playlists should not have to scroll past every album to reach them. A
/// folded section keeps its header — so the way back is always visible — and
/// the set is remembered: folding once is a decision about how this user
/// reads their own dashboard, not a gesture repeated every launch.
///
/// Keys are `page:id` — see [FoldableSection] — so a fold on one page never
/// moves a section on another. The old library-only set is still read once
/// and folded in: a user's existing folds are a decision already made.
final class CollapsedSectionsProvider
    extends $NotifierProvider<CollapsedSections, Set<String>> {
  /// Which sections the user has folded away, per page.
  ///
  /// Pages are one long scroll of shelves, and someone who came for their
  /// playlists should not have to scroll past every album to reach them. A
  /// folded section keeps its header — so the way back is always visible — and
  /// the set is remembered: folding once is a decision about how this user
  /// reads their own dashboard, not a gesture repeated every launch.
  ///
  /// Keys are `page:id` — see [FoldableSection] — so a fold on one page never
  /// moves a section on another. The old library-only set is still read once
  /// and folded in: a user's existing folds are a decision already made.
  CollapsedSectionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'collapsedSectionsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$collapsedSectionsHash();

  @$internal
  @override
  CollapsedSections create() => CollapsedSections();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$collapsedSectionsHash() => r'c6afa56f13c1eeceede5d234814bcb80f6c6f8c0';

/// Which sections the user has folded away, per page.
///
/// Pages are one long scroll of shelves, and someone who came for their
/// playlists should not have to scroll past every album to reach them. A
/// folded section keeps its header — so the way back is always visible — and
/// the set is remembered: folding once is a decision about how this user
/// reads their own dashboard, not a gesture repeated every launch.
///
/// Keys are `page:id` — see [FoldableSection] — so a fold on one page never
/// moves a section on another. The old library-only set is still read once
/// and folded in: a user's existing folds are a decision already made.

abstract class _$CollapsedSections extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ThemeModeNotifier)
final themeModeProvider = ThemeModeNotifierProvider._();

final class ThemeModeNotifierProvider
    extends $NotifierProvider<ThemeModeNotifier, AppThemeMode> {
  ThemeModeNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'themeModeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$themeModeNotifierHash();

  @$internal
  @override
  ThemeModeNotifier create() => ThemeModeNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppThemeMode value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppThemeMode>(value),
    );
  }
}

String _$themeModeNotifierHash() => r'903366b15ec0790d3b12e7876e964939243ada15';

abstract class _$ThemeModeNotifier extends $Notifier<AppThemeMode> {
  AppThemeMode build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AppThemeMode, AppThemeMode>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AppThemeMode, AppThemeMode>,
              AppThemeMode,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The app's palette: the user's own seed, or the playing cover's, when
/// dynamic colour is on and the track has a cover worth reading.
///
/// Theme sets are cached per seed: [createAppThemeSet] builds the whole
/// Material scheme twice, and this provider rebuilds on every track change.

@ProviderFor(appTheme)
final appThemeProvider = AppThemeProvider._();

/// The app's palette: the user's own seed, or the playing cover's, when
/// dynamic colour is on and the track has a cover worth reading.
///
/// Theme sets are cached per seed: [createAppThemeSet] builds the whole
/// Material scheme twice, and this provider rebuilds on every track change.

final class AppThemeProvider
    extends $FunctionalProvider<ThemeSet, ThemeSet, ThemeSet>
    with $Provider<ThemeSet> {
  /// The app's palette: the user's own seed, or the playing cover's, when
  /// dynamic colour is on and the track has a cover worth reading.
  ///
  /// Theme sets are cached per seed: [createAppThemeSet] builds the whole
  /// Material scheme twice, and this provider rebuilds on every track change.
  AppThemeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appThemeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appThemeHash();

  @$internal
  @override
  $ProviderElement<ThemeSet> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ThemeSet create(Ref ref) {
    return appTheme(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ThemeSet value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ThemeSet>(value),
    );
  }
}

String _$appThemeHash() => r'eb4df4166e505e496ec76baecd2e8d6ae070fbcc';

/// Last volume, restored so the window does not startle the user.

@ProviderFor(initialVolume)
final initialVolumeProvider = InitialVolumeProvider._();

/// Last volume, restored so the window does not startle the user.

final class InitialVolumeProvider
    extends $FunctionalProvider<double, double, double>
    with $Provider<double> {
  /// Last volume, restored so the window does not startle the user.
  InitialVolumeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'initialVolumeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$initialVolumeHash();

  @$internal
  @override
  $ProviderElement<double> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  double create(Ref ref) {
    return initialVolume(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(double value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<double>(value),
    );
  }
}

String _$initialVolumeHash() => r'6f6f08d339403948fd5aa2eaa53a8a8b3e226e74';

/// Whether chrome draws liquid glass. On by default: it is the app's look,
/// and the flat fallback exists for machines where the shader pass is too
/// expensive to pay on every scroll frame.

@ProviderFor(GlassEffectsEnabled)
final glassEffectsEnabledProvider = GlassEffectsEnabledProvider._();

/// Whether chrome draws liquid glass. On by default: it is the app's look,
/// and the flat fallback exists for machines where the shader pass is too
/// expensive to pay on every scroll frame.
final class GlassEffectsEnabledProvider
    extends $NotifierProvider<GlassEffectsEnabled, bool> {
  /// Whether chrome draws liquid glass. On by default: it is the app's look,
  /// and the flat fallback exists for machines where the shader pass is too
  /// expensive to pay on every scroll frame.
  GlassEffectsEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'glassEffectsEnabledProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$glassEffectsEnabledHash();

  @$internal
  @override
  GlassEffectsEnabled create() => GlassEffectsEnabled();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$glassEffectsEnabledHash() =>
    r'55f146f200366968a87c24a7d888330603034f2d';

/// Whether chrome draws liquid glass. On by default: it is the app's look,
/// and the flat fallback exists for machines where the shader pass is too
/// expensive to pay on every scroll frame.

abstract class _$GlassEffectsEnabled extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether lyrics show pronunciation (Romanization / Romaji / Pinyin / Hangul).
/// On by default.

@ProviderFor(LyricsPronunciationEnabled)
final lyricsPronunciationEnabledProvider =
    LyricsPronunciationEnabledProvider._();

/// Whether lyrics show pronunciation (Romanization / Romaji / Pinyin / Hangul).
/// On by default.
final class LyricsPronunciationEnabledProvider
    extends $NotifierProvider<LyricsPronunciationEnabled, bool> {
  /// Whether lyrics show pronunciation (Romanization / Romaji / Pinyin / Hangul).
  /// On by default.
  LyricsPronunciationEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsPronunciationEnabledProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsPronunciationEnabledHash();

  @$internal
  @override
  LyricsPronunciationEnabled create() => LyricsPronunciationEnabled();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$lyricsPronunciationEnabledHash() =>
    r'db7170e7e6917746904dc61c3aefbdd25a15b01b';

/// Whether lyrics show pronunciation (Romanization / Romaji / Pinyin / Hangul).
/// On by default.

abstract class _$LyricsPronunciationEnabled extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether lyrics show translations. On by default.

@ProviderFor(LyricsTranslationEnabled)
final lyricsTranslationEnabledProvider = LyricsTranslationEnabledProvider._();

/// Whether lyrics show translations. On by default.
final class LyricsTranslationEnabledProvider
    extends $NotifierProvider<LyricsTranslationEnabled, bool> {
  /// Whether lyrics show translations. On by default.
  LyricsTranslationEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsTranslationEnabledProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsTranslationEnabledHash();

  @$internal
  @override
  LyricsTranslationEnabled create() => LyricsTranslationEnabled();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$lyricsTranslationEnabledHash() =>
    r'0eda632836180ced24a893372bc2cb85b63bbb45';

/// Whether lyrics show translations. On by default.

abstract class _$LyricsTranslationEnabled extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The Persona model (`provider/model-name`) a previous device chose for
/// lyric translation.
///
/// Kept so an old backup can still restore it, but no longer used: Pulsar now
/// owns the translation agent and model, and the app only sends text and a
/// language. New devices simply leave this unset.

@ProviderFor(LyricsLlmModel)
final lyricsLlmModelProvider = LyricsLlmModelProvider._();

/// The Persona model (`provider/model-name`) a previous device chose for
/// lyric translation.
///
/// Kept so an old backup can still restore it, but no longer used: Pulsar now
/// owns the translation agent and model, and the app only sends text and a
/// language. New devices simply leave this unset.
final class LyricsLlmModelProvider
    extends $NotifierProvider<LyricsLlmModel, String?> {
  /// The Persona model (`provider/model-name`) a previous device chose for
  /// lyric translation.
  ///
  /// Kept so an old backup can still restore it, but no longer used: Pulsar now
  /// owns the translation agent and model, and the app only sends text and a
  /// language. New devices simply leave this unset.
  LyricsLlmModelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lyricsLlmModelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lyricsLlmModelHash();

  @$internal
  @override
  LyricsLlmModel create() => LyricsLlmModel();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$lyricsLlmModelHash() => r'897f68444528c4ba77907eb1e6e806ed6bfe2501';

/// The Persona model (`provider/model-name`) a previous device chose for
/// lyric translation.
///
/// Kept so an old backup can still restore it, but no longer used: Pulsar now
/// owns the translation agent and model, and the app only sends text and a
/// language. New devices simply leave this unset.

abstract class _$LyricsLlmModel extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether playback continues indefinitely with random library tracks when
/// the queue reaches the end. On by default.

@ProviderFor(InfinitePlaybackEnabled)
final infinitePlaybackEnabledProvider = InfinitePlaybackEnabledProvider._();

/// Whether playback continues indefinitely with random library tracks when
/// the queue reaches the end. On by default.
final class InfinitePlaybackEnabledProvider
    extends $NotifierProvider<InfinitePlaybackEnabled, bool> {
  /// Whether playback continues indefinitely with random library tracks when
  /// the queue reaches the end. On by default.
  InfinitePlaybackEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'infinitePlaybackEnabledProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$infinitePlaybackEnabledHash();

  @$internal
  @override
  InfinitePlaybackEnabled create() => InfinitePlaybackEnabled();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$infinitePlaybackEnabledHash() =>
    r'a771a6f06836c49d7a0a3df99c9bc66429429523';

/// Whether playback continues indefinitely with random library tracks when
/// the queue reaches the end. On by default.

abstract class _$InfinitePlaybackEnabled extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Reads and writes [PlayerTuning].

@ProviderFor(PlayerTuningController)
final playerTuningControllerProvider = PlayerTuningControllerProvider._();

/// Reads and writes [PlayerTuning].
final class PlayerTuningControllerProvider
    extends $NotifierProvider<PlayerTuningController, PlayerTuning> {
  /// Reads and writes [PlayerTuning].
  PlayerTuningControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'playerTuningControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$playerTuningControllerHash();

  @$internal
  @override
  PlayerTuningController create() => PlayerTuningController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PlayerTuning value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PlayerTuning>(value),
    );
  }
}

String _$playerTuningControllerHash() =>
    r'f9604a0393e4169565f3c254fbf442fcea526a06';

/// Reads and writes [PlayerTuning].

abstract class _$PlayerTuningController extends $Notifier<PlayerTuning> {
  PlayerTuning build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PlayerTuning, PlayerTuning>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PlayerTuning, PlayerTuning>,
              PlayerTuning,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether the playing track's cover colours the window.
///
/// On by default: it is what makes the player feel like it belongs to the
/// album. Off restores the app's own teal seed everywhere.

@ProviderFor(DynamicColorEnabled)
final dynamicColorEnabledProvider = DynamicColorEnabledProvider._();

/// Whether the playing track's cover colours the window.
///
/// On by default: it is what makes the player feel like it belongs to the
/// album. Off restores the app's own teal seed everywhere.
final class DynamicColorEnabledProvider
    extends $NotifierProvider<DynamicColorEnabled, bool> {
  /// Whether the playing track's cover colours the window.
  ///
  /// On by default: it is what makes the player feel like it belongs to the
  /// album. Off restores the app's own teal seed everywhere.
  DynamicColorEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dynamicColorEnabledProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dynamicColorEnabledHash();

  @$internal
  @override
  DynamicColorEnabled create() => DynamicColorEnabled();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$dynamicColorEnabledHash() =>
    r'64e76459b0c044738957c33b7345415dca9dce01';

/// Whether the playing track's cover colours the window.
///
/// On by default: it is what makes the player feel like it belongs to the
/// album. Off restores the app's own teal seed everywhere.

abstract class _$DynamicColorEnabled extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The library the user always wants to hear from, or null for "the row's own".
///
/// Playback asks this before it opens a track: when the library holds the
/// recording, its copy plays and the row follows it there — so a queue mixed
/// from every source still sounds like the one the user picked, and a track
/// one library only sells as an excerpt plays in full from the favourite.
/// Null keeps the old rule, where each track plays from the library it came
/// from and alternates are only a fallback.
///
/// A stale id (its library was disconnected) simply matches no source, and
/// playback falls back to the track's own library.

@ProviderFor(PreferredPlaybackSource)
final preferredPlaybackSourceProvider = PreferredPlaybackSourceProvider._();

/// The library the user always wants to hear from, or null for "the row's own".
///
/// Playback asks this before it opens a track: when the library holds the
/// recording, its copy plays and the row follows it there — so a queue mixed
/// from every source still sounds like the one the user picked, and a track
/// one library only sells as an excerpt plays in full from the favourite.
/// Null keeps the old rule, where each track plays from the library it came
/// from and alternates are only a fallback.
///
/// A stale id (its library was disconnected) simply matches no source, and
/// playback falls back to the track's own library.
final class PreferredPlaybackSourceProvider
    extends $NotifierProvider<PreferredPlaybackSource, String?> {
  /// The library the user always wants to hear from, or null for "the row's own".
  ///
  /// Playback asks this before it opens a track: when the library holds the
  /// recording, its copy plays and the row follows it there — so a queue mixed
  /// from every source still sounds like the one the user picked, and a track
  /// one library only sells as an excerpt plays in full from the favourite.
  /// Null keeps the old rule, where each track plays from the library it came
  /// from and alternates are only a fallback.
  ///
  /// A stale id (its library was disconnected) simply matches no source, and
  /// playback falls back to the track's own library.
  PreferredPlaybackSourceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'preferredPlaybackSourceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$preferredPlaybackSourceHash();

  @$internal
  @override
  PreferredPlaybackSource create() => PreferredPlaybackSource();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$preferredPlaybackSourceHash() =>
    r'5ac73d7591c8a42222ff62a10987736ed1ed3ed0';

/// The library the user always wants to hear from, or null for "the row's own".
///
/// Playback asks this before it opens a track: when the library holds the
/// recording, its copy plays and the row follows it there — so a queue mixed
/// from every source still sounds like the one the user picked, and a track
/// one library only sells as an excerpt plays in full from the favourite.
/// Null keeps the old rule, where each track plays from the library it came
/// from and alternates are only a fallback.
///
/// A stale id (its library was disconnected) simply matches no source, and
/// playback falls back to the track's own library.

abstract class _$PreferredPlaybackSource extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
