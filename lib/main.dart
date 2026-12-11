import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/desktop/mini_player/link.dart';
import 'package:groovy_box/desktop/mini_player/mini_actions.dart';
import 'package:groovy_box/desktop/mini_player/mini_artwork.dart';
import 'package:groovy_box/desktop/mini_player/mini_lyrics.dart';
import 'package:groovy_box/desktop/mini_player/mini_playback.dart';
import 'package:groovy_box/desktop/mini_player/mini_player_app.dart';
import 'package:groovy_box/desktop/mini_player/window.dart';
import 'package:groovy_box/core/glass.dart';
import 'package:groovy_box/core/image_cache.dart';
import 'package:groovy_box/core/update_preferences.dart';
import 'package:groovy_box/core/router.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/local_import.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/store.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/player/session.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/widgets/activity_indicator.dart';
import 'package:groovy_box/widgets/artwork_pixels.dart';
import 'package:groovy_box/widgets/volume_hud.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart' hide Window;

/// Translations live in `assets/i18n/<language>-<COUNTRY>.json`, one file per
/// locale, matching the path declared under `flutter.assets` in pubspec.yaml.
const kTranslationsPath = 'assets/i18n';
const kSupportedLocales = [Locale('en', 'US'), Locale('zh', 'CN')];
const kFallbackLocale = Locale('en', 'US');

