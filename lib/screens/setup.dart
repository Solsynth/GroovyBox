import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/apple_adapter.dart';
import 'package:groovy_box/library/local_import.dart';
import 'package:groovy_box/library/provider_options.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/ytmusic_adapter.dart';
import 'package:groovy_box/library/plugins/plugin_adapter.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/store.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/solarpass/login_dialog.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/library_icon.dart';
import 'package:groovy_box/widgets/provider_options.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_kit/music_kit.dart' show kAppleMusicDeveloperToken;
import 'package:path/path.dart' as p;

/// Adding a library.
///
/// Pushed from settings and from the explore page's nudge; it is never the
/// app's root any more, so it always has somewhere to go back to.
///
/// One provider is chosen from a dropdown rather than a row of segments: the
/// set of kinds grows (and shrinks per platform), and a menu holds six names
/// where segments hold three. "Test connection" and "Connect" run the same
/// adapter call; the test exists so an address can be checked without
/// committing to it.
@RoutePage()
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _serverController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  // YouTube Music is the lowest-friction first connection: its sign-in is one
  // WebView button (or an optional cookie), while every other built-in kind
  // opens on a server-address form. Start there instead of making people find
  // it in the picker.
  SetupOption _option = const BuiltInOption(LibraryKind.subsonic);

  /// The plugin adapter for [_option], kept for as long as that option is
  /// selected.
  ///
  /// A plugin's QR login collects the session cookie on the adapter instance
  /// that started the login, so [completeLogin] has to be asked of that same
  /// instance. Building a fresh one per access lost the cookie and made every
  /// scanned plugin sign-in fail with "The plugin did not finish the
  /// sign-in."
  PluginAdapter? _pluginAdapter;

  /// Whether the first build has already replaced [_option] with the default
  /// the platform actually offers. YouTube Music is the lowest-friction first
  /// connection, but it is a plugin declaration now, so the default is chosen
  /// from the live option list rather than named as a built-in.
  bool _seededDefault = false;

  bool _busy = false;
  String? _error;
  String? _success;

  /// The provider settings chosen for the connection being made.
  final Map<String, String> _optionValues = {};

  /// The folder chosen for a Local Files library, or null for app storage.
  String? _localDirectory;

  /// One field per input a plugin's manifest declared. Kept here rather than
  /// in the plugin so the page owns its controllers and can dispose them with
  /// the rest of the form.
  final Map<String, TextEditingController> _declaredControllers = {};

  /// The interactive login in progress, when the adapter has one: the steps
  /// to draw and the stream of the QR step's scan state.
  List<LoginStep>? _loginSteps;
  StreamSubscription<int>? _qrPoll;
  int? _qrState; // 801 waiting, 802 scanned, 803 authorized.

  /// The code the current QR step was minted against: a `data:` URL or an
  /// image URL. Null while it is still being prepared.
  String? _qrCode;

  /// Whether the current adapter signs in through an interactive flow
  /// instead of the typed form. A plugin adapter implements the interface for
  /// every provider, so only one whose manifest declares a QR login counts.
  bool get _isInteractive =>
      adapter is InteractiveLoginAdapter &&
      (adapter as InteractiveLoginAdapter).usesInteractiveLogin;

  /// The adapter's declared sign-in, when it has one.
  DeclaredSignInAdapter? get _declared => adapter is DeclaredSignInAdapter
      ? adapter as DeclaredSignInAdapter
      : null;

  /// The adapter of the option currently picked in the picker.
  ///
  /// A built-in kind is looked up in the adapter map; a plugin provider is
  /// wrapped against the live host, because a plugin can be installed while
  /// this screen is open.
  LibraryAdapter get adapter => switch (_option) {
    BuiltInOption(:final kind) => libraryAdapters[kind]!,
    PluginOption(:final provider) => _pluginAdapter ??= PluginAdapter(
      provider,
      host: PluginHost.instance,
    ),
  };

  /// The options this platform can actually run, in display order.
  ///
  /// A plugin contributes one row per provider it declares. Local Files is
  /// offered where it can work: a platform that cannot pick a folder keeps a
  /// single app-storage library, so the option disappears once one exists.
  List<SetupOption> get _options {
    final all = setupOptions(ref.watch(pluginProvidersProvider));
    final hasLocal = ref
        .watch(sourceStoreProvider)
        .any((config) => config.kind == LibraryKind.local);
    final allowLocal = supportsCustomLocalLibraryDirectory || !hasLocal;
    return [
      for (final option in all)
        if (!(option is BuiltInOption &&
            option.kind == LibraryKind.local &&
            !allowLocal))
          option,
    ];
  }

  @override
  void initState() {
    super.initState();
    // A verdict belongs to the address it was about; editing the address
    // retires it instead of leaving a stale banner under a new host.
    _serverController.addListener(_clearOutcome);
    _syncOptionDefaults();
  }

  @override
  void dispose() {
    _serverController.removeListener(_clearOutcome);
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    for (final controller in _declaredControllers.values) {
      controller.dispose();
    }
    _qrPoll?.cancel();
    super.dispose();
  }

  void _clearOutcome() {
    if (_error == null && _success == null) return;
    setState(() {
      _error = null;
      _success = null;
    });
  }

  void _leave() {
    final router = StackRouterScope.of(context)?.controller;
    if (router != null && router.canPop()) {
      router.maybePop();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _pick(SetupOption? option) {
    if (option == null || option == _option) return;
    setState(() {
      _option = option;
      _error = null;
      _success = null;
      // The adapter carries the half-finished login's collected auth; it
      // belongs to the provider that started it.
      _pluginAdapter = null;
      if (option is! BuiltInOption || option.kind != LibraryKind.local) {
        _localDirectory = null;
      }
      // A half-finished interactive login belongs to the option that started
      // it.
      _qrPoll?.cancel();
      _qrPoll = null;
      _loginSteps = null;
      _qrCode = null;
      _qrState = null;
      _busy = false;
      _resetDeclaredFields();
      _syncOptionDefaults();
    });
  }

  /// Forgets the fields of the provider the user just left.
  void _resetDeclaredFields() {
    for (final controller in _declaredControllers.values) {
      controller.dispose();
    }
    _declaredControllers.clear();
  }

  /// The controller for one declared field, created on first use.
  TextEditingController _declaredController(ProviderAuthField field) =>
      _declaredControllers.putIfAbsent(field.key, TextEditingController.new);

  /// Seeds the option form with the picked provider's defaults.
  void _syncOptionDefaults() {
    final current = adapter;
    _optionValues
      ..clear()
      ..addAll(
        ProviderOption.defaultsOf(
          current is ConfigurableAdapter ? current.options : const [],
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final options = _options;
    if (!_seededDefault) {
      _seededDefault = true;
      _option =
          options
              .where(
                (option) =>
                    option is PluginOption &&
                    (option.provider.builtinKind ==
                            LibraryKind.youtubeMusic.name ||
                        option.provider.providerId == 'youtube-music'),
              )
              .firstOrNull ??
          options.first;
      _syncOptionDefaults();
    }
    final canLeave =
        (StackRouterScope.of(context)?.controller.canPop() ?? false) ||
        (Navigator.maybeOf(context)?.canPop() ?? false);

    return PopScope(
      canPop: canLeave && !_busy,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (canLeave && !_busy) _leave();
          },
        },
        child: FocusScope(
          child: Scaffold(
            // The one page pushed above the shell, so nothing above it has
            // spent the status bar's inset: without this the headline drew
            // under the clock on a phone.
            body: SafeArea(
              child: ContentFrame(
                maxWidth: kReadingMaxWidth,
                child: PageListView(
                  // The headline keeps the page's own gutter, as it does on
                  // every other page: the list itself is unpadded, and the
                  // form below is inset once. Padding the list too indented
                  // this title and its back button a further step past the
                  // form, which no other page does.
                  padding: const EdgeInsets.only(
                    top: SolSpace.md,
                    bottom: SolSpace.xxxl,
                  ),
                  children: [
                    // The page names itself and carries the only control that
                    // is not part of the form: the way back, disabled while a
                    // connection attempt is in flight.
                    PageHeadline(
                      title: 'setupTitle'.tr(),
                      leading: canLeave
                          ? Padding(
                              padding: const EdgeInsets.only(
                                right: SolSpace.sm,
                              ),
                              child: IconButton(
                                tooltip: 'commonBack'.tr(),
                                onPressed: _busy ? null : _leave,
                                icon: const Icon(Symbols.arrow_back_rounded),
                              ),
                            )
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.xl,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'setupSubtitle'.tr(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: SolSpace.xl),
                          Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _ProviderPicker(
                                  option: _option,
                                  options: options,
                                  enabled: !_busy,
                                  onChanged: _pick,
                                ),
                                const SizedBox(height: SolSpace.lg),
                                ..._formFields(),
                                if (adapter is ConfigurableAdapter) ...[
                                  const SizedBox(height: SolSpace.md),
                                  ProviderOptionsForm(
                                    options: (adapter as ConfigurableAdapter)
                                        .options,
                                    values: _optionValues,
                                    onChanged: (key, value) => setState(
                                      () => _optionValues[key] = value,
                                    ),
                                  ),
                                ],
                                if (_error != null) ...[
                                  const SizedBox(height: SolSpace.lg),
                                  _Banner(
                                    icon: Symbols.error_rounded,
                                    message: _error!,
                                    color: colorScheme.error,
                                  ),
                                ],
                                if (_success != null) ...[
                                  const SizedBox(height: SolSpace.lg),
                                  _Banner(
                                    icon: Symbols.check_circle_rounded,
                                    message: _success!,
                                    color: colorScheme.primary,
                                  ),
                                ],
                                const SizedBox(height: SolSpace.xl),
                                _actions(canLeave: canLeave),
                              ],
                            ),
                          ),
                          if (adapter.needsCredentials) ...[
                            const SizedBox(height: SolSpace.lg),
                            Text(
                              'setupSecurityNote'.tr(),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The address, and the credentials when the adapter takes them.
  ///
  /// Three shapes, one per capability the adapter declares: an interactive
  /// login (address plus its steps), a system account (a note, no fields), or
  /// address + username + password.
  List<Widget> _formFields() {
    if (_option case BuiltInOption(kind: LibraryKind.local)) {
      return _localFields();
    }
    final addressField = TextFormField(
      controller: _serverController,
      autofocus: true,
      keyboardType: TextInputType.url,
      textInputAction: _isInteractive
          ? TextInputAction.done
          : TextInputAction.next,
      onFieldSubmitted: _isInteractive ? (_) => _startInteractive() : null,
      decoration: InputDecoration(
        labelText: _declared?.authAddressLabel ?? 'setupServerAddress'.tr(),
        hintText: switch (_option) {
          BuiltInOption(:final kind) => kind.addressHint,
          PluginOption() =>
            _declared?.authAddressHint ?? 'libraryAddressPlugin'.tr(),
        },
        prefixIcon: const Icon(Symbols.dns_rounded),
      ),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) return 'setupServerAddressError'.tr();
        final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
        if (uri == null || uri.host.isEmpty) {
          return 'setupServerAddressInvalid'.tr();
        }
        return null;
      },
    );

    if (_isInteractive) {
      return [addressField, ...?_loginSteps?.map(_stepWidget)];
    }
    if (_declared case final declared?) {
      final note = declared.authNote;
      return [
        if (declared.authAddressKey != null) ...[
          TextFormField(
            controller: _serverController,
            autofocus: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: declared.authAddressLabel,
              hintText: declared.authAddressHint,
              prefixIcon: const Icon(Symbols.dns_rounded),
            ),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return 'setupServerAddressError'.tr();
              final uri = Uri.tryParse(
                text.contains('://') ? text : 'https://$text',
              );
              if (uri == null || uri.host.isEmpty) {
                return 'setupServerAddressInvalid'.tr();
              }
              return null;
            },
          ),
          const SizedBox(height: SolSpace.md),
        ],
        if (note.isNotEmpty)
          Text(
            note,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        for (final field in declared.authFields) ...[
          const SizedBox(height: SolSpace.md),
          TextFormField(
            controller: _declaredController(field),
            obscureText: field.secret,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) {
              if (declared.authType != ProviderAuthType.webView) _connect();
            },
            decoration: InputDecoration(
              labelText: field.displayLabel,
              hintText: field.displayHint,
              prefixIcon: Icon(
                field.secret ? Symbols.lock_rounded : Symbols.key_rounded,
              ),
            ),
            validator: (value) =>
                field.required && (value?.trim().isEmpty ?? true)
                ? 'setupAuthFieldRequired'.tr(args: [field.displayLabel])
                : null,
          ),
        ],
      ];
    }
    if (adapter case final OptionalCookieAdapter optionalCookie) {
      return [
        Text(
          optionalCookie.setupNote,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: SolSpace.md),
        TextFormField(
          controller: _passwordController,
          maxLines: 3,
          minLines: 1,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _connect(),
          decoration: InputDecoration(
            labelText: optionalCookie.cookieFieldLabel,
            hintText: optionalCookie.cookieFieldHint,
            prefixIcon: const Icon(Symbols.key_rounded),
          ),
        ),
      ];
    }
    if (!adapter.needsCredentials) {
      return [
        Text(
          switch (_option) {
            // A plugin that asks for nothing signs itself in: one line says
            // so instead of three empty fields.
            PluginOption() => 'setupPluginNote'.tr(),
            BuiltInOption() => 'setupAppleMusicNote'.tr(),
          },
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        if (adapter is AppleMusicAdapter && _needsCloudDeveloperToken) ...[
          const SizedBox(height: SolSpace.md),
          const _AppleMusicTokenCard(),
        ],
      ];
    }
    return [
      addressField,
      const SizedBox(height: SolSpace.md),
      TextFormField(
        controller: _usernameController,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'setupUsername'.tr(),
          prefixIcon: const Icon(Symbols.person_rounded),
        ),
        validator: (value) =>
            (value?.trim().isEmpty ?? true) ? 'setupUsernameError'.tr() : null,
      ),
      const SizedBox(height: SolSpace.md),
      TextFormField(
        controller: _passwordController,
        obscureText: true,
        onFieldSubmitted: (_) => _connect(),
        decoration: InputDecoration(
          labelText: 'setupPassword'.tr(),
          prefixIcon: const Icon(Symbols.lock_rounded),
        ),
        validator: (value) =>
            (value?.isEmpty ?? true) ? 'setupPasswordError'.tr() : null,
      ),
    ];
  }

  /// The folder choice a Local Files library asks for.
  ///
  /// There is nothing to sign in to. A platform that can pick a folder offers
  /// that, with app storage as the default; a platform that cannot (iOS and
  /// macOS in their sandbox) says where the library will live instead.
  List<Widget> _localFields() {
    final theme = Theme.of(context);
    final supported = supportsCustomLocalLibraryDirectory;
    final chosen = _localDirectory;
    return [
      Text(
        'setupLocalNote'.tr(),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
      if (supported) ...[
        const SizedBox(height: SolSpace.lg),
        Container(
          padding: const EdgeInsets.all(SolSpace.md),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(SolRadius.md),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                chosen == null
                    ? Symbols.smartphone_rounded
                    : Symbols.folder_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: SolSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      chosen == null
                          ? 'setupLocalAppStorage'.tr()
                          : 'setupLocalFolder'.tr(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      chosen ?? 'setupLocalAppStorageHint'.tr(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SolSpace.md),
        OutlinedButton.icon(
          onPressed: _busy ? null : _pickLocalDirectory,
          icon: const Icon(Symbols.folder_open_rounded, size: 18),
          label: Text(
            chosen == null
                ? 'setupLocalChooseFolder'.tr()
                : 'setupLocalChangeFolder'.tr(),
          ),
        ),
        if (chosen != null)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _localDirectory = null),
            child: Text('setupLocalUseAppStorage'.tr()),
          ),
      ] else
        Text(
          'setupLocalAppStorageNote'.tr(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
    ];
  }

  Future<void> _pickLocalDirectory() async {
    final path = await chooseLocalLibraryDirectory();
    if (path == null || !mounted) return;
    setState(() {
      _localDirectory = path;
      _error = null;
      _success = null;
    });
  }

  /// Creates the Local Files library the form describes and stores it.
  Future<void> _createLocalLibrary() async {
    final chosen = _localDirectory?.trim();
    if (chosen != null && chosen.isNotEmpty) {
      final normalized = p.normalize(chosen);
      final alreadyUsed = ref
          .read(sourceStoreProvider)
          .any(
            (config) =>
                config.kind == LibraryKind.local &&
                p.normalize(config.baseUrl) == normalized,
          );
      if (alreadyUsed) {
        setState(() {
          _error = 'setupLocalFolderInUse'.tr();
          _success = null;
        });
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final config = await createLocalLibraryConfig(
        sourceId: newSourceId(LibraryKind.local),
        directory: _localDirectory,
        root: ref.read(localLibraryPathProvider),
      );
      await _finish(config);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
      });
    }
  }

  /// Connect, and the two ways not to: try the address first, or leave.
  ///
  /// Cancel is here as well as Back in the header: the header is the window's
  /// habit, while an escape under the form, after the primary action, is the
  /// one a form user looks for.
  Widget _actions({required bool canLeave}) {
    final declared = _declared;
    final webView =
        declared?.authType == ProviderAuthType.webView &&
        (declared is! WebSignInAdapter ||
            (declared as WebSignInAdapter).supportsWebSignIn);
    // A provider whose only sign-in is its own web page has no typed form to
    // submit: the WebView is the primary action, not a fallback under Connect.
    final webOnly = webView && (declared?.authFields.isEmpty ?? false);
    final hasPrimary = _isInteractive ? _loginSteps == null : !webOnly;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPrimary)
          FilledButton(
            onPressed: _busy
                ? null
                : _isInteractive
                ? _startInteractive
                : _connect,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    _isInteractive
                        ? 'setupStartLogin'.tr()
                        : _option is BuiltInOption &&
                              (_option as BuiltInOption).kind ==
                                  LibraryKind.local
                        ? 'setupLocalCreate'.tr()
                        : 'setupConnect'.tr(),
                  ),
          ),
        if (webOnly) ...[
          FilledButton.icon(
            onPressed: _busy ? null : _connectDeclaredWeb,
            icon: const Icon(Symbols.login_rounded),
            label: Text('setupSignInWeb'.tr()),
          ),
        ] else if (webView) ...[
          const SizedBox(height: SolSpace.sm),
          OutlinedButton.icon(
            onPressed: _busy ? null : _connectDeclaredWeb,
            icon: const Icon(Symbols.login_rounded),
            label: Text('setupSignInWeb'.tr()),
          ),
        ],
        if (adapter is AppleMusicAdapter) ...[
          const SizedBox(height: SolSpace.sm),
          OutlinedButton(
            onPressed: _busy ? null : _connectAppleViaWeb,
            child: const Text('Sign in via Web (MusicKit JS)'),
          ),
        ],
        if (adapter is YoutubeMusicAdapter &&
            (adapter as YoutubeMusicAdapter).supportsWebSignIn) ...[
          const SizedBox(height: SolSpace.sm),
          OutlinedButton.icon(
            onPressed: _busy ? null : _connectYoutubeViaWeb,
            icon: const Icon(Symbols.login_rounded),
            label: Text('setupYoutubeMusicSignIn'.tr()),
          ),
        ],
        if (adapter.needsCredentials ||
            adapter is OptionalCookieAdapter ||
            (_declared?.authFields.isNotEmpty ?? false)) ...[
          const SizedBox(height: SolSpace.sm),
          TextButton(
            onPressed: _busy ? null : _test,
            child: Text('setupTestConnection'.tr()),
          ),
        ],
        if (canLeave) ...[
          const SizedBox(height: SolSpace.xs),
          TextButton(
            onPressed: _busy ? null : _leave,
            child: Text('commonCancel'.tr()),
          ),
        ],
      ],
    );
  }

  /// Starts the adapter's interactive login: mints the code its first step
  /// needs, then subscribes to that step's scan state. Nothing here knows
  /// which service is being signed in to.
  Future<void> _startInteractive() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final interactive = adapter as InteractiveLoginAdapter;
    final steps = interactive.loginSteps(_serverController.text.trim());
    setState(() {
      _loginSteps = steps;
      _error = null;
      _busy = true;
      _qrCode = null;
      _qrState = null;
    });
    final qr = steps.whereType<QrLoginStep>().firstOrNull;
    if (qr == null) return;
    try {
      final code = await qr.prepare();
      if (!mounted) return;
      // The mint is done; from here the user is scanning, so the Cancel
      // button has to be live again.
      setState(() {
        _qrCode = code;
        _busy = false;
      });
      _qrPoll = qr.poll().listen(
        (state) {
          if (!mounted) return;
          setState(() => _qrState = state);
          if (state == 803) _connectInteractive();
        },
        onError: (Object error) {
          if (!mounted) return;
          // Back to a startable state: an expired code needs a new key, so
          // the button must read "show code" again rather than leaving a
          // dead QR on screen.
          setState(() {
            _error = describeServerError(error);
            _busy = false;
            _loginSteps = null;
            _qrCode = null;
            _qrState = null;
          });
        },
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
        _loginSteps = null;
        _qrCode = null;
        _qrState = null;
      });
    }
  }

  /// Renders one login step: the code while it is being scanned, or a
  /// spinner while it is being minted.
  Widget _stepWidget(LoginStep step) {
    final theme = Theme.of(context);
    return switch (step) {
      QrLoginStep() => Column(
        children: [
          const SizedBox(height: SolSpace.lg),
          // A still, light mat whatever the theme: cameras do not read an
          // inverted code, so the QR keeps a white field of its own.
          Container(
            padding: const EdgeInsets.all(SolSpace.md),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(SolRadius.md),
            ),
            child: SizedBox(
              width: 200,
              height: 200,
              child: switch (_qrCode) {
                final String code when code.startsWith('data:') => Image.memory(
                  base64Decode(code.split(',').last),
                ),
                final String code => CachedNetworkImage(
                  url: code,
                  size: 200,
                  fit: BoxFit.contain,
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
          ),
          const SizedBox(height: SolSpace.md),
          Text(
            _qrState == 802 ? 'setupQrScanned'.tr() : step.prompt,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
      BusyLoginStep() => Padding(
        padding: const EdgeInsets.only(top: SolSpace.lg),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: SolSpace.md),
            Expanded(child: Text(step.prompt)),
          ],
        ),
      ),
    };
  }

  /// Completes the interactive login and stores the config.
  Future<void> _connectInteractive() async {
    await _qrPoll?.cancel();
    setState(() => _busy = true);
    try {
      final interactive = adapter as InteractiveLoginAdapter;
      final config = await interactive.completeLogin(
        _serverController.text.trim(),
        _loginSteps ?? const [],
      );
      await _finish(config);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
      });
    }
  }

  /// Stores a connected library, says so, and returns to the page that asked
  /// for it.
  ///
  /// The page closes rather than staying open on a filled-in form: a second
  /// "Connect" would add the same library twice. The confirmation is a
  /// snackbar on the shell, because this page is on its way out — the banner
  /// it replaces was gone before anyone could read it.
  Future<void> _finish(SourceConfig config) async {
    await ref.read(sourceStoreProvider.notifier).add(config);
    if (!mounted) return;
    TextInput.finishAutofillContext();
    // The messenger is the app's, not this route's, so the line outlives the
    // page being left and lands on the page the user is returned to.
    final messenger = ScaffoldMessenger.maybeOf(context);
    // `PopScope` refuses to leave while a connect is in flight, and the route
    // reads that flag from the last build: the spinner is stopped and a frame
    // given to it before the page asks to leave, or the pop is swallowed and
    // the filled-in form just sits there.
    setState(() => _busy = false);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _leave();
    // Said after the pop is requested: the success banner this replaces was
    // drawn on a page that had already been asked to leave, so a connect that
    // worked looked exactly like one that did nothing.
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          config.kind == LibraryKind.local
              ? 'setupLocalCreated'.tr(
                  args: [
                    config.displayName.trim().isEmpty
                        ? LibraryKind.local.label
                        : config.displayName,
                  ],
                )
              : 'setupConnected'.tr(args: [config.displayName]),
        ),
      ),
    );
  }

  /// Non-Apple platforms have no system MusicKit token: Pulsar mints one for a
  /// signed-in Solar Network account, unless a build baked one in.
  bool get _needsCloudDeveloperToken =>
      AppleMusicAdapter.needsCloudDeveloperToken &&
      kAppleMusicDeveloperToken.isEmpty;

  Future<void> _connectAppleViaWeb() async {
    final appleAdapter = adapter;
    if (appleAdapter is! AppleMusicAdapter) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
      // This button always performs the web sign-in, so the stored playback
      // must be the web player; a native token cannot drive it.
      _optionValues['playback'] = 'web';
    });
    try {
      final config = await appleAdapter.connectViaWebJs();
      final withOptions = config.copyWith(
        options: {
          ...ProviderOption.defaultsOf(appleAdapter.options),
          ..._optionValues,
        },
      );
      if (!mounted) return;
      await _finish(withOptions);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
      });
    }
  }

  /// Runs a plugin's declared WebView login and stores the cookie it returns.
  Future<void> _connectDeclaredWeb() async {
    final declared = _declared;
    if (declared == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final config = await declared.connectWithWebView(
        baseUrl: _serverController.text.trim(),
      );
      if (!mounted) return;
      if (config == null) {
        // The user closed the sheet: leave the form as it was.
        setState(() => _busy = false);
        return;
      }
      final current = adapter;
      final withOptions = current is ConfigurableAdapter
          ? config.copyWith(
              options: {
                ...ProviderOption.defaultsOf(current.options),
                ..._optionValues,
              },
            )
          : config;
      await _finish(withOptions);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
      });
    }
  }

  Future<void> _connectYoutubeViaWeb() async {
    final ytAdapter = adapter;
    if (ytAdapter is! YoutubeMusicAdapter) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final config = await ytAdapter.connectViaWebView(
        baseUrl: _serverController.text.trim(),
      );
      if (!mounted) return;
      if (config == null) {
        setState(() => _busy = false);
        return;
      }
      await _finish(config);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeServerError(error);
        _busy = false;
      });
    }
  }

  /// Runs the adapter's connect flow, or returns null when the form is
  /// invalid or the server rejected the credentials (in which case the error
  /// banner is already set).
  Future<SourceConfig?> _connectConfig() async {
    // A kind that signs in through the system has no fields to validate:
    // validating them would fail on the empty address the form never asked for.
    if (adapter.needsCredentials &&
        !(_formKey.currentState?.validate() ?? false)) {
      return null;
    }
    final current = adapter;
    // A declared form owns its own keys: a plugin's token lives under `token`,
    // a cookie under `cookie`, and a credentials login under the two names it
    // declared. Nothing is guessed from the three legacy fields.
    if (current is DeclaredSignInAdapter) {
      final values = {
        for (final field in current.authFields)
          field.key: _declaredController(field).text.trim(),
      };
      final config = await current.connectWithFields(
        baseUrl: _serverController.text.trim(),
        values: values,
      );
      final configurable = current is ConfigurableAdapter
          ? current as ConfigurableAdapter
          : null;
      if (configurable != null) {
        return config.copyWith(
          options: {
            ...ProviderOption.defaultsOf(configurable.options),
            ..._optionValues,
          },
        );
      }
      return config;
    }
    // A web-playback Apple Music connection needs the web sign-in: the native
    // SDK's user token is not a web media-user-token.
    if (current is AppleMusicAdapter && _optionValues['playback'] == 'web') {
      final config = await current.connectViaWebJs();
      return config.copyWith(
        options: {
          ...ProviderOption.defaultsOf(current.options),
          ..._optionValues,
        },
      );
    }
    final config = await current.connect(
      baseUrl: _serverController.text.trim(),
      username: _usernameController.text.trim(),
      password: _passwordController.text,
    );
    if (current is ConfigurableAdapter) {
      return config.copyWith(
        options: {
          ...ProviderOption.defaultsOf(current.options),
          ..._optionValues,
        },
      );
    }
    return config;
  }

  Future<void> _test() async {
    if (!_validateForm()) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final config = await _connectConfig();
      if (config == null || !mounted) return;
      setState(() => _success = 'setupTestSuccess'.tr());
    } catch (error) {
      // Not only [LibraryException]: a timeout, a socket error or a bad
      // response would otherwise end the test with the spinner stopping and
      // nothing said, which reads as a button that does not work.
      if (!mounted) return;
      setState(() => _error = describeServerError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Validates only the inputs this sign-in shape actually shows.
  bool _validateForm() {
    final declared = _declared;
    if (declared != null) return _formKey.currentState?.validate() ?? true;
    return !adapter.needsCredentials ||
        (_formKey.currentState?.validate() ?? false);
  }

  Future<void> _connect() async {
    if (_option case BuiltInOption(kind: LibraryKind.local)) {
      await _createLocalLibrary();
      return;
    }
    if (!_validateForm()) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final config = await _connectConfig();
      if (config == null) return;
      await _finish(config);
    } catch (error) {
      // Same reason as [_test]: an unlisted failure must say something
      // rather than leave the form looking idle after a tap.
      if (!mounted) return;
      setState(() => _error = describeServerError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// The Apple Music token comes from the platform on Apple devices, but on
/// Android, Web, Windows and Linux it is minted by Pulsar for a Solar Network
/// account. This is where that sign-in belongs: the user is already choosing
/// Apple Music, and the next tap would otherwise fail with a token error.
class _AppleMusicTokenCard extends ConsumerWidget {
  const _AppleMusicTokenCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = ref.watch(pulsarSessionProvider).value;
    final signedIn = session != null;

    return Container(
      padding: const EdgeInsets.all(SolSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SolRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                signedIn
                    ? Symbols.check_circle_rounded
                    : Symbols.wb_sunny_rounded,
                size: 20,
                color: scheme.primary,
              ),
              const SizedBox(width: SolSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (signedIn
                              ? 'setupAppleMusicSolarConnected'
                              : 'setupAppleMusicSolarTitle')
                          .tr(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!signedIn) ...[
                      const SizedBox(height: SolSpace.xs),
                      Text(
                        'setupAppleMusicSolarBody'.tr(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (!signedIn) ...[
            const SizedBox(height: SolSpace.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () => SolarpassLoginDialog.show(context),
                icon: const Icon(Symbols.login_rounded, size: 18),
                label: Text('setupAppleMusicSolarSignIn'.tr()),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The provider menu: one labelled control, named after the services a person
/// recognises rather than after the protocol behind them.
class _ProviderPicker extends StatelessWidget {
  final SetupOption option;
  final List<SetupOption> options;
  final bool enabled;
  final ValueChanged<SetupOption?> onChanged;

  const _ProviderPicker({
    required this.option,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DropdownButtonFormField<SetupOption>(
      // The form field owns the value once it has been built; `initialValue`
      // is what a rebuild passes back, and a new pick is reported through
      // [onChanged] to the screen's own state.
      initialValue: option,
      isExpanded: true,
      enabled: enabled,
      itemHeight: 56,
      borderRadius: SolRadius.menuRadius,
      menuMaxHeight: 320,
      icon: const Icon(Symbols.unfold_more_rounded),
      decoration: InputDecoration(labelText: 'setupProvider'.tr()),
      style: theme.textTheme.titleSmall?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      items: [
        for (final option in options)
          DropdownMenuItem(
            value: option,
            child: Row(
              children: [
                LibraryIcon(
                  asset: option.iconAsset,
                  svg: option.iconSvg,
                  fallback: option.icon,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: SolSpace.md),
                Expanded(
                  child: Text(
                    option.label,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      onChanged: enabled ? onChanged : null,
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final String message;
  final Color color;

  const _Banner({
    required this.icon,
    required this.message,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SolSpace.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: SolRadius.controlRadius,
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: SolSpace.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
