import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/context_menu_context.dart';
import 'package:groovy_box/core/image_cache.dart';
import 'package:groovy_box/core/lifecycle.dart';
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
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/mock/mock_mode.dart';
import 'package:groovy_box/player/session.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/widgets/activity_indicator.dart';
import 'package:groovy_box/widgets/volume_hud.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:multiview_desktop/multiview_desktop.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Window size on first launch. A player is a tall column — cover, title,
/// scrubber, controls — so the default leans narrow rather than wide.
const kDefaultWindowSize = Size(420, 760);
const kMinimumWindowSize = Size(380, 620);

Future<void> main() async {
  // The desktop shell re-dispatches a nested lifecycle state (see
  // [GroovyBoxBinding]); the binding delivers it after the outer state instead
  // of in the middle of it.
  GroovyBoxBinding();

  // A platform-channel failure (Apple Music auth is the current one) arrives
  // as an async error, and a release build otherwise dies with no trace. Log
  // the error and keep the app alive long enough to report it.
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    debugPrint('[Unhandled] $error\n$stack');
    return true;
  };

  // Before the window paints: a cover-heavy first screen should not spend
  // the session evicting the images it just decoded.
  configureImageCache();

  // libmpv has to be loaded before the first Player is constructed, which the
  // shell does as soon as it mounts.
  MediaKit.ensureInitialized();

  // Everything the first frame needs is independent I/O, so it all starts at
  // once: the window waits for the slowest read instead of their sum.
  final connectivity = Connectivity();
  final connectivityFuture = _initialConnectivity(connectivity);
  final localizationFuture = EasyLocalization.ensureInitialized();
  final prefsFuture = SharedPreferences.getInstance();
  final libraryFuture = _openLibrary();
  final localLibraryFuture = _resolveLocalLibraryPath();
  final supportFuture = _resolveSupportDirectory();
  final audioSessionFuture = _configureAudioSession();
  final mockFuture = kMockMode ? MockAssets.prepare() : Future<void>.value();

  // The media session comes up before the UI: the platform can hand a media
  // button to an app whose first frame has not been drawn, and the handler has
  // to exist to take it. Playback attaches itself once the shell mounts.
  //
  // Its channel name is translated and the audio session category has to be
  // configured first, so it waits for those two reads and overlaps with the
  // rest of the startup.
  final audioHandlerFuture =
      Future.wait([localizationFuture, audioSessionFuture]).then(
        (_) => AudioService.init(
          builder: GroovyBoxAudioHandler.new,
          config: AudioServiceConfig(
            androidNotificationChannelId:
                'dev.solsynth.rhythmBox.channel.audio',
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
        ),
      );

  // Read once before the first frame: an offline launch must open in offline
  // mode, not paint the online dashboard for a frame and then replace it.
  // The provider keeps listening from here, so this is only the starting
  // answer; a platform without the channel stays optimistically online.
  final initiallyOnline = await connectivityFuture;
  final prefs = await prefsFuture;
  final library = await libraryFuture;
  final localLibraryPath = await localLibraryFuture;
  final support = await supportFuture;
  final audioHandler = await audioHandlerFuture;
  await mockFuture;

  // The plugin runtime resolves its own translation tables before the first
  // frame, so the saved language has to be known here rather than only once
  // the widget tree mounts.
  currentAppLocaleTag = _startupLocaleTag(prefs);

  // Downloads live under the same support directory as imports, in a folder
  // of their own: a machine that refuses one still runs, just without
  // offline copies. The folder is created on the first download, not here,
  // so an app that never downloads writes nothing.
  String? downloadPath;
  String? artCachePath;
  if (support != null) {
    downloadPath = p.join(support.path, kDownloadDirectory);
    artCachePath = p.join(support.path, kArtworkCacheDirectory);
  }

  // The host is installed before the container so plugin-backed configs
  // resolve to a source from the first build; its runtime boots after the
  // first frame, and the source list rebuilds when it finishes.
  final pluginHost = PluginHost.instance ??= PluginHost();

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
      if (kMockMode) ...mockProviderOverrides(),
    ],
  );

  // Existing imports were written before a Local Files library was a stored
  // connection. Adopt them into one now, once, so an upgrade keeps the songs
  // the user already imported. The native menu context is independent of it
  // and must be ready before the first context-menu widget mounts; the two
  // run together.
  await Future.wait([
    if (!kMockMode)
      _migrateLegacyLocalLibrary(container, library, localLibraryPath),
    ensureNativeContextMenuReady(),
  ]);

  // One widget tree and one provider container for every desktop window: the
  // mini player reads the same playback, library and account providers as the
  // main window, rather than mirroring them across an engine boundary.
  Widget root(Widget child) => UncontrolledProviderScope(
    container: container,
    child: EasyLocalization(
      supportedLocales: kSupportedLocales,
      path: kTranslationsPath,
      fallbackLocale: kFallbackLocale,
      useFallbackTranslations: true,
      child: child,
    ),
  );

  if (DesktopWindowFrame.isPlatformDesktop) {
    runMultiApp(
      home: (context, id) => const GroovyBoxApp(),
      // Every view is wrapped here, so a secondary window sees the same
      // providers and the same translations as the main one.
      globalScope: root,
      config: MultiAppConfig(
        // Closing the main window ends the app: a music player sitting in the
        // dock with no UI would be a surprise, not a convenience.
        macosParams: MacosPlatformParams(saveLastWindowToReopen: false),
        mainWindowOptions: WindowOptions(
          title: 'GroovyBox',
          size: kDefaultWindowSize,
          minimumSize: kMinimumWindowSize,
          alignment: Alignment.center,
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: true,
          backgroundColor: Colors.transparent,
        ),
      ),
    );
  } else {
    runApp(root(const GroovyBoxApp()));
  }

  // The plugin runtime is the slowest startup step and nothing on the first
  // frame needs it: boot it once the window is on screen. The source list
  // watches the host, so plugin-backed libraries appear as soon as it lands.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(pluginHost.boot());
  });

  // Check existing downloads for missing lyrics in the background. Also
  // initializes the keepAlive controller so reconnecting later triggers a
  // check automatically.
  unawaited(
    container.read(downloadsControllerProvider.notifier).syncDownloadedLyrics(),
  );

  // After the first frame is scheduled so it is not waiting on the network, and
  // unawaited so a feed that never answers cannot hold a launch open. An
  // offline launch has no feed to read, and asking would only add a timeout.
  if (initiallyOnline && !kMockMode) {
    unawaited(
      runLaunchUpdateCheck(
        container,
        resolveContext: () => appNavigatorContext(container),
      ),
    );
  }
}