/// Window size on first launch. A player is a tall column — cover, title,
/// scrubber, controls — so the default leans narrow rather than wide.
const kDefaultWindowSize = Size(420, 760);
const kMinimumWindowSize = Size(380, 620);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A platform-channel failure (Apple Music auth is the current one) arrives
  // as an async error, and a release build otherwise dies with no trace. Log
  // the error and keep the app alive long enough to report it.
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    debugPrint('[Unhandled] $error\n$stack');
    return true;
  };

  // Before either engine paints: a cover-heavy first screen should not spend
  // the session evicting the images it just decoded.
  configureImageCache();

  // The mini player runs a second Flutter engine in its own window. This
  // engine boots through the same `main`, so detect it before any heavy init:
  // the guest never constructs a Player, registers no audio session, and
  // opens no media session — it renders what the host publishes and forwards
  // transport commands to it.
  if (!kIsWeb && DesktopWindowFrame.isPlatformDesktop) {
    try {
      final controller = await WindowController.fromCurrentEngine();
      final raw = controller.arguments;
      final args = raw.isEmpty ? null : jsonDecode(raw);
      if (args is Map && args['kind'] == 'miniPlayer') {
        await _runMiniPlayer(args['mainWindowId'] as int?);
        return;
      }
    } catch (_) {
      // Not a secondary engine — continue with normal startup. Any platform
      // without the plugin lands here too; the mini player is desktop-only.
    }
  }

  // Read once before the first frame: an offline launch must open in offline
  // mode, not paint the online dashboard for a frame and then replace it.
  // The provider keeps listening from here, so this is only the starting
  // answer; a platform without the channel stays optimistically online.
  final connectivity = Connectivity();
  var initiallyOnline = true;
  try {
    // A platform whose radio takes a while to answer must not hold the first
    // frame: the stream corrects the guess as soon as it reports.
    final results = await connectivity.checkConnectivity().timeout(
      const Duration(milliseconds: 500),
    );
    initiallyOnline = results.any(
      (result) => result != ConnectivityResult.none,
    );
  } catch (error) {
    debugPrint('[Network] Initial connectivity unavailable: $error');
  }

  // Reads the saved locale and the device locale from prefs before the first
  // frame, so the first frame is already in the user's language.
  await EasyLocalization.ensureInitialized();

  // libmpv has to be loaded before the first Player is constructed, which the
  // shell does as soon as it mounts.
  MediaKit.ensureInitialized();

  // Configure mobile/desktop audio session category for background playback
  // and system media focus before initializing AudioService.
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (error) {
      debugPrint('[AudioSession] Pre-init error: $error');
    }
  }

  // The media session comes up before the UI: the platform can hand a media
  // button to an app whose first frame has not been drawn, and the handler has
  // to exist to take it. Playback attaches itself once the shell mounts.
  final audioHandler = await AudioService.init(
    builder: GroovyBoxAudioHandler.new,
    config: AudioServiceConfig(
      androidNotificationChannelId: 'dev.solsynth.rhythmBox.channel.audio',
      // The channel name is what the OS settings screen shows. It is resolved
      // before the widget tree exists, so the singleton translator is used;
      // Android keeps the name from the first run anyway.
      androidNotificationChannelName: 'notificationChannelName'.tr(),
      // The status bar draws small icons as a tinted alpha mask, so the
      // full-colour launcher icon would come out as a solid blob. The drawable
      // is the same transparent mono note used for Android 13 themed icons.
      androidNotificationIcon: 'drawable/ic_stat_groovy',
      androidNotificationOngoing: true,
      // Covers are served by the library at whatever size is asked for; the
      // notification never needs more than a thumbnail.
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    ),
  );

  if (DesktopWindowFrame.isPlatformDesktop) {
    // The window exists before this engine runs — the runner created it — so
    // `getCurrent` answers immediately and the options apply to it directly.
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      window
        ..title = 'GroovyBox'
        ..minimumSize = kMinimumWindowSize.toNative()
        ..titleBarStyle = TitleBarStyle.hidden
        ..isWindowControlButtonsVisible = true
        ..backgroundColor = Colors.transparent.toNative();
      window.setSize(kDefaultWindowSize.toNative(), false);
      window.center();
      window.show();
      window.focus();
    }
    // Wayland ignores the hidden-title-bar hint until the window is frameless.
    if (Platform.isLinux &&
        Platform.environment.containsKey('WAYLAND_DISPLAY')) {
      try {
        window?.setFrameless(true);
      } catch (error) {
        debugPrint('[Window] Could not go frameless on Wayland: $error');
      }
    }
  }

  // The local library is opened before the first frame for the same reason
  // prefs are: the player records a play as soon as a track starts, and a
  // database still opening would surface as a stutter on the first song. The
  // first query runs here on purpose — drift opens lazily, so a file the
  // platform refuses would otherwise only surface as a failed write mid-song.
  // A machine that refuses the file still plays: it just keeps no history and
  // asks the network for lyrics every time.
  LibraryDatabase? library;
  try {
    library = LibraryDatabase();
    await library.customSelect('SELECT 1').getSingle();
  } catch (error) {
    debugPrint('[Library] Database unavailable: $error');
    library = null;
  }
  final prefs = await SharedPreferences.getInstance();

  // Imported files live in the app's own support directory. Resolving it
  // before the first frame keeps the local library synchronous to read, like
  // the database; a platform that refuses it still runs, just without local
  // files.
  String? localLibraryPath;
  try {
    localLibraryPath = await localMusicDirectory();
  } catch (error) {
    debugPrint('[Library] Local music directory unavailable: $error');
  }

  // Downloads live under the same support directory as imports, in a folder
  // of their own: a machine that refuses one still runs, just without
  // offline copies. The folder is created on the first download, not here,
  // so an app that never downloads writes nothing.
  String? downloadPath;
  String? artCachePath;
  try {
    final support = await getApplicationSupportDirectory();
    downloadPath = p.join(support.path, kDownloadDirectory);
    artCachePath = p.join(support.path, kArtworkCacheDirectory);
  } catch (error) {
    debugPrint('[Downloads] Download directory unavailable: $error');
  }
  // User-installed library plugins, before the first frame: a connected
  // plugin's rows are stored configs, and the sources they resolve to have to
  // exist by the time the shell reads the library list. The guest engine
  // returns from `_runMiniPlayer` long before this line, so plugins are never
  // loaded twice.
  await (PluginHost.instance ??= PluginHost()).boot();

  // Owned here rather than by `ProviderScope` so the launch-time update check
  // can read it without a widget: the check runs while the shell is still
  // building, and it is the only reader before the first frame.
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWithValue(connectivity),
      networkStatusProvider.overrideWith(
        () => NetworkStatus(initial: initiallyOnline, checkOnBuild: false),
      ),
      audioHandlerProvider.overrideWithValue(audioHandler),
      libraryDatabaseProvider.overrideWithValue(library),
      localLibraryPathProvider.overrideWithValue(localLibraryPath),
      defaultDownloadDirectoryProvider.overrideWithValue(downloadPath),
      artworkCacheDirectoryProvider.overrideWithValue(artCachePath),
      // The host half of the mini player's channel: created here so the
      // command handler is registered before the second engine launches.
      miniPlayerLinkProvider.overrideWithValue(MiniPlayerLink.host()),
    ],
  );

  // Existing imports were written before a Local Files library was a stored
  // connection. Adopt them into one now, once, so an upgrade keeps the songs
  // the user already imported.
  await _migrateLegacyLocalLibrary(container, library, localLibraryPath);

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: EasyLocalization(
        supportedLocales: kSupportedLocales,
        path: kTranslationsPath,
        fallbackLocale: kFallbackLocale,
        useFallbackTranslations: true,
        child: const GroovyBoxApp(),
      ),
    ),
  );

  // Check existing downloads for missing lyrics in the background. Also
  // initializes the keepAlive controller so reconnecting later triggers a
  // check automatically.
  unawaited(
    container.read(downloadsControllerProvider.notifier).syncDownloadedLyrics(),
  );

  // After `runApp` so the first frame is not waiting on the network, and
  // unawaited so a feed that never answers cannot hold a launch open. An
  // offline launch has no feed to read, and asking would only add a timeout.
  if (initiallyOnline) {
    unawaited(
      runLaunchUpdateCheck(
        container,
        resolveContext: () => appNavigatorContext(container),
      ),
    );
  }
}

