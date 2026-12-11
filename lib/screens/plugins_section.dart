import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:island_plugin_foundation/island_plugin_foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../library/plugins/plugin_host.dart';
import '../widgets/common.dart';
import 'plugin_marketplace_sheet.dart';

/// Settings → Plugins: what is installed, and the actions that change it.
///
/// A plugin is a folder with a `manifest.json` and a `main.js`, installed by
/// copying it into the app's own plugins directory. The app ships none: the
/// resolvers a user wants are theirs to install, from a folder they already
/// have or from the marketplace, which downloads a package and hands it to the
/// same installer. Both routes end in one registry, so the rows below are the
/// whole truth either way.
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
                  leading: const Icon(Symbols.extension_rounded),
                  title: Text(plugin.manifest.name),
                  subtitle: Text(
                    [
                      plugin.manifest.version,
                      _stateLabel(plugin),
                      if (plugin.directoryPath.isNotEmpty) plugin.directoryPath,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: plugin.directoryPath.isNotEmpty,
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
          'settingsPluginsUninstallMessage'.tr(args: [plugin.manifest.name]),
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

  Future<void> _reload(PluginHost host) async {
    setState(() => _busy = true);
    try {
      await host.reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