/// The starting connectivity answer, bounded so a slow radio cannot hold the
/// first frame: the stream corrects the guess as soon as it reports.
Future<bool> _initialConnectivity(Connectivity connectivity) async {
  try {
    final results = await connectivity.checkConnectivity().timeout(
      const Duration(milliseconds: 500),
    );
    return results.any((result) => result != ConnectivityResult.none);
  } catch (error) {
    debugPrint('[Network] Initial connectivity unavailable: $error');
    return true;
  }
}

/// Opens the local library before the first frame for the same reason prefs
/// are: the player records a play as soon as a track starts, and a database
/// still opening would surface as a stutter on the first song. The first query
/// runs here on purpose — drift opens lazily, so a file the platform refuses
/// would otherwise only surface as a failed write mid-song. A machine that
/// refuses the file still plays: it just keeps no history and asks the network
/// for lyrics every time.
Future<LibraryDatabase?> _openLibrary() async {
  if (kMockMode) return null;
  try {
    final library = LibraryDatabase();
    await library.customSelect('SELECT 1').getSingle();
    return library;
  } catch (error) {
    debugPrint('[Library] Database unavailable: $error');
    return null;
  }
}

/// Imported files live in the app's own support directory. Resolving it
/// before the first frame keeps the local library synchronous to read, like
/// the database; a platform that refuses it still runs, just without local
/// files.
Future<String?> _resolveLocalLibraryPath() async {
  try {
    return await localMusicDirectory();
  } catch (error) {
    debugPrint('[Library] Local music directory unavailable: $error');
    return null;
  }
}

/// The support directory downloads and covers live under. A platform that
/// refuses it still runs, just without offline copies.
Future<Directory?> _resolveSupportDirectory() async {
  try {
    return await getApplicationSupportDirectory();
  } catch (error) {
    debugPrint('[Downloads] Download directory unavailable: $error');
    return null;
  }
}

/// Configures the mobile/desktop audio session category for background
/// playback and system media focus before initializing AudioService.
Future<void> _configureAudioSession() async {
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
    return;
  }
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  } catch (error) {
    debugPrint('[AudioSession] Pre-init error: $error');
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

/// The language the first frame will render, read the way easy_localization
/// picks it: a saved choice wins, otherwise the device's language, otherwise
/// the app's fallback.
String _startupLocaleTag(SharedPreferences prefs) {
  final saved = prefs.getString('locale')?.replaceAll('_', '-');
  if (saved != null) {
    final language = saved.contains('-') ? saved.split('-').first : saved;
    for (final locale in kSupportedLocales) {
      if (locale.toLanguageTag() == saved || locale.languageCode == language) {
        return locale.toLanguageTag();
      }
    }
  }
  final device = WidgetsBinding.instance.platformDispatcher.locale;
  for (final locale in kSupportedLocales) {
    if (locale.languageCode == device.languageCode) {
      return locale.toLanguageTag();
    }
  }
  return kFallbackLocale.toLanguageTag();
}

class GroovyBoxApp extends ConsumerWidget {
  const GroovyBoxApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    currentAppLocaleTag = context.locale.toLanguageTag();
    final themes = ref.watch(appThemeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(routerProvider);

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
          child: DesktopWindowFrame(
            isDesktopPlatform: DesktopWindowFrame.isPlatformDesktop,
            title: const _WindowTitle(),
            // Global rather than per page: a favourite write or a sync is
            // the window's work, and the surface that started it may close
            // before the network answers.
            // The level pill joins the activity pill: both report window
            // work over whatever page is on screen, and neither is a tap
            // target.
            overlays: const [GlobalActivityIndicator(), GlobalVolumeHud()],
            child: child ?? const SizedBox.shrink(),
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