/// Turns the old implicit local library into a stored one.
///
/// Before local libraries were connections there was one fixed folder and no
/// config. If that folder has imports, a `local` config pointing at it is
/// added so the songs stay browsable. A preference marks the check done, so a
/// library the user later removes is not recreated on the next launch.
Future<void> _migrateLegacyLocalLibrary(
  ProviderContainer container,
  LibraryDatabase? database,
  String? directory,
) async {
  const key = 'app_local_library_migrated';
  final prefs = container.read(sharedPreferencesProvider);
  if (prefs.getBool(key) == true) return;
  if (database == null || directory == null) return;
  try {
    final hasLocal = container
        .read(sourceStoreProvider)
        .any((config) => config.kind == LibraryKind.local);
    if (!hasLocal && (await database.localFileRows()).isNotEmpty) {
      await container
          .read(sourceStoreProvider.notifier)
          .add(
            SourceConfig(
              id: kLocalSourceId,
              kind: LibraryKind.local,
              baseUrl: directory,
              displayName: '',
            ),
          );
    }
    await prefs.setBool(key, true);
  } catch (error) {
    // Not fatal: the app still runs, and the next launch tries again.
    debugPrint('[Library] Could not migrate the legacy local library: $error');
  }
}

/// Boots the secondary engine that renders the mini player window.
///
/// Deliberately minimal: no MediaKit, no AudioService, no AudioSession — the
/// guest never constructs a `Player`, so loading libmpv here would only waste
/// startup time and memory. What it does read is the library database and the
/// local music directory, both with the same failure posture as the main path:
/// a machine that refuses them still shows a mini player, just without local
/// artwork or cached lyrics.
Future<void> _runMiniPlayer(int? mainWindowId) async {
  await EasyLocalization.ensureInitialized();

  // The guest engine manages its own window: small, always on top, and
  // hiding instead of closing so reopening is instant.
  //
  // `getCurrent` is not usable here: nativeapi answers it from the app's
  // window list, not from this engine, so it returns the main window and
  // every "mini player" operation would act on the app. The host passes its
  // own window id in the launch arguments, and the one that is not it is
  // this engine's window.
  setMainWindowId(mainWindowId);
  final window = miniPlayerWindow();
  if (window != null) {
    // The window is frameless like the main one, so [DesktopWindowFrame]
    // draws the title bar and the window controls for both: one chrome, one
    // place to change it. macOS keeps its traffic lights on the hidden bar.
    window
      ..title = 'GroovyBox Mini'
      // The bar shape is one fixed size: it opens at exactly the height its
      // overlay fits. Panes relax the ceiling when they open.
      ..minimumSize = const Size(
        kMiniPlayerMinWidth,
        kMiniPlayerBarHeight,
      ).toNative()
      ..maximumSize = const Size(
        kMiniPlayerMaxWidth,
        kMiniPlayerBarHeight,
      ).toNative()
      // A fixed-height bar has nothing to zoom to, and AppKit's double-click
      // zoom on a window whose bounds are animated from Dart crashed inside
      // NSWindow. With the property off, the title-band double-click is a
      // no-op on every desktop platform instead of a resize.
      ..isMaximizable = false
      ..isAlwaysOnTop = true
      ..backgroundColor = Colors.transparent.toNative()
      ..titleBarStyle = TitleBarStyle.hidden
      ..isWindowControlButtonsVisible = true;
    window.setSize(
      const Size(kMiniPlayerBarWidth, kMiniPlayerBarHeight).toNative(),
      false,
    );
    window.center();
    window.show();
  }

  // The guest never opens the library database. Even with WAL, a second
  // engine opening the same SQLite file while the main engine holds a write
  // connection corrupted the Dart heap on macOS: two drift instances, two
  // page caches, one file. The guest renders what the host publishes; the
  // lyrics pane falls back to the network resolver when the cache is out of
  // reach.
  // The guest backs SharedPreferences with an in-memory store instead of the
  // platform plugin (see the engine-registration note in MainFlutterWindow):
  // the provider tree reads it exactly as the host does, the values are
  // defaults and last for the window's lifetime, and no native code runs twice.
  SharedPreferencesStorePlatform.instance =
      InMemorySharedPreferencesStore.empty();
  final prefs = await SharedPreferences.getInstance();

  const libraryDatabase = null;
  const localLibraryPath = null;

  final link = MiniPlayerLink.guest();
  await link.startGuest();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(libraryDatabase),
        localLibraryPathProvider.overrideWithValue(localLibraryPath),
        downloadDirectoryProvider.overrideWithValue(localLibraryPath),
        artworkCacheDirectoryProvider.overrideWithValue(localLibraryPath),
        miniPlayerLinkProvider.overrideWithValue(link),
        playbackProvider.overrideWith(MiniPlayback.new),
        // Covers and the track's writes are the host's: the guest holds no
        // sources, no database and no account session, so both providers are
        // the link and nothing else.
        miniArtworkSourceProvider.overrideWithValue(MiniArtworkSource(link)),
        miniActionsProvider.overrideWithValue(MiniActions(link)),
        artworkPixelsProvider.overrideWith(
          (ref, handle) => ref.watch(miniArtworkSourceProvider).pixels(handle),
        ),
        // The guest has no database, so every lyric it shows is the host's:
        // the resolver is the link, not a local chain over an absent cache.
        lyricsResolverProvider.overrideWith(
          (ref) async => HostLyricsResolver(link),
        ),
      ],
      child: EasyLocalization(
        supportedLocales: kSupportedLocales,
        path: kTranslationsPath,
        fallbackLocale: kFallbackLocale,
        useFallbackTranslations: true,
        child: const MiniPlayerApp(),
      ),
    ),
  );
}

