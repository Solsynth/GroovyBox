import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/plugins/marketplace.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:island_plugin_foundation/island_plugin_foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Settings → Plugins → Browse marketplace.
///
/// The marketplace lists the plugin children of GroovyBox on the same
/// distribution service the release feed runs on. Every row is a plugin
/// package the app installs the same way a folder install does; the API's
/// other product kinds (apps, mods, DLC) are not requested.
///
/// The sheet lives inside the plugins section rather than the route table: it
/// is the plugins section's own catalogue, opened like the other settings
/// sheets, and installing here ends in the same registry that section edits.
class PluginMarketplaceSheet extends StatefulWidget {
  const PluginMarketplaceSheet({super.key, required this.marketplace});

  final PluginMarketplace marketplace;

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: PluginMarketplaceSheet(marketplace: PluginMarketplace()),
      ),
    );
  }

  @override
  State<PluginMarketplaceSheet> createState() => _PluginMarketplaceSheetState();
}

class _PluginMarketplaceSheetState extends State<PluginMarketplaceSheet> {
  List<MarketplaceProduct> _items = const [];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  PluginHost? get _host => PluginHost.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.marketplace.list();
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _total = page.total;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  bool get _hasMore => _items.length < _total;

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.marketplace.list(offset: _items.length);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            SolSpace.xs,
            SolSpace.xl,
            SolSpace.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'marketplaceTitle'.tr(),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Symbols.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            0,
            SolSpace.xl,
            SolSpace.sm,
          ),
          child: Text(
            'marketplaceSubtitle'.tr(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? _listSkeleton()
              : _error != null
              ? EmptyState(
                  compact: true,
                  icon: Symbols.wifi_off_rounded,
                  title: 'marketplaceLoadFailed'.tr(),
                  message: '$_error',
                  action: OutlinedButton(
                    onPressed: _load,
                    child: Text('marketplaceRetry'.tr()),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(
                          children: [
                            SizedBox(
                              height: MediaQuery.sizeOf(context).height * 0.5,
                              child: Center(
                                child: EmptyState(
                                  compact: true,
                                  icon: Symbols.storefront_rounded,
                                  title: 'marketplaceEmpty'.tr(),
                                ),
                              ),
                            ),
                          ],
                        )
                      : _list(),
                ),
        ),
      ],
    );
  }

  Widget _list() {
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        SolSpace.xl,
        SolSpace.xs,
        SolSpace.xl,
        SolSpace.lg + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _items.length) {
          // A button rather than an auto-loading footer: starting a request
          // from inside a build would call setState while the tree is being
          // built.
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: SolSpace.sm),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: _loadingMore ? null : _loadMore,
                icon: _loadingMore
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Symbols.expand_more_rounded, size: 18),
                label: Text('marketplaceLoadMore'.tr()),
              ),
            ),
          );
        }
        final item = _items[index];
        final host = _host;
        final installed = host == null
            ? null
            : installedPluginFor(item, host.installed);
        return Padding(
          padding: const EdgeInsets.only(bottom: SolSpace.sm),
          child: IslandCard(
            onTap: () => _openItem(item),
            child: _ItemTile(
              item: item,
              installed: installed != null,
              installedVersion: installed?.manifest.version,
              updateAvailable:
                  host != null &&
                  marketplaceUpdateAvailable(item, host.installed),
            ),
          ),
        );
      },
    );
  }

  /// A few rows shaped like the real ones while the first page loads.
  Widget _listSkeleton() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
      children: [
        for (var i = 0; i < 5; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: SolSpace.sm),
            child: IslandCard(
              child: ListTile(
                contentPadding: EdgeInsets.symmetric(horizontal: SolSpace.lg),
                leading: _SkeletonBox(size: 40),
                title: _SkeletonBox(width: 160),
                subtitle: _SkeletonBox(width: 220),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openItem(MarketplaceProduct item) async {
    // Refresh from the single-product endpoint so the detail sheet shows the
    // newest release and counts; the row's own snapshot is the fallback when
    // that request fails, because the user already chose what they tapped.
    var detail = item;
    try {
      detail = await widget.marketplace.product(item.id) ?? item;
    } catch (error) {
      debugPrint('[Marketplace] Could not refresh ${item.id}: $error');
    }
    if (!mounted) return;
    await MarketplaceItemSheet.show(context, widget.marketplace, detail);
    // An install or update may have landed while the detail sheet was open;
    // the row's installed and update state read the host, so a rebuild is all
    // it needs.
    if (mounted) setState(() {});
  }
}

/// One marketplace row: icon, name, publisher, a one-line description and the
/// facts a reader checks before tapping.
class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.installed,
    required this.installedVersion,
    required this.updateAvailable,
  });

  final MarketplaceProduct item;
  final bool installed;
  final String? installedVersion;
  final bool updateAvailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final latest = item.latest;
    final meta = [
      if (latest?.version.isNotEmpty ?? false) latest!.version,
      if (updateAvailable)
        'marketplaceUpdateAvailableShort'.tr(args: [installedVersion ?? '—']),
      if (!updateAvailable && installed && installedVersion != null)
        'marketplaceInstalledVersion'.tr(args: [installedVersion!]),
      if ((latest?.downloadCount ?? 0) > 0)
        'marketplaceDownloads'.tr(args: ['${latest!.downloadCount}']),
    ].join(' · ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: SolSpace.lg),
      leading: _ItemIcon(item: item, size: 40),
      title: Row(
        children: [
          Expanded(
            child: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (updateAvailable)
            Icon(Symbols.system_update_rounded, size: 18, color: scheme.primary)
          else if (installed)
            Icon(Symbols.check_circle_rounded, size: 18, color: scheme.primary),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (item.publisher != null)
                'marketplaceBy'.tr(args: [item.publisher!.displayName]),
              if (item.description.trim().isNotEmpty) item.description.trim(),
            ].join('\n'),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: SolSpace.xxs),
            Text(
              meta,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
      isThreeLine: true,
    );
  }
}

