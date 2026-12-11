import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/local_import.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/plugins/plugin_adapter.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/library/provider_options.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/store.dart';
import 'package:groovy_box/library/sync_identity.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/library_icon.dart';
import 'package:groovy_box/widgets/library_sign_in_dialog.dart';
import 'package:groovy_box/widgets/provider_options.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// One connected library, with everything that configures it.
///
/// Settings used to carry one icon per action on the row itself. That worked
/// for a card with two settings and stopped working as providers grew
/// sign-in shapes, per-connection options and downloads: the row had no room
/// to say what any of them did. The row is now the way in, and this page is
/// the library's own.
@RoutePage()
class MediaLibraryScreen extends ConsumerStatefulWidget {
  const MediaLibraryScreen({super.key, required this.sourceId});

  final String sourceId;

  @override
  ConsumerState<MediaLibraryScreen> createState() => _MediaLibraryScreenState();
}

class _MediaLibraryScreenState extends ConsumerState<MediaLibraryScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _cookieController = TextEditingController();
  final _addressController = TextEditingController();
  final Map<String, TextEditingController> _declaredControllers = {};

  /// The provider settings being edited, seeded from the stored ones.
  final _optionValues = <String, String>{};

  /// The source whose values are already in the controllers. A rebuild caused
  /// by a failed read must not overwrite what the user is typing.
  String? _loadedId;

  bool _busy = false;
  String? _error;
  String? _success;

  /// The download read in progress, for the manage row's status line.
  bool _downloading = false;
  int _queued = 0;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _cookieController.dispose();
    _addressController.dispose();
    for (final controller in _declaredControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Seeds the editable fields from the stored connection, once.
  void _syncFrom(LibrarySource source, LibraryAdapter? adapter) {
    if (_loadedId == source.id) return;
    _loadedId = source.id;
    _usernameController.text = source.config.auth['username'] ?? '';
    _passwordController.clear();
    _cookieController.text = source.config.auth['cookie'] ?? '';
    final addressKey = adapter is DeclaredSignInAdapter
        ? adapter.authAddressKey
        : null;
    _addressController.text = addressKey == null
        ? ''
        : source.config.auth[addressKey] ?? '';
    for (final controller in _declaredControllers.values) {
      controller.dispose();
    }
    _declaredControllers.clear();
    _optionValues
      ..clear()
      ..addAll({
        ...ProviderOption.defaultsOf(source.optionDefinitions),
        ...source.config.options,
      });
  }

  TextEditingController _declaredController(ProviderAuthField field) =>
      _declaredControllers.putIfAbsent(
        field.key,
        () => TextEditingController(text: ''),
      );

  /// The adapter that made this connection, when this build still has it.
  LibraryAdapter? _adapterFor(LibrarySource source) {
    if (source.kind != LibraryKind.plugin) {
      return libraryAdapters[source.kind];
    }
    final provider = pluginProviderForConfig(source.config);
    return provider == null
        ? null
        : PluginAdapter(provider, host: PluginHost.instance);
  }

  @override
  Widget build(BuildContext context) {
    final source = ref.watch(librarySourceByIdProvider)[widget.sourceId];
    if (source == null) {
      return Scaffold(
        body: SafeArea(
          child: ContentFrame(
            maxWidth: kReadingMaxWidth,
            child: PageListView(
              padding: const EdgeInsets.only(top: SolSpace.md),
              children: [
                PageHeadline(
                  title: 'mediaLibraryTitle'.tr(),
                  leading: _BackButton(
                    onPressed: () => context.router.maybePop(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(SolSpace.xl),
                  child: Text('mediaLibraryMissing'.tr()),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final adapter = _adapterFor(source);
    _syncFrom(source, adapter);
    final failure = ref.watch(sourceFailuresProvider)[source.id];
    final digest = [
      for (final digest
          in ref.watch(libraryDigestsProvider).value ?? const <LibraryDigest>[])
        if (digest.sourceId == source.id) digest,
    ].firstOrNull;

    return Scaffold(
      body: SafeArea(
        child: ContentFrame(
          maxWidth: kReadingMaxWidth,
          child: PageListView(
            padding: const EdgeInsets.only(top: SolSpace.md),
            children: [
              PageHeadline(
                title: source.displayName,
                leading: _BackButton(
                  onPressed: () => context.router.maybePop(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
                child: _Hero(source: source, failure: failure, digest: digest),
              ),
              SectionLabel('mediaLibraryConnection'.tr()),
              _card(
                children: [
                  _InfoRow(
                    icon: Symbols.dns_rounded,
                    label: 'mediaLibraryProvider'.tr(),
                    value: adapter is PluginAdapter
                        ? adapter.provider.name
                        : source.kind.label,
                  ),
                  if (source.addressLabel.isNotEmpty)
                    _InfoRow(
                      icon: source.kind == LibraryKind.local
                          ? Symbols.folder_rounded
                          : Symbols.link_rounded,
                      label: source.kind == LibraryKind.local
                          ? 'mediaLibraryFolder'.tr()
                          : 'mediaLibraryAddress'.tr(),
                      value: source.addressLabel,
                    ),
                  _InfoRow(
                    icon: failure == null
                        ? Symbols.check_circle_rounded
                        : Symbols.error_rounded,
                    label: 'mediaLibraryStatus'.tr(),
                    value: failure ?? 'mediaLibraryConnected'.tr(),
                    tone: failure == null
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.error,
                  ),
                  if (digest != null && digest.libraryTracks != null)
                    _InfoRow(
                      icon: Symbols.library_music_rounded,
                      label: 'libraryAccountLabel'.tr(),
                      value: 'libraryDigestTracks'.tr(
                        args: ['${digest.libraryTracks}'],
                      ),
                    ),
                ],
              ),
              ..._signInSection(source, adapter),
              if (source.kind == LibraryKind.local) ...[
                SectionLabel('mediaLibraryLocal'.tr()),
                _card(
                  children: [
                    ListTile(
                      contentPadding: _rowPadding,
                      leading: const Icon(Symbols.library_add_rounded),
                      title: Text('localLibraryAddSongs'.tr()),
                      subtitle: Text('localLibraryAddSongsSubtitle'.tr()),
                      trailing: const Icon(Symbols.chevron_right_rounded),
                      onTap: _busy
                          ? null
                          : () => importMusicFilesInto(context, ref, source.id),
                    ),
                  ],
                ),
              ],
              if (source.optionDefinitions.isNotEmpty) ...[
                SectionLabel('mediaLibrarySettings'.tr()),
                _card(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.lg,
                      ),
                      child: ProviderOptionsForm(
                        options: source.optionDefinitions,
                        values: _optionValues,
                        enabled: !_busy,
                        onChanged: (key, value) =>
                            setState(() => _optionValues[key] = value),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        SolSpace.lg,
                        SolSpace.md,
                        SolSpace.lg,
                        0,
                      ),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          onPressed: _busy ? null : () => _saveOptions(source),
                          child: Text('mediaLibrarySaveSettings'.tr()),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              SectionLabel('mediaLibraryManage'.tr()),
              _card(
                children: [
                  ListTile(
                    contentPadding: _rowPadding,
                    leading: const Icon(Symbols.edit_rounded),
                    title: Text('settingsRenameLibrary'.tr()),
                    subtitle: Text(source.displayName),
                    onTap: _busy ? null : () => _rename(source),
                  ),
                  if (source is WholeLibrarySource)
                    ListTile(
                      contentPadding: _rowPadding,
                      leading: const Icon(Symbols.download_rounded),
                      title: Text('settingsLibraryDownload'.tr()),
                      subtitle: Text(
                        _downloading
                            ? 'settingsLibraryDownloadReading'.tr(
                                args: ['$_queued'],
                              )
                            : 'mediaLibraryDownloadSubtitle'.tr(),
                      ),
                      trailing: _downloading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                      onTap: _busy || _downloading
                          ? null
                          : () => _download(source),
                    ),
                  ListTile(
                    contentPadding: _rowPadding,
                    leading: Icon(
                      Symbols.delete_outline_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      'settingsRemoveLibrary'.tr(),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    onTap: _busy ? null : () => _remove(source),
                  ),
                ],
              ),
              if (_error != null || _success != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SolSpace.xl,
                    SolSpace.lg,
                    SolSpace.xl,
                    0,
                  ),
                  child: _Banner(
                    message: _error ?? _success!,
                    error: _error != null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card({required List<Widget> children}) => IslandCard(
    margin: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
    padding: const EdgeInsets.symmetric(vertical: SolSpace.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  /// The sign-in block this connection supports, if any.
  List<Widget> _signInSection(LibrarySource source, LibraryAdapter? adapter) {
    if (adapter == null) return const [];
    if (adapter is DeclaredSignInAdapter) {
      return _declaredSignIn(source, adapter);
    }
    if (adapter is InteractiveLoginAdapter && adapter.usesInteractiveLogin) {
      return [
        SectionLabel('mediaLibrarySignIn'.tr()),
        _card(
          children: [
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.qr_code_scanner_rounded),
              title: Text('mediaLibrarySignInAgain'.tr()),
              subtitle: Text('mediaLibrarySignInExpired'.tr()),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: _busy ? null : () => _reauthInteractive(source, adapter),
            ),
          ],
        ),
      ];
    }
    if (adapter is WebSignInAdapter && adapter.supportsWebSignIn) {
      final cookie = adapter is OptionalCookieAdapter
          ? adapter as OptionalCookieAdapter
          : null;
      return [
        SectionLabel('mediaLibrarySignIn'.tr()),
        _card(
          children: [
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.login_rounded),
              title: Text('mediaLibrarySignInWeb'.tr()),
              subtitle: Text('mediaLibrarySignInWebSubtitle'.tr()),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: _busy ? null : () => _reauthWebAdapter(source, adapter),
            ),
            if (cookie != null)
              _cookieField(cookie, onSave: () => _reauthCookie(source, cookie)),
          ],
        ),
      ];
    }
    if (adapter is OptionalCookieAdapter) {
      return [
        SectionLabel('mediaLibrarySignIn'.tr()),
        _card(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.lg),
              child: Text(
                adapter.setupNote,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
            _cookieField(adapter, onSave: () => _reauthCookie(source, adapter)),
          ],
        ),
      ];
    }
    if (adapter.needsCredentials) {
      return [
        SectionLabel('mediaLibrarySignIn'.tr()),
        _card(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.lg),
              child: Column(
                children: [
                  TextField(
                    controller: _usernameController,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: 'setupUsername'.tr(),
                      prefixIcon: const Icon(Symbols.person_rounded),
                    ),
                  ),
                  const SizedBox(height: SolSpace.md),
                  TextField(
                    controller: _passwordController,
                    enabled: !_busy,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'setupPassword'.tr(),
                      prefixIcon: const Icon(Symbols.lock_rounded),
                    ),
                  ),
                  const SizedBox(height: SolSpace.md),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: _busy
                          ? null
                          : () => _reauthCredentials(source, adapter),
                      child: Text('mediaLibrarySignInSave'.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ];
    }
    return const [];
  }

  /// Sign-in for a plugin provider whose manifest declared one.
  List<Widget> _declaredSignIn(
    LibrarySource source,
    DeclaredSignInAdapter adapter,
  ) {
    if (adapter.authType == ProviderAuthType.none) return const [];
    final fields = adapter.authFields;
    final webView =
        adapter.authType == ProviderAuthType.webView &&
        (adapter is! WebSignInAdapter ||
            (adapter as WebSignInAdapter).supportsWebSignIn);
    final qr = adapter.authType == ProviderAuthType.qr;
    final interactive = adapter is InteractiveLoginAdapter
        ? adapter as InteractiveLoginAdapter
        : null;
    final note = adapter.authNote;
    return [
      SectionLabel('mediaLibrarySignIn'.tr()),
      _card(
        children: [
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.lg,
                SolSpace.sm,
                SolSpace.lg,
                SolSpace.sm,
              ),
              child: Text(
                note,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
          if (adapter.authAddressKey != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.lg,
                SolSpace.sm,
                SolSpace.lg,
                0,
              ),
              child: TextField(
                controller: _addressController,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: adapter.authAddressLabel,
                  hintText: adapter.authAddressHint,
                  prefixIcon: const Icon(Symbols.dns_rounded),
                ),
              ),
            ),
          if (webView)
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.login_rounded),
              title: Text('mediaLibrarySignInWeb'.tr()),
              subtitle: Text('mediaLibrarySignInWebSubtitle'.tr()),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: _busy ? null : () => _reauthDeclaredWeb(source, adapter),
            )
          else if (qr)
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.qr_code_scanner_rounded),
              title: Text('mediaLibrarySignInAgain'.tr()),
              subtitle: Text('mediaLibrarySignInExpired'.tr()),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: _busy || interactive == null
                  ? null
                  : () => _reauthInteractive(
                      source,
                      interactive,
                      baseUrl: _reauthBaseUrl(source, adapter),
                    ),
            ),
          if (!qr && fields.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.lg,
                SolSpace.sm,
                SolSpace.lg,
                0,
              ),
              child: Column(
                children: [
                  for (var index = 0; index < fields.length; index++) ...[
                    if (index > 0) const SizedBox(height: SolSpace.md),
                    TextField(
                      controller: _declaredController(fields[index]),
                      enabled: !_busy,
                      obscureText: fields[index].secret,
                      decoration: InputDecoration(
                        labelText: fields[index].displayLabel,
                        hintText: fields[index].displayHint,
                        prefixIcon: Icon(
                          fields[index].secret
                              ? Symbols.lock_rounded
                              : Symbols.key_rounded,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: SolSpace.md),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: _busy
                          ? null
                          : () => _reauthDeclaredFields(source, adapter),
                      child: Text('mediaLibrarySignInSave'.tr()),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  Widget _cookieField(
    OptionalCookieAdapter adapter, {
    required Future<void> Function() onSave,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.lg,
        SolSpace.sm,
        SolSpace.lg,
        0,
      ),
      child: Column(
        children: [
          TextField(
            controller: _cookieController,
            enabled: !_busy,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: adapter.cookieFieldLabel,
              hintText: adapter.cookieFieldHint,
              prefixIcon: const Icon(Symbols.key_rounded),
            ),
          ),
          const SizedBox(height: SolSpace.md),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: _busy ? null : onSave,
              child: Text('mediaLibrarySignInSave'.tr()),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveOptions(LibrarySource source) async {
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      await ref
          .read(sourceStoreProvider.notifier)
          .updateOptions(source.id, Map.of(_optionValues));
      if (!mounted) return;
      setState(() => _success = 'mediaLibrarySettingsSaved'.tr());
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeServerError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(LibrarySource source) async {
    var typed = source.displayName;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('settingsRenameLibraryTitle'.tr()),
        content: TextFormField(
          initialValue: source.displayName,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'settingsRenameLibraryLabel'.tr(),
            hintText: source.addressLabel.isEmpty ? null : source.addressLabel,
          ),
          onChanged: (value) => typed = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('commonCancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(typed),
            child: Text('commonSave'.tr()),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(sourceStoreProvider.notifier).rename(source.id, name);
  }

  Future<void> _reauthInteractive(
    LibrarySource source,
    InteractiveLoginAdapter adapter, {
    String? baseUrl,
  }) async {
    final config = await LibrarySignInDialog.show(
      context,
      adapter: adapter,
      baseUrl: baseUrl ?? source.config.baseUrl,
      title: 'mediaLibrarySignInAgain'.tr(),
    );
    if (config == null) return;
    await _applyAuth(source, config.auth);
  }

  /// Where a declared provider's sign-in should talk to: its typed address
  /// when it declared one, otherwise the config's own base address.
  String _reauthBaseUrl(LibrarySource source, DeclaredSignInAdapter adapter) {
    final key = adapter.authAddressKey;
    if (key == null) return source.config.baseUrl;
    final typed = _addressController.text.trim();
    return typed.isNotEmpty ? typed : (source.config.auth[key] ?? '');
  }

  Future<void> _reauthDeclaredWeb(
    LibrarySource source,
    DeclaredSignInAdapter adapter,
  ) async {
    await _runReauth(() async {
      final config = await adapter.connectWithWebView(
        baseUrl: _reauthBaseUrl(source, adapter),
      );
      return config?.auth;
    });
  }

  Future<void> _reauthDeclaredFields(
    LibrarySource source,
    DeclaredSignInAdapter adapter,
  ) async {
    await _runReauth(() async {
      final values = {
        for (final field in adapter.authFields)
          field.key: _declaredController(field).text.trim(),
      };
      final config = await adapter.connectWithFields(
        baseUrl: _reauthBaseUrl(source, adapter),
        values: values,
      );
      return config.auth;
    });
  }

  Future<void> _reauthWebAdapter(
    LibrarySource source,
    WebSignInAdapter adapter,
  ) async {
    await _runReauth(() async {
      final config = await adapter.connectViaWebView(
        baseUrl: source.config.baseUrl,
      );
      return config?.auth;
    });
  }

  Future<void> _reauthCookie(
    LibrarySource source,
    OptionalCookieAdapter adapter,
  ) async {
    await _runReauth(() async {
      final config = await adapter.connect(
        baseUrl: source.config.baseUrl,
        username: '',
        password: _cookieController.text.trim(),
      );
      return config.auth;
    });
  }

  Future<void> _reauthCredentials(
    LibrarySource source,
    LibraryAdapter adapter,
  ) async {
    await _runReauth(() async {
      final config = await adapter.connect(
        baseUrl: source.config.baseUrl,
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
      return config.auth;
    });
  }

  /// Runs one sign-in, reports it, and stores the session under the same id.
  Future<void> _runReauth(
    Future<Map<String, String>?> Function() signIn,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final auth = await signIn();
      if (!mounted) return;
      if (auth == null || auth.isEmpty) {
        // Cancelled, not failed: say nothing and leave the old session alone.
        setState(() => _busy = false);
        return;
      }
      await _applyAuthFromMap(auth);
      if (!mounted) return;
      setState(() => _success = 'mediaLibrarySignInUpdated'.tr());
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeServerError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyAuth(LibrarySource source, Map<String, String> auth) =>
      _applyAuthFromMap(auth);

  Future<void> _applyAuthFromMap(Map<String, String> auth) async {
    await ref
        .read(sourceStoreProvider.notifier)
        .updateAuth(widget.sourceId, auth);
    ref.invalidate(libraryDigestsProvider);
  }

  Future<void> _download(LibrarySource source) async {
    final whole = source as WholeLibrarySource;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!ref.read(networkStatusProvider)) {
      messenger?.showSnackBar(SnackBar(content: Text('downloadsOffline'.tr())));
      return;
    }
    final agreed = await _confirm(
      title: 'settingsLibraryDownloadTitle'.tr(args: [source.displayName]),
      message: 'settingsLibraryDownloadMessage'.tr(),
      confirmLabel: 'settingsLibraryDownloadStart'.tr(),
    );
    if (!agreed || !mounted) return;

    setState(() {
      _downloading = true;
      _queued = 0;
    });
    try {
      var queued = 0;
      await for (final batch in whole.allSongBatches()) {
        queued += await ref
            .read(downloadsControllerProvider.notifier)
            .enqueue(batch);
        if (!mounted) return;
        setState(() => _queued = queued);
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            queued == 0
                ? 'downloadsNothingNew'.tr()
                : 'settingsLibraryDownloadQueued'.plural(
                    queued,
                    args: [source.displayName],
                  ),
          ),
        ),
      );
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _queued = 0;
        });
      }
    }
  }

  Future<void> _remove(LibrarySource source) async {
    final isLocal = source.kind == LibraryKind.local;
    final confirmed = await _confirm(
      title: isLocal
          ? 'localLibraryRemoveTitle'.tr()
          : 'settingsRemoveLibraryTitle'.tr(),
      message: isLocal
          ? 'localLibraryRemoveMessage'.tr(args: [source.displayName])
          : 'settingsRemoveLibraryMessage'.tr(),
      confirmLabel: 'commonRemove'.tr(),
    );
    if (!confirmed) return;
    // Resolve the link identity before the config is gone: a plugin provider's
    // streaming key is declared by its manifest, not encoded in the id.
    final syncId = syncIdOfConfig(source.config);
    await ref.read(sourceStoreProvider.notifier).remove(source.id);
    final maintenance = ref.read(lyricsMaintenanceProvider.notifier);
    if (isLocal) {
      await maintenance.forgetLocalLibrary(source.id);
    } else {
      await maintenance.forgetSource(source.id, syncId: syncId);
    }
    if (!mounted) return;
    context.router.maybePop();
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('commonCancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

const _rowPadding = EdgeInsets.symmetric(horizontal: SolSpace.lg);

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: SolSpace.sm),
      child: IconButton(
        tooltip: 'commonBack'.tr(),
        onPressed: onPressed,
        icon: const Icon(Symbols.arrow_back_rounded),
      ),
    );
  }
}

/// The library's identity: its mark, its name, and whether it answers.
class _Hero extends StatelessWidget {
  const _Hero({required this.source, this.failure, this.digest});

  final LibrarySource source;
  final String? failure;
  final LibraryDigest? digest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return IslandCard(
      padding: const EdgeInsets.all(SolSpace.lg),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(SolRadius.lg),
            ),
            padding: const EdgeInsets.all(SolSpace.md),
            child: LibraryIcon(
              asset: source.iconAsset,
              svg: source.iconSvg,
              fallback: source.kind.mark ?? Symbols.cloud_rounded,
              size: 36,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: SolSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: SolSpace.xs),
                Text(
                  source.identityLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (failure != null) ...[
                  const SizedBox(height: SolSpace.xs),
                  Text(
                    failure!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.tone,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: _rowPadding,
      leading: Icon(icon, color: tone),
      title: Text(label),
      subtitle: Text(value),
      dense: true,
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = error ? scheme.error : scheme.primary;
    return Container(
      padding: const EdgeInsets.all(SolSpace.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: SolRadius.controlRadius,
      ),
      child: Row(
        children: [
          Icon(
            error ? Symbols.error_rounded : Symbols.check_circle_rounded,
            size: 18,
            color: color,
          ),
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
