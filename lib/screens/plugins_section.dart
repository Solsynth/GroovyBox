import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:island_plugin_foundation/island_plugin_foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/plugins/marketplace.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/screens/plugin_marketplace_sheet.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/library_icon.dart';

/// Settings → Plugins: what is installed, and the actions that change it.
///
/// A plugin is a folder with a `manifest.json` and a `main.js`, installed by
/// copying it into the app's own plugins directory. The app ships none: the
/// resolvers a user wants are theirs to install, from a folder they already
/// have, from a ZIP package they already have, or from the marketplace, which
/// downloads a package and hands it to the same installer. Every route ends in
/// one registry, so the rows below are the whole truth either way.
///
/// The folder route is desktop-only: a mobile picker returns a URI rather than
/// a path the copy can use, so phones install from a ZIP instead.
class PluginsSection extends ConsumerStatefulWidget {
  const PluginsSection({super.key});

  @override
  ConsumerState<PluginsSection> createState() => _PluginsSectionState();
}

class _PluginsSectionState extends ConsumerState<PluginsSection> {
  /// Held while an install, reload or uninstall runs: two of them at once
  /// would race over the same plugins directory.
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    // A platform whose build cannot execute plugin JS says so once, instead of
    // offering an install that could never run.
    if (!pluginRuntimeSupported) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel('settingsSectionPlugins'.tr()),
          IslandCard(
            margin: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: SolSpace.lg,
              ),
              leading: const Icon(Symbols.extension_off_rounded),
              title: Text('settingsSectionPlugins'.tr()),
              subtitle: Text('settingsPluginsUnsupported'.tr()),
              isThreeLine: true,
            ),
          ),
        ],
      );
    }

    final host = PluginHost.instance;
    // The registry is process-wide and changes under this card when a plugin
    // is installed from any route, including the marketplace sheet. Watching
    // the provider bridge makes the rows the live registry instead of the
    // snapshot taken when Settings was first opened.
    ref.watch(pluginProvidersProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plugins = host?.installed ?? const <PluginInstance>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel('settingsSectionPlugins'.tr()),
        IslandCard(
          margin: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plugins.isEmpty)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: SolSpace.lg,
                  ),
                  leading: Icon(
                    Symbols.extension_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  title: Text('settingsSectionPlugins'.tr()),
                  subtitle: Text('settingsPluginsEmpty'.tr()),
                  isThreeLine: true,
                ),
              for (final plugin in plugins)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: SolSpace.lg,
                  ),
                  leading: LibraryIcon(
                    svg: _pluginIconSvg(host, plugin.manifest.id),
                    fallback: Symbols.extension_rounded,
                  ),
                  title: Text(
                    host?.displayNameOf(plugin) ?? plugin.manifest.name,
                  ),
                  subtitle: Text(
                    [plugin.manifest.version, _stateLabel(plugin)].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: 'settingsPluginsUninstall'.tr(),
                    onPressed: _busy || host == null
                        ? null
                        : () => _uninstall(host, plugin),
                    icon: const Icon(Symbols.delete_rounded),
                  ),
                ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: SolSpace.lg,
                ),
                enabled: host != null,
                leading: const Icon(Symbols.storefront_rounded),
                title: Text('settingsPluginsMarketplace'.tr()),
                onTap: host == null
                    ? null
                    : () => PluginMarketplaceSheet.show(context),
              ),
              if (pluginFolderInstallSupported)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: SolSpace.lg,
                  ),
                  enabled: !_busy && host != null,
                  leading: _busy
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.create_new_folder_rounded),
                  title: Text('settingsPluginsInstall'.tr()),
                  onTap: host == null ? null : () => _install(host),
                ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: SolSpace.lg,
                ),
                enabled: !_busy && host != null,
                leading: const Icon(Symbols.folder_zip_rounded),
                title: Text('settingsPluginsInstallZip'.tr()),
                onTap: host == null ? null : () => _installFromZip(host),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: SolSpace.lg,
                ),
                enabled: !_busy && host != null,
                leading: const Icon(Symbols.refresh_rounded),
                title: Text('settingsPluginsReload'.tr()),
                onTap: host == null ? null : () => _reload(host),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The first mark a plugin's providers declare, for its settings row.
  ///
  /// A plugin may contribute several libraries with their own icons; the row
  /// speaks for the plugin, so the first declared mark stands for it. A
  /// plugin without one keeps the extension fallback.
  String? _pluginIconSvg(PluginHost? host, String pluginId) {
    for (final provider in host?.providers ?? const []) {
      if (provider.pluginId == pluginId && provider.iconSvg != null) {
        return provider.iconSvg;
      }
    }
    return null;
  }

  /// The plugin's own state, in the user's language.
  String _stateLabel(PluginInstance plugin) => switch (plugin.state) {
    PluginState.active ||
    PluginState.loaded => 'settingsPluginsStateActive'.tr(),
    PluginState.discovered => 'settingsPluginsStateDiscovered'.tr(),
    PluginState.disabled => 'settingsPluginsStateDisabled'.tr(),
    PluginState.error => 'settingsPluginsStateError'.tr(),
  };

  Future<void> _uninstall(PluginHost host, PluginInstance plugin) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('settingsPluginsUninstallTitle'.tr()),
        content: Text(
          'settingsPluginsUninstallMessage'.tr(
            args: [host.displayNameOf(plugin)],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('commonCancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('settingsPluginsUninstall'.tr()),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await host.uninstall(plugin.manifest.id);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install(PluginHost host) async {
    final picked = await FilePicker.pickDirectory(
      dialogTitle: 'settingsPluginsInstall'.tr(),
    );
    if (picked == null || !mounted) return;
    // The picker returns a URI; the installer copies with dart:io and needs
    // the path behind a `file:` URI.
    final path = picked.isScheme('file')
        ? picked.toFilePath()
        : picked.toString();
    setState(() => _busy = true);
    final installed = await host.installFromFolder(path);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!installed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('settingsPluginsInstallFailed'.tr())),
      );
    }
  }

  /// Installs a plugin from a ZIP package the user already has.
  ///
  /// The archive is unpacked by the same extractor the marketplace uses, so a
  /// `manifest.json` at the root and one wrapped in a single folder both
  /// install, and an entry that tries to leave the extraction folder is
  /// refused there rather than written.
  Future<void> _installFromZip(PluginHost host) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'settingsPluginsInstallZip'.tr(),
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    var installed = false;
    try {
      // The picker's own bytes reader: a platform that hands back a blob or a
      // temporary copy has no `path` to open.
      installed = await installPackageZip(await picked.readAsBytes(), host);
    } catch (error) {
      debugPrint('[Plugin] ZIP install failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!installed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('settingsPluginsInstallZipFailed'.tr())),
      );
    }
  }

  Future<void> _reload(PluginHost host) async {
    setState(() => _busy = true);
    try {
      await host.reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