/// A product's mark, falling back to the extension symbol every plugin row
/// uses when nothing was uploaded.
class _ItemIcon extends StatelessWidget {
  const _ItemIcon({required this.item, required this.size});

  final MarketplaceProduct item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget fallback() => Icon(
      Symbols.extension_rounded,
      size: size * 0.55,
      color: scheme.onSurfaceVariant,
    );
    final url = item.iconUrl;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SolRadius.sm),
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null
          ? fallback()
          // A plugin's mark is often an SVG. The raster decoder behind
          // `CachedNetworkImage` cannot paint one, so the feed's MIME type
          // chooses the renderer rather than the URL's extension — a drive
          // URL (`/drive/files/<id>`) has none.
          : item.iconIsSvg
          ? SvgPicture.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              theme: SvgTheme(currentColor: scheme.onSurfaceVariant),
              placeholderBuilder: (_) => fallback(),
              errorBuilder: (_, _, _) => fallback(),
            )
          : CachedNetworkImage(
              url: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: fallback(),
            ),
    );
  }
}

/// The detail half of the marketplace: what the product is, what its latest
/// release published, and the button that installs it.
class MarketplaceItemSheet extends StatefulWidget {
  const MarketplaceItemSheet({
    super.key,
    required this.marketplace,
    required this.product,
    required this.host,
  });

  final PluginMarketplace marketplace;
  final MarketplaceProduct product;
  final PluginHost? host;

  static Future<void> show(
    BuildContext context,
    PluginMarketplace marketplace,
    MarketplaceProduct product,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: MarketplaceItemSheet(
        marketplace: marketplace,
        product: product,
        host: PluginHost.instance,
      ),
    ),
  );

  @override
  State<MarketplaceItemSheet> createState() => _MarketplaceItemSheetState();
}

enum _InstallState { idle, installing, installed, failed }

class _MarketplaceItemSheetState extends State<MarketplaceItemSheet> {
  _InstallState _state = _InstallState.idle;

  PluginInstance? get _installedPlugin {
    final host = widget.host;
    return host == null
        ? null
        : installedPluginFor(widget.product, host.installed);
  }

  String? get _installedVersion => _installedPlugin?.manifest.version;

  bool get _updateAvailable {
    final host = widget.host;
    return host != null &&
        marketplaceUpdateAvailable(widget.product, host.installed);
  }

  bool get _installed => _installedPlugin != null;

  /// Installed either because the registry already holds it or because this
  /// sheet's own install just finished (a product whose feed carries no
  /// plugin id cannot be matched against the registry).
  bool get _done => _installed || _state == _InstallState.installed;