class GroovyBoxApp extends ConsumerWidget {
  const GroovyBoxApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themes = ref.watch(appThemeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(routerProvider);
    final glass = ref.watch(glassEffectsEnabledProvider);

    return MaterialApp.router(
      title: 'GroovyBox',
      debugShowCheckedModeBanner: false,
      color: Colors.transparent,
      theme: themes.light,
      darkTheme: themes.dark,
      themeMode: switch (themeMode) {
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
        AppThemeMode.system => ThemeMode.system,
      },
      // The app's own strings come from easy_localization; Material, Cupertino
      // and the widgets layer need their own delegates for zh-CN dates, dialog
      // labels and text direction.
      supportedLocales: kSupportedLocales,
      locale: context.locale,
      localizationsDelegates: [
        ...context.localizationDelegates,
        // material_ui's group carries the Material, Cupertino and widgets
        // delegates, so zh-CN dialog labels and dates come from one import.
        ...GlobalMaterialLocalizations.delegates,
      ],
      routerConfig: router.config(),
      builder: (context, child) {
        // A plain `'key'.tr()` reads easy_localization's process-wide
        // singleton and does not subscribe to it, so a locale change only
        // rebuilds the widgets above the delegate. Keying the frame on the
        // locale remounts the routed content, which is what makes every
        // label on screen change language the moment the user picks one.
        return KeyedSubtree(
          key: ValueKey(context.locale),
          // The frame is created once, around the routed content: pages never
          // draw window chrome themselves.
          // The glass scope wraps the frame, so every floating surface shares
          // one setting and one paint switch.
          child: GlassEffects(
            enabled: glass,
            child: DesktopWindowFrame(
              isDesktopPlatform: DesktopWindowFrame.isPlatformDesktop,
              title: const _WindowTitle(),
              // Closing the window ends the app; a music player sitting in the
              // tray with no UI would be a surprise, not a convenience.
              onClose: () => WindowManager.instance.getCurrent()?.close(),
              // Global rather than per page: a favourite write or a sync is
              // the window's work, and the surface that started it may close
              // before the network answers.
              // The level pill joins the activity pill: both report window
              // work over whatever page is on screen, and neither is a tap
              // target.
              overlays: const [GlobalActivityIndicator(), GlobalVolumeHud()],
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      },
    );
  }
}

/// Title shown in the frameless title bar. Kept as its own widget so the frame
/// can place it without the app passing a live provider read into a const
/// constructor.
class _WindowTitle extends ConsumerWidget {
  const _WindowTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'GroovyBox',
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}