  Future<void> _install() async {
    final host = widget.host;
    final messenger = ScaffoldMessenger.of(context);
    if (host == null) return;
    setState(() => _state = _InstallState.installing);
    try {
      // TODO(marketplace): a DLC package has no plugin manifest, so nothing
      // in this app consumes it yet; it downloads and is then refused below
      // until a DLC consumer exists.
      final bytes = await widget.marketplace.downloadPackage(widget.product);
      final installed = await installPackageZip(bytes, host);
      if (!mounted) return;
      setState(
        () =>
            _state = installed ? _InstallState.installed : _InstallState.failed,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            (installed
                    ? 'marketplaceInstallSuccess'
                    : 'marketplaceInstallFailed')
                .tr(),
          ),
        ),
      );
    } on MarketplaceChecksumException {
      if (!mounted) return;
      setState(() => _state = _InstallState.failed);
      messenger.showSnackBar(
        SnackBar(content: Text('marketplaceChecksumFailed'.tr())),
      );
    } catch (error) {
      if (!mounted) return;
      debugPrint('[Marketplace] Install failed: $error');
      setState(() => _state = _InstallState.failed);
      messenger.showSnackBar(
        SnackBar(content: Text('marketplaceInstallFailed'.tr())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final product = widget.product;
    final release = product.latest;
    final artifact = release?.universalArtifact;
    final installedVersion = _installedVersion;
    final updateAvailable = _updateAvailable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.xl,
              SolSpace.xs,
              SolSpace.xl,
              SolSpace.md,
            ),
            children: [
              IslandCard(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.all(SolSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _ItemIcon(item: product, size: 56),
                        const SizedBox(width: SolSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                product.name,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (product.publisher != null)
                                Text(
                                  'marketplaceBy'.tr(
                                    args: [product.publisher!.displayName],
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (product.tags.isNotEmpty) ...[
                      const SizedBox(height: SolSpace.md),
                      Wrap(
                        spacing: SolSpace.sm,
                        runSpacing: SolSpace.sm,
                        children: [
                          for (final tag in product.tags)
                            Chip(
                              label: Text(tag),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: SolSpace.md),
                    Wrap(
                      spacing: SolSpace.sm,
                      runSpacing: SolSpace.sm,
                      children: [
                        _MetaChip(
                          icon: Symbols.extension_rounded,
                          label: 'marketplaceKindPlugin'.tr(),
                        ),
                        if (release != null && release.version.isNotEmpty)
                          _MetaChip(
                            icon: Symbols.tag_rounded,
                            label: release.version,
                          ),
                        if (installedVersion != null &&
                            installedVersion.isNotEmpty)
                          _MetaChip(
                            icon: Symbols.check_circle_rounded,
                            label: 'marketplaceInstalledVersion'.tr(
                              args: [installedVersion],
                            ),
                          ),
                        if (updateAvailable && release != null)
                          _MetaChip(
                            icon: Symbols.system_update_rounded,
                            label: 'marketplaceUpdateAvailable'.tr(
                              args: [installedVersion ?? '—', release.version],
                            ),
                          ),
                        if ((artifact?.size ?? 0) > 0)
                          _MetaChip(
                            icon: Symbols.download_rounded,
                            label: formatBytes(artifact!.size),
                          ),
                        if ((release?.downloadCount ?? 0) > 0)
                          _MetaChip(
                            icon: Symbols.groups_rounded,
                            label: 'marketplaceDownloads'.tr(
                              args: ['${release!.downloadCount}'],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (product.description.trim().isNotEmpty) ...[
                const SizedBox(height: SolSpace.md),
                IslandCard(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.all(SolSpace.lg),
                  child: Text(
                    product.description.trim(),
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                  ),
                ),
              ],
              if (release != null &&
                  release.releaseNotes.trim().isNotEmpty) ...[
                const SizedBox(height: SolSpace.md),
                IslandCard(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.all(SolSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'marketplaceReleaseNotes'.tr(),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: SolSpace.xs),
                      Text(
                        release.releaseNotes.trim(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              // A product without a published release cannot be installed:
              // there is nothing on the feed to download yet.
              if (release == null) ...[
                const SizedBox(height: SolSpace.md),
                IslandCard(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.all(SolSpace.lg),
                  child: Row(
                    children: [
                      Icon(
                        Symbols.hourglass_empty_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: SolSpace.md),
                      Expanded(
                        child: Text(
                          'marketplaceNoRelease'.tr(),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            SolSpace.xl,
            SolSpace.sm,
            SolSpace.xl,
            SolSpace.lg +
                MediaQuery.paddingOf(context).bottom +
                solSheetBottomInset(context, includeSafeArea: false),
          ),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      release == null ||
                          _state == _InstallState.installing ||
                          (_done && !updateAvailable)
                      ? null
                      : _install,
                  icon: _state == _InstallState.installing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _state == _InstallState.failed
                              ? Symbols.error_rounded
                              : updateAvailable
                              ? Symbols.system_update_rounded
                              : _done
                              ? Symbols.check_circle_rounded
                              : Symbols.download_rounded,
                          size: 18,
                        ),
                  label: Text(
                    _state == _InstallState.failed
                        ? 'marketplaceRetryInstall'.tr()
                        : updateAvailable
                        ? 'marketplaceUpdate'.tr()
                        : _done
                        ? 'marketplaceInstalled'.tr()
                        : switch (_state) {
                            _InstallState.idle => 'marketplaceInstall'.tr(),
                            _InstallState.installing =>
                              'marketplaceInstalling'.tr(),
                            _InstallState.installed =>
                              'marketplaceInstalled'.tr(),
                            _InstallState.failed =>
                              'marketplaceRetryInstall'.tr(),
                          },
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The one-line facts a detail header carries, drawn like the release
/// sheet's own meta chips.
class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SolSpace.sm + 2,
        vertical: SolSpace.xs + 1,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SolRadius.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: SolSpace.xs + 2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({this.width, this.size});

  final double? width;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width ?? size,
      height: size ?? 14,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SolRadius.xs),
      ),
    );
  }
}
