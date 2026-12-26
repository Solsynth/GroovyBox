import 'dart:io';
import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/core/update_preferences.dart';
import 'package:groovy_box/core/updates.dart';
import 'package:groovy_box/desktop/lyrics/settings.dart';
import 'package:groovy_box/library/backup.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/local_import.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/reindex.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/audio_tuning.dart';
import 'package:groovy_box/screens/library_sync_section.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:groovy_box/solarpass/solarpass_section.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/dashboard.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/library_icon.dart';
import 'package:groovy_box/widgets/lyric_widgets.dart';
import 'package:groovy_box/widgets/release_sheet.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:solsynth_express/api.dart';

import 'plugins_section.dart';

/// One card's outside inset, and one row's inside inset.
///
/// Both repeated a dozen times before; naming them keeps every card on the
/// page aligned with its neighbours if the scale moves, and keeps a row from
/// drifting off its card's gutter on the next edit.
const _cardMargin = EdgeInsets.symmetric(horizontal: SolSpace.xl);
const _rowPadding = EdgeInsets.symmetric(horizontal: SolSpace.lg);

/// A card made of rows: the card keeps the hairline of space above and below
/// its first and last row that it always had, and the rows own their sides.
const _listCardPadding = EdgeInsets.symmetric(vertical: SolSpace.sm);

/// Inset for a secondary control (such as a dropdown or status note) sitting
/// beneath a [ListTile] with a leading icon, aligned with its title text.
const _indentedRowPadding = EdgeInsetsDirectional.only(
  start: SolSpace.lg + 40,
  end: SolSpace.lg,
  bottom: SolSpace.md,
);

/// Settings: theme, playback, connected libraries, stored data, and about.
///
/// Groups are tonal cards separated by space. Dividers are deliberately not
/// used: a card already says "these rows belong together", and a hairline
/// between two of them would just be a third edge.
///
/// Each card is its own [ConsumerWidget] and watches only what it draws, so
/// a library reporting a fresh track count rebuilds that card and nothing
/// else.
/// Width at which Settings switches from a single reading column to a
/// two-column waterfall layout.
const double _kWaterfallBreakpoint = 820.0;

@RoutePage()
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = <Widget>[
      const _AppearanceSection(),
      const _DashboardSection(),
      const _PlaybackSection(),
      const _AudioTuningSection(),
      // Plugins first: one is what makes certain libraries available at
      // all, so the section that installs them comes before the list
      // that connects them.
      const PluginsSection(),
      const _LibrariesSection(),
      const _LibrarySection(),
      const _LyricsSection(),
      if (DesktopWindowFrame.isPlatformDesktop) const _DesktopLyricsSection(),
      const _OfflineSection(),
      const SolarpassSettingsSection(),
      const LibrarySyncSection(),
      const _DataSection(),
      const _UpdatesSection(),
      const _AboutSection(),
    ];

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final useWaterfall = constraints.maxWidth >= _kWaterfallBreakpoint;
          return ContentFrame(
            maxWidth: useWaterfall ? kContentMaxWidth : kReadingMaxWidth,
            child: PageListView(
              children: [
                PageHeadline(title: 'tabSettings'.tr()),
                if (useWaterfall)
                  _TwoColumnWaterfall(children: sections)
                else
                  ...sections,
                const _StreamsFooter(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Masonry-style two-column layout that places each settings section into
/// whichever column is currently shorter, avoiding awkward row gaps when
/// sections have very different heights.
class _TwoColumnWaterfall extends MultiChildRenderObjectWidget {
  const _TwoColumnWaterfall({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTwoColumnWaterfall();
}

class _WaterfallParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderTwoColumnWaterfall extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WaterfallParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WaterfallParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WaterfallParentData) {
      child.parentData = _WaterfallParentData();
    }
  }

  @override
  void performLayout() {
    final maxWidth = constraints.maxWidth;
    final columnWidth = maxWidth / 2;
    final childConstraints = BoxConstraints(
      minWidth: columnWidth,
      maxWidth: columnWidth,
    );

    double leftY = 0;
    double rightY = 0;
    var child = firstChild;
    while (child != null) {
      child.layout(childConstraints, parentUsesSize: true);
      final data = child.parentData! as _WaterfallParentData;
      if (leftY <= rightY) {
        data.offset = Offset(0, leftY);
        leftY += child.size.height;
      } else {
        data.offset = Offset(columnWidth, rightY);
        rightY += child.size.height;
      }
      child = data.nextSibling;
    }

    size = constraints.constrain(Size(maxWidth, math.max(leftY, rightY)));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// A labelled group of settings rows inside an [IslandCard].
class _SettingsSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _SettingsSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(title),
        IslandCard(
          margin: _cardMargin,
          padding: _listCardPadding,
          child: child,
        ),
      ],
    );
  }
}

/// Shared dropdown styling across settings rows.
class _SettingsDropdown<T> extends StatelessWidget {
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;

  const _SettingsDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    this.isExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButton<T>(
      value: value,
      isExpanded: isExpanded,
      underline: const SizedBox.shrink(),
      borderRadius: SolRadius.menuRadius,
      items: items,
      onChanged: onChanged,
    );
  }
}

/// Shows a confirmation dialog for destructive or cache-clearing actions.
Future<bool> _confirmAction(
  BuildContext context, {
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
  return confirmed == true;
}

/// Theme, colour and the interface language.
class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final themeMode = ref.watch(themeModeProvider);

    return _SettingsSection(
      title: 'settingsSectionAppearance'.tr(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.lg,
              SolSpace.sm,
              SolSpace.lg,
              SolSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'settingsThemeLabel'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SolSpace.md),
                SegmentedButton<AppThemeMode>(
                  segments: [
                    ButtonSegment(
                      value: AppThemeMode.system,
                      icon: const Icon(Symbols.brightness_auto_rounded),
                      label: Text('settingsThemeSystem'.tr()),
                    ),
                    ButtonSegment(
                      value: AppThemeMode.light,
                      icon: const Icon(Symbols.light_mode_rounded),
                      label: Text('settingsThemeLight'.tr()),
                    ),
                    ButtonSegment(
                      value: AppThemeMode.dark,
                      icon: const Icon(Symbols.dark_mode_rounded),
                      label: Text('settingsThemeDark'.tr()),
                    ),
                  ],
                  selected: {themeMode},
                  onSelectionChanged: (selection) =>
                      ref.read(themeModeProvider.notifier).set(selection.first),
                ),
              ],
            ),
          ),
          SwitchListTile(
            contentPadding: _rowPadding,
            value: ref.watch(dynamicColorEnabledProvider),
            onChanged: (value) =>
                ref.read(dynamicColorEnabledProvider.notifier).set(value),
            secondary: const Icon(Symbols.palette_rounded),
            title: Text('settingsDynamicColor'.tr()),
            subtitle: Text('settingsDynamicColorSubtitle'.tr()),
          ),
          const _LanguageTile(),
        ],
      ),
    );
  }
}

/// The Explore page's own layout.
class _DashboardSection extends StatelessWidget {
  const _DashboardSection();

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      title: 'settingsSectionDashboard'.tr(),
      child: ListTile(
        contentPadding: _rowPadding,
        leading: const Icon(Symbols.dashboard_customize_rounded),
        title: Text('dashboardCustomize'.tr()),
        subtitle: Text('settingsDashboardSubtitle'.tr()),
        trailing: const Icon(Symbols.chevron_right_rounded),
        onTap: () => showDashboardCustomize(context),
      ),
    );
  }
}

/// Smart shuffle, infinite playback and the preferred library.
///
/// Volume is not here any more: it belongs beside the transport that it
/// changes, in the player page and the dock.
class _PlaybackSection extends ConsumerWidget {
  const _PlaybackSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsSection(
      title: 'settingsSectionPlayback'.tr(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.shuffle_rounded),
            title: Text('settingsSmartShuffle'.tr()),
            subtitle: Text('settingsSmartShuffleSubtitle'.tr()),
            trailing: const Icon(Symbols.chevron_right_rounded),
            onTap: () => context.router.push(const SmartShuffleRoute()),
          ),
          SwitchListTile(
            contentPadding: _rowPadding,
            value: ref.watch(infinitePlaybackEnabledProvider),
            onChanged: (value) =>
                ref.read(infinitePlaybackEnabledProvider.notifier).set(value),
            secondary: const Icon(Symbols.all_inclusive_rounded),
            title: Text('settingsInfinitePlayback'.tr()),
            subtitle: Text('settingsInfinitePlaybackSubtitle'.tr()),
          ),
          SwitchListTile(
            contentPadding: _rowPadding,
            value: ref.watch(skipInstrumentalTracksEnabledProvider),
            onChanged: (value) => ref
                .read(skipInstrumentalTracksEnabledProvider.notifier)
                .set(value),
            secondary: const Icon(Symbols.mic_off_rounded),
            title: Text('settingsSkipInstrumentalTracks'.tr()),
            subtitle: Text('settingsSkipInstrumentalTracksSubtitle'.tr()),
          ),
          const _PreferredSourceTile(),
        ],
      ),
    );
  }
}

/// The player's tone and transition controls.
///
/// These belong beside the playback rules rather than in the player page: they
/// are decisions about how the app listens, made once and kept, not faders a
/// listener reaches for mid-track.
class _AudioTuningSection extends ConsumerWidget {
  const _AudioTuningSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tuning = ref.watch(playerTuningControllerProvider);
    final notifier = ref.read(playerTuningControllerProvider.notifier);

    return _SettingsSection(
      title: 'settingsSectionAudioTuning'.tr(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: _rowPadding,
            value: tuning.seamless,
            onChanged: (value) => notifier.setSeamless(value),
            secondary: const Icon(Symbols.queue_music_rounded),
            title: Text('settingsSeamlessPlayback'.tr()),
            subtitle: Text('settingsSeamlessPlaybackSubtitle'.tr()),
          ),
          _AudioSliderTile(
            icon: Symbols.swap_horiz_rounded,
            title: 'settingsCrossfade'.tr(),
            subtitle: 'settingsCrossfadeSubtitle'.tr(),
            valueLabel: _crossfadeLabel(tuning.crossfadeSeconds),
            value: tuning.crossfadeSeconds,
            min: 0,
            max: 12,
            divisions: 24,
            onChanged: (value) => notifier.setCrossfade(value),
          ),
          _AudioSliderTile(
            icon: Symbols.balance_rounded,
            title: 'settingsAudioBalance'.tr(),
            subtitle: 'settingsAudioBalanceSubtitle'.tr(),
            valueLabel: _balanceLabel(tuning.balance),
            value: tuning.balance,
            min: -1,
            max: 1,
            divisions: 20,
            onChanged: (value) => notifier.setBalance(value),
          ),
          SwitchListTile(
            contentPadding: _rowPadding,
            value: tuning.normalizeLoudness,
            onChanged: (value) => notifier.setNormalizeLoudness(value),
            secondary: const Icon(Symbols.volume_up_rounded),
            title: Text('settingsNormalizeLoudness'.tr()),
            subtitle: Text('settingsNormalizeLoudnessSubtitle'.tr()),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.graphic_eq_rounded),
            title: Text('settingsEqualizer'.tr()),
            subtitle: Text(
              'settingsEqualizerSummary'.tr(
                args: [_equalizerPresetLabel(tuning.equalizerPreset)],
              ),
            ),
            trailing: const Icon(Symbols.chevron_right_rounded),
            onTap: () => _showEqualizer(context),
          ),
        ],
      ),
    );
  }

  void _showEqualizer(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _EqualizerSheet(),
    );
  }
}

/// A settings row with its slider underneath. The label on the right is the
/// value in the user's units, not a raw number, so a crossfade reads as "3 s"
/// and a balance as "20% left".
class _AudioSliderTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  const _AudioSliderTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: _rowPadding,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: Text(
            valueLabel,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.lg,
            0,
            SolSpace.lg,
            SolSpace.sm,
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// The ten-band equalizer: presets for the common curves, and one vertical
/// slider per band for the curve the user actually wants.
class _EqualizerSheet extends ConsumerWidget {
  const _EqualizerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tuning = ref.watch(playerTuningControllerProvider);
    final notifier = ref.read(playerTuningControllerProvider.notifier);
    final gains = tuning.equalizerGains.length == kEqualizerBandCount
        ? tuning.equalizerGains
        : kFlatEqualizerGains;
    // A sheet pushed by a tab's navigator lands under the shell's floating
    // chrome, so its content has to clear the dock and the tab capsule as
    // well as the home indicator.
    final bottomClearance = solSheetBottomInset(context);

    return SafeArea(
      top: false,
      bottom: false,
      child: Center(
        // A full-height sheet on a tall window would be mostly empty; sizing
        // to the content keeps it the strip an equalizer should be.
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              SolSpace.xl,
              0,
              SolSpace.xl,
              bottomClearance,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'settingsEqualizer'.tr(),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: notifier.resetEqualizer,
                      child: Text('settingsEqualizerReset'.tr()),
                    ),
                  ],
                ),
                Text(
                  'settingsEqualizerHint'.tr(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: SolSpace.lg),
                Wrap(
                  spacing: SolSpace.sm,
                  runSpacing: SolSpace.sm,
                  children: [
                    for (final preset in EqualizerPreset.values)
                      if (preset != EqualizerPreset.custom)
                        ChoiceChip(
                          label: Text(_equalizerPresetLabel(preset)),
                          selected: tuning.equalizerPreset == preset,
                          onSelected: (_) =>
                              notifier.setEqualizerPreset(preset),
                        ),
                  ],
                ),
                const SizedBox(height: SolSpace.lg),
                SizedBox(
                  height: 230,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var index = 0; index < kEqualizerBandCount; index++)
                        Expanded(
                          child: _EqualizerBand(
                            gain: gains[index],
                            label: kEqualizerBandLabels[index],
                            onChanged: (value) =>
                                notifier.setEqualizerGain(index, value),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Text(
                  'settingsEqualizerStreamedOnly'.tr(),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One band: its gain above, a vertical slider, and the frequency below. Up is
/// louder, which is what the rotated slider's direction becomes.
class _EqualizerBand extends StatelessWidget {
  final double gain;
  final String label;
  final ValueChanged<double> onChanged;

  const _EqualizerBand({
    required this.gain,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = gain.clamp(-12, 12).toDouble();
    return Column(
      children: [
        Text(
          '${value > 0 ? '+' : ''}${value.toStringAsFixed(0)}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: value == 0
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.primary,
          ),
        ),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: Slider(
              value: value,
              min: -12,
              max: 12,
              divisions: 24,
              label: '${value > 0 ? '+' : ''}${value.toStringAsFixed(0)} dB',
              onChanged: onChanged,
            ),
          ),
        ),
        Text(label, style: theme.textTheme.labelSmall),
      ],
    );
  }
}

String _crossfadeLabel(double seconds) {
  if (seconds <= 0) return 'settingsCrossfadeOff'.tr();
  final value = seconds == seconds.roundToDouble()
      ? seconds.toStringAsFixed(0)
      : seconds.toStringAsFixed(1);
  return 'settingsCrossfadeSeconds'.tr(args: [value]);
}

String _balanceLabel(double balance) {
  if (balance.abs() < 0.02) return 'settingsAudioBalanceCenter'.tr();
  final percent = (balance.abs() * 100).round();
  return balance < 0
      ? 'settingsAudioBalanceLeft'.tr(args: ['$percent'])
      : 'settingsAudioBalanceRight'.tr(args: ['$percent']);
}

/// The preset's own name for the tile and the chips, with the user's custom
/// curve named as such rather than left blank.
String _equalizerPresetLabel(EqualizerPreset preset) => switch (preset) {
  EqualizerPreset.flat => 'settingsEqualizerPresetFlat'.tr(),
  EqualizerPreset.bassBoost => 'settingsEqualizerPresetBassBoost'.tr(),
  EqualizerPreset.vocal => 'settingsEqualizerPresetVocal'.tr(),
  EqualizerPreset.rock => 'settingsEqualizerPresetRock'.tr(),
  EqualizerPreset.jazz => 'settingsEqualizerPresetJazz'.tr(),
  EqualizerPreset.classical => 'settingsEqualizerPresetClassical'.tr(),
  EqualizerPreset.electronic => 'settingsEqualizerPresetElectronic'.tr(),
  EqualizerPreset.custom => 'settingsEqualizerPresetCustom'.tr(),
};

/// The connected libraries: one row per connection, and the way into its own
/// page, where it is renamed, signed in again, configured or removed.
class _LibrariesSection extends ConsumerStatefulWidget {
  const _LibrariesSection();

  @override
  ConsumerState<_LibrariesSection> createState() => _LibrariesSectionState();
}

class _LibrariesSectionState extends ConsumerState<_LibrariesSection> {
  /// The library whose catalogue is being read for a whole-library download.
  String? _busySourceId;

  /// Tracks queued by the current read, for the settings row's status line.
  int _queued = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Every source, reachable or not: Settings manages connections, so a
    // server that is offline still has a row. Local Files libraries are
    // included beside them.
    final sources = ref.watch(librarySourceByIdProvider).values.toList();
    final failures = ref.watch(sourceFailuresProvider);
    // The accounts' own sizes, beside the rows that name them: an account's
    // track count is a property of the connection, which is what this page
    // manages, and the landing page is the wrong place to report it.
    final digests = {
      for (final digest
          in ref.watch(libraryDigestsProvider).value ?? const <LibraryDigest>[])
        digest.sourceId: digest,
    };

    return _SettingsSection(
      title: 'settingsSectionLibraries'.tr(),
      child: Column(
        children: [
          for (final source in sources)
            // The full identity on hover: two installs of one kind are
            // told apart by their host, and a row wide enough to spell it
            // out is a row that has no room for the name.
            Tooltip(
              message: source.identityLabel,
              waitDuration: const Duration(milliseconds: 500),
              child: ListTile(
                contentPadding: _rowPadding,
                leading: LibraryIcon(
                  asset: source.iconAsset,
                  svg: source.iconSvg,
                  fallback: source.kind.mark ?? Symbols.cloud_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                title: Text(source.displayName),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      [
                        source.kind.label,
                        if (source.addressLabel.isNotEmpty) source.addressLabel,
                        if (failures[source.id] != null) failures[source.id]!,
                      ].join(' · '),
                    ),
                    if (digests[source.id] case final digest?) ...[
                      const SizedBox(height: 2),
                      Text(
                        _describeDigest(digest),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (_busySourceId == source.id) ...[
                      const SizedBox(height: 2),
                      Text(
                        'settingsLibraryDownloadReading'.tr(args: ['$_queued']),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
                isThreeLine:
                    failures[source.id] != null ||
                    digests[source.id] != null ||
                    _busySourceId == source.id,
                // Everything else moved to the library's own page: one tap
                // target reads better than four icons, and the page has room
                // to explain sign-in, provider options and removal.
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (source.kind == LibraryKind.local)
                      IconButton(
                        tooltip: 'localLibraryAddSongs'.tr(),
                        onPressed: () =>
                            importMusicFilesInto(context, ref, source.id),
                        icon: const Icon(Symbols.library_add_rounded),
                      ),
                    if (source is WholeLibrarySource)
                      IconButton(
                        tooltip: _busySourceId == source.id
                            ? 'settingsLibraryDownloadReading'.tr(
                                args: ['$_queued'],
                              )
                            : 'settingsLibraryDownload'.tr(),
                        onPressed: _busySourceId == null
                            ? () => _downloadLibrary(source)
                            : null,
                        icon: _busySourceId == source.id
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Symbols.download_rounded),
                      ),
                    const Icon(Symbols.chevron_right_rounded),
                  ],
                ),
                onTap: () =>
                    context.router.push(MediaLibraryRoute(sourceId: source.id)),
              ),
            ),
          if (sources.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SolSpace.lg,
                vertical: SolSpace.md,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'settingsNoLibraries'.tr(),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.md,
              0,
              SolSpace.md,
              SolSpace.sm,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.router.push(const SetupRoute()),
                icon: const Icon(Symbols.add_rounded),
                label: Text('settingsAddLibrary'.tr()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Reads a server's albums and queues every track as each page arrives.
  ///
  /// The download itself is not awaited: a library can be hours of bytes, and
  /// the queue already reports that work. This method ends when the catalogue
  /// has been read, which is what the row's spinner means.
  Future<void> _downloadLibrary(LibrarySource source) async {
    final whole = source as WholeLibrarySource;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!ref.read(networkStatusProvider)) {
      messenger?.showSnackBar(SnackBar(content: Text('downloadsOffline'.tr())));
      return;
    }
    final agreed = await _confirmAction(
      context,
      title: 'settingsLibraryDownloadTitle'.tr(args: [source.displayName]),
      message: 'settingsLibraryDownloadMessage'.tr(),
      confirmLabel: 'settingsLibraryDownloadStart'.tr(),
    );
    if (!agreed || !mounted) return;

    setState(() {
      _busySourceId = source.id;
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
          _busySourceId = null;
          _queued = 0;
        });
      }
    }
  }
}

/// What this device knows on its own: songs, imports and reloads.
class _LibrarySection extends ConsumerWidget {
  const _LibrarySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reindex = ref.watch(libraryReindexProvider);
    return _SettingsSection(
      title: 'settingsSectionLibrary'.tr(),
      child: Column(
        children: [
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.storage_rounded),
            title: Text('settingsOnThisDevice'.tr()),
            subtitle: Text(switch (ref.watch(libraryStatsProvider).value) {
              final stats? => _describeLibrary(stats),
              null => 'settingsOnThisDeviceSubtitleEmpty'.tr(),
            }),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.library_music_rounded),
            title: Text('settingsImportMusic'.tr()),
            subtitle: Text('settingsImportMusicSubtitle'.tr()),
            onTap: () => importMusicFiles(context, ref),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.sync_rounded),
            title: Text('settingsReindexLibraries'.tr()),
            subtitle: Text(
              reindex.running
                  ? reindex.sourceName == null
                        ? 'settingsReindexRunning'.tr()
                        : 'settingsReindexReading'.tr(
                            args: [reindex.sourceName!],
                          )
                  : 'settingsReindexLibrariesSubtitle'.tr(),
            ),
            trailing: reindex.running
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.chevron_right_rounded),
            onTap: reindex.running
                ? null
                : () => _reindexLibraries(context, ref),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.refresh_rounded),
            title: Text('settingsRefreshEverything'.tr()),
            subtitle: Text('settingsRefreshEverythingSubtitle'.tr()),
            onTap: () {
              ref.invalidate(recentAlbumsProvider);
              ref.invalidate(randomSongsProvider);
              ref.invalidate(playlistsProvider);
              ref.invalidate(libraryDigestsProvider);
            },
          ),
        ],
      ),
    );
  }

  /// Confirms and runs the maintenance pass, then reports what it found.
  ///
  /// The pass is slower than every other row on this page, so it is never
  /// started by a stray tap: the dialog says what will be read and that the
  /// user's music and accounts are untouched.
  Future<void> _reindexLibraries(BuildContext context, WidgetRef ref) async {
    final agreed = await _confirmAction(
      context,
      title: 'settingsReindexTitle'.tr(),
      message: 'settingsReindexMessage'.tr(),
      confirmLabel: 'settingsReindexStart'.tr(),
    );
    if (!agreed || !context.mounted) return;

    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await ref.read(libraryReindexProvider.notifier).run();
    if (!context.mounted) return;

    if (result.failures.isEmpty) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            result.removedTracks == 0
                ? 'settingsReindexDone'.plural(
                    result.libraries,
                    args: ['${result.libraries}', '${result.tracks}'],
                  )
                : 'settingsReindexDonePruned'.plural(
                    result.libraries,
                    args: [
                      '${result.libraries}',
                      '${result.tracks}',
                      '${result.removedTracks}',
                    ],
                  ),
          ),
        ),
      );
      return;
    }

    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'settingsReindexPartial'.plural(
            result.libraries,
            args: ['${result.libraries}', '${result.failures.length}'],
          ),
        ),
        action: SnackBarAction(
          label: 'localImportShowErrors'.tr(),
          onPressed: () => _showReindexFailures(context, result.failures),
        ),
      ),
    );
  }

  void _showReindexFailures(BuildContext context, List<String> failures) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('settingsReindexFailuresTitle'.tr()),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [for (final failure in failures) Text(failure)],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('commonClose'.tr()),
          ),
        ],
      ),
    );
  }
}

/// Pronunciation, translation and the stored lyric copies.
class _LyricsSection extends ConsumerWidget {
  const _LyricsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsSection(
      title: 'settingsSectionLyrics'.tr(),
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: _rowPadding,
            value: ref.watch(lyricsPronunciationEnabledProvider),
            onChanged: (value) => ref
                .read(lyricsPronunciationEnabledProvider.notifier)
                .set(value),
            secondary: const Icon(Symbols.subtitles_rounded),
            title: Text('settingsPronunciation'.tr()),
            subtitle: Text('settingsPronunciationSubtitle'.tr()),
          ),
          SwitchListTile(
            contentPadding: _rowPadding,
            value: ref.watch(lyricsTranslationEnabledProvider),
            onChanged: (value) =>
                ref.read(lyricsTranslationEnabledProvider.notifier).set(value),
            secondary: const Icon(Symbols.translate_rounded),
            title: Text('settingsTranslation'.tr()),
            subtitle: Text(
              ref.watch(solarpassSessionProvider).value == null
                  ? 'settingsTranslationNoSession'.tr()
                  : 'settingsTranslationSubtitle'.tr(),
            ),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.lyrics_rounded),
            title: Text('settingsStoredLyrics'.tr()),
            subtitle: Text(switch (ref.watch(storedLyricsProvider).value) {
              final count? when count > 0 =>
                'settingsStoredLyricsCached'.plural(count),
              // Zero cached copies is not "0 songs cached": the row
              // says what lyrics do, not that nothing has happened.
              _ => 'settingsStoredLyricsNone'.tr(),
            }),
            trailing: TextButton(
              onPressed: () => _confirmClearLyrics(context, ref),
              child: Text('commonClear'.tr()),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClearLyrics(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirmAction(
      context,
      title: 'settingsClearLyricsTitle'.tr(),
      message: 'settingsClearLyricsMessage'.tr(),
      confirmLabel: 'commonClear'.tr(),
    );

    if (!confirmed) return;
    await ref.read(lyricsMaintenanceProvider.notifier).clear();
  }
}

/// Font, layout, color, and shadow styling for the floating desktop lyrics.
class _DesktopLyricsSection extends ConsumerWidget {
  const _DesktopLyricsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = ref.watch(desktopLyricsStyleProvider);
    final notifier = ref.read(desktopLyricsStyleProvider.notifier);
    final locked = ref.watch(desktopLyricsLockedProvider);
    final placement = ref.watch(desktopLyricsPlacementProvider);

    return _SettingsSection(
      title: 'settingsSectionDesktopLyrics'.tr(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.lg,
              SolSpace.sm,
              SolSpace.lg,
              SolSpace.md,
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: SolSpace.lg,
                vertical: SolSpace.md,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(SolRadius.lg),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF232634), Color(0xFF161822)],
                ),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: style.align.crossAxisAlignment,
                mainAxisSize: MainAxisSize.min,
                children: [
                  KaraokeSweepText(
                    text: 'settingsDesktopLyricsPreviewLine'.tr(),
                    style: style.primaryTextStyle(scheme),
                    isActive: true,
                    progress: 0.62,
                    unsungAlpha: 0.48,
                    sungAlpha: 1.0,
                    textAlign: style.align.textAlign,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'settingsDesktopLyricsPreviewSub'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: style.align.textAlign,
                    style: style.secondaryTextStyle(scheme),
                  ),
                ],
              ),
            ),
          ),
          SwitchListTile(
            contentPadding: _rowPadding,
            secondary: Icon(
              locked ? Symbols.lock_rounded : Symbols.lock_open_rounded,
            ),
            value: locked,
            onChanged: (value) =>
                ref.read(desktopLyricsLockedProvider.notifier).set(value),
            title: Text('settingsDesktopLyricsLock'.tr()),
            subtitle: Text('settingsDesktopLyricsLockHint'.tr()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.lg,
              SolSpace.xs,
              SolSpace.lg,
              SolSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'settingsDesktopLyricsPlacement'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                SegmentedButton<DesktopLyricsPlacement>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: DesktopLyricsPlacement.top,
                      icon: const Icon(Symbols.vertical_align_top_rounded),
                      label: Text('settingsDesktopLyricsPlacementTop'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsPlacement.center,
                      icon: const Icon(Symbols.vertical_align_center_rounded),
                      label: Text('settingsDesktopLyricsPlacementCenter'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsPlacement.bottom,
                      icon: const Icon(Symbols.vertical_align_bottom_rounded),
                      label: Text('settingsDesktopLyricsPlacementBottom'.tr()),
                    ),
                  ],
                  selected: {placement},
                  onSelectionChanged: (selection) => ref
                      .read(desktopLyricsPlacementProvider.notifier)
                      .set(selection.first),
                ),
              ],
            ),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.format_size_rounded),
            title: Text('settingsDesktopLyricsFontSize'.tr()),
            trailing: Text(
              '${style.fontSize.round()} px',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Padding(
            padding: _indentedRowPadding,
            child: Slider(
              value: style.fontSize,
              min: DesktopLyricsStyle.minFontSize,
              max: DesktopLyricsStyle.maxFontSize,
              divisions:
                  (DesktopLyricsStyle.maxFontSize -
                          DesktopLyricsStyle.minFontSize)
                      .round(),
              onChanged: (value) =>
                  notifier.update(style.copyWith(fontSize: value)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.lg,
              SolSpace.xs,
              SolSpace.lg,
              SolSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'settingsDesktopLyricsFont'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                SegmentedButton<DesktopLyricsFont>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(
                      value: DesktopLyricsFont.nunito,
                      label: Text('Nunito'),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsFont.system,
                      label: Text('settingsDesktopLyricsFontSystem'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsFont.serif,
                      label: Text('settingsDesktopLyricsFontSerif'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsFont.monospace,
                      label: Text('settingsDesktopLyricsFontMono'.tr()),
                    ),
                  ],
                  selected: {style.font},
                  onSelectionChanged: (selection) =>
                      notifier.update(style.copyWith(font: selection.first)),
                ),
                const SizedBox(height: SolSpace.md),
                Text(
                  'settingsDesktopLyricsWeight'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                SegmentedButton<DesktopLyricsWeight>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: DesktopLyricsWeight.regular,
                      label: Text('settingsDesktopLyricsWeightRegular'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsWeight.medium,
                      label: Text('settingsDesktopLyricsWeightMedium'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsWeight.bold,
                      label: Text('settingsDesktopLyricsWeightBold'.tr()),
                    ),
                  ],
                  selected: {style.weight},
                  onSelectionChanged: (selection) =>
                      notifier.update(style.copyWith(weight: selection.first)),
                ),
                const SizedBox(height: SolSpace.md),
                Text(
                  'settingsDesktopLyricsAlign'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                SegmentedButton<DesktopLyricsAlign>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: DesktopLyricsAlign.left,
                      icon: const Icon(Symbols.format_align_left_rounded),
                      label: Text('settingsDesktopLyricsAlignLeft'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsAlign.center,
                      icon: const Icon(Symbols.format_align_center_rounded),
                      label: Text('settingsDesktopLyricsAlignCenter'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsAlign.right,
                      icon: const Icon(Symbols.format_align_right_rounded),
                      label: Text('settingsDesktopLyricsAlignRight'.tr()),
                    ),
                  ],
                  selected: {style.align},
                  onSelectionChanged: (selection) =>
                      notifier.update(style.copyWith(align: selection.first)),
                ),
                const SizedBox(height: SolSpace.md),
                Text(
                  'settingsDesktopLyricsShadow'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                SegmentedButton<DesktopLyricsShadow>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: DesktopLyricsShadow.none,
                      label: Text('settingsDesktopLyricsShadowNone'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsShadow.soft,
                      label: Text('settingsDesktopLyricsShadowSoft'.tr()),
                    ),
                    ButtonSegment(
                      value: DesktopLyricsShadow.strong,
                      label: Text('settingsDesktopLyricsShadowStrong'.tr()),
                    ),
                  ],
                  selected: {style.shadow},
                  onSelectionChanged: (selection) =>
                      notifier.update(style.copyWith(shadow: selection.first)),
                ),
                const SizedBox(height: SolSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'settingsDesktopLyricsColor'.tr(),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (style != const DesktopLyricsStyle())
                      TextButton(
                        onPressed: notifier.reset,
                        child: Text('settingsDesktopLyricsReset'.tr()),
                      ),
                  ],
                ),
                const SizedBox(height: SolSpace.sm),
                Wrap(
                  spacing: SolSpace.sm,
                  runSpacing: SolSpace.sm,
                  children: [
                    for (final preset in DesktopLyricsColor.values)
                      _LyricsColorSwatch(
                        preset: preset,
                        color: preset.resolve(scheme),
                        selected: style.color == preset,
                        onTap: () =>
                            notifier.update(style.copyWith(color: preset)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricsColorSwatch extends StatelessWidget {
  final DesktopLyricsColor preset;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _LyricsColorSwatch({
    required this.preset,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = color.computeLuminance() > 0.55
        ? Colors.black87
        : Colors.white;
    final tooltip = switch (preset) {
      DesktopLyricsColor.white => 'settingsDesktopLyricsColorWhite'.tr(),
      DesktopLyricsColor.accent => 'settingsDesktopLyricsColorAccent'.tr(),
      DesktopLyricsColor.cream => 'settingsDesktopLyricsColorCream'.tr(),
      DesktopLyricsColor.sky => 'settingsDesktopLyricsColorSky'.tr(),
      DesktopLyricsColor.mint => 'settingsDesktopLyricsColorMint'.tr(),
      DesktopLyricsColor.rose => 'settingsDesktopLyricsColorRose'.tr(),
      DesktopLyricsColor.amber => 'settingsDesktopLyricsColorAmber'.tr(),
    };

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2.5 : 1.2,
            ),
          ),
          child: selected
              ? Icon(Symbols.check_rounded, size: 18, color: foreground)
              : preset == DesktopLyricsColor.accent
              ? Icon(Symbols.palette_rounded, size: 16, color: foreground)
              : null,
        ),
      ),
    );
  }
}

/// Downloads and the saved answers, and the way to empty only the latter.
class _OfflineSection extends ConsumerStatefulWidget {
  const _OfflineSection();

  @override
  ConsumerState<_OfflineSection> createState() => _OfflineSectionState();
}

class _OfflineSectionState extends ConsumerState<_OfflineSection> {
  bool _movingDownloads = false;

  @override
  Widget build(BuildContext context) {
    final supportsCustomDir = ref.watch(
      customDownloadDirectorySupportedProvider,
    );
    final customDir = ref.watch(customDownloadDirectoryProvider);
    final defaultDir = ref.watch(defaultDownloadDirectoryProvider);

    return _SettingsSection(
      title: 'settingsSectionOffline'.tr(),
      child: Column(
        children: [
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.download_rounded),
            title: Text('settingsDownloads'.tr()),
            subtitle: Text(switch (ref.watch(downloadTotalsProvider).value) {
              final totals? when totals.count == 0 =>
                'settingsDownloadsNone'.tr(),
              // The count is both the plural selector and the first
              // placeholder: passing args suppresses the automatic one,
              // so it has to be spelled out beside the size.
              final totals? => 'settingsDownloadsKept'.plural(
                totals.count,
                args: ['${totals.count}', formatBytes(totals.bytes)],
              ),
              null => 'settingsDownloadsNone'.tr(),
            }),
            trailing: const Icon(Symbols.chevron_right_rounded),
            onTap: () => context.router.push(const DownloadsRoute()),
          ),
          if (supportsCustomDir)
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.folder_rounded),
              title: Text('settingsDownloadLocation'.tr()),
              subtitle: Text(
                _movingDownloads
                    ? 'settingsDownloadLocationMoving'.tr()
                    : customDir ?? 'settingsDownloadLocationDefault'.tr(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _movingDownloads
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : customDir != null
                  ? TextButton(
                      onPressed: () => _applyLocation(null),
                      child: Text('settingsDownloadLocationReset'.tr()),
                    )
                  : const Icon(Symbols.chevron_right_rounded),
              onTap: _movingDownloads
                  ? null
                  : () => _chooseLocation(
                      current: customDir ?? defaultDir,
                      defaultDir: defaultDir,
                    ),
            ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.cloud_off_rounded),
            title: Text('settingsResponseCache'.tr()),
            subtitle: Text(switch (ref
                .watch(responseCacheTotalsProvider)
                .value) {
              final totals? when totals.count == 0 =>
                'settingsResponseCacheEmpty'.tr(),
              final totals? => 'settingsResponseCacheHeld'.plural(
                totals.count,
                args: ['${totals.count}', formatBytes(totals.bytes)],
              ),
              null => 'settingsResponseCacheEmpty'.tr(),
            }),
            trailing: TextButton(
              onPressed: () => _confirmClearCache(context, ref),
              child: Text('commonClear'.tr()),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseLocation({
    required String? current,
    required String? defaultDir,
  }) async {
    if (!kIsWeb && Platform.isAndroid) {
      final externalDirs = await _androidExternalDownloadDirs();
      if (!mounted) return;
      if (externalDirs.isNotEmpty) {
        final choice = await _showAndroidLocationSheet(
          current: current,
          defaultDir: defaultDir,
          externalDirs: externalDirs,
        );
        if (!mounted || choice == null) return;
        if (choice == _kPickCustomFolderSentinel) {
          final picked = await FilePicker.pickDirectory(
            dialogTitle: 'settingsDownloadLocationChoose'.tr(),
          );
          if (picked == null || !mounted) return;
          await _applyLocation(_directoryPathFromUri(picked));
          return;
        }
        await _applyLocation(choice == _kResetDefaultSentinel ? null : choice);
        return;
      }
    }

    final picked = await FilePicker.pickDirectory(
      dialogTitle: 'settingsDownloadLocationChoose'.tr(),
    );
    if (picked == null || !mounted) return;
    await _applyLocation(_directoryPathFromUri(picked));
  }

  static String _directoryPathFromUri(Uri uri) =>
      uri.scheme == 'file' ? uri.toFilePath() : uri.toString();

  static const _kResetDefaultSentinel = '__default__';
  static const _kPickCustomFolderSentinel = '__custom__';

  Future<List<String>> _androidExternalDownloadDirs() async {
    try {
      final dirs = await getExternalStorageDirectories(
        type: StorageDirectory.music,
      );
      if (dirs == null) return const [];
      return [for (final dir in dirs) p.join(dir.path, kDownloadDirectory)];
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _showAndroidLocationSheet({
    required String? current,
    required String? defaultDir,
    required List<String> externalDirs,
  }) {
    final normalizedCurrent = current == null ? null : p.normalize(current);
    final normalizedDefault = defaultDir == null
        ? null
        : p.normalize(defaultDir);
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.lg,
                0,
                SolSpace.lg,
                SolSpace.sm,
              ),
              child: Text(
                'settingsDownloadLocationChoose'.tr(),
                style: Theme.of(sheetContext).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Symbols.smartphone_rounded),
              title: Text('settingsDownloadLocationDefault'.tr()),
              subtitle: defaultDir == null
                  ? null
                  : Text(
                      defaultDir,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: normalizedCurrent == normalizedDefault
                  ? const Icon(Symbols.check_rounded)
                  : null,
              onTap: () =>
                  Navigator.of(sheetContext).pop(_kResetDefaultSentinel),
            ),
            for (var i = 0; i < externalDirs.length; i++)
              ListTile(
                leading: Icon(
                  i == 0 ? Symbols.storage_rounded : Symbols.sd_storage_rounded,
                ),
                title: Text(
                  i == 0
                      ? 'settingsDownloadLocationExternal'.tr()
                      : 'settingsDownloadLocationSdCard'.tr(),
                ),
                subtitle: Text(
                  externalDirs[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: normalizedCurrent == p.normalize(externalDirs[i])
                    ? const Icon(Symbols.check_rounded)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(externalDirs[i]),
              ),
            ListTile(
              leading: const Icon(Symbols.folder_open_rounded),
              title: Text('settingsDownloadLocationCustom'.tr()),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_kPickCustomFolderSentinel),
            ),
            SizedBox(
              height:
                  solSheetBottomInset(sheetContext, includeSafeArea: false) +
                  SolSpace.sm,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _applyLocation(String? path) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _movingDownloads = true);
    try {
      await ref
          .read(downloadsControllerProvider.notifier)
          .changeDownloadDirectory(path);
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(content: Text('settingsDownloadLocationUpdated'.tr())),
      );
    } catch (error) {
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(content: Text(describeDownloadError(error))),
      );
    } finally {
      if (mounted) {
        setState(() => _movingDownloads = false);
      }
    }
  }

  /// Empties the saved answers. Downloads are untouched: they are the user's
  /// copies, not a cache, and clearing one must not delete the other.
  Future<void> _confirmClearCache(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirmAction(
      context,
      title: 'settingsClearCacheTitle'.tr(),
      message: 'settingsClearCacheMessage'.tr(),
      confirmLabel: 'commonClear'.tr(),
    );
    if (!confirmed) return;
    await ref.read(responseCacheProvider)?.clear();
    // A snapshot is what a launch draws before the network answers, so
    // clearing only the request cache would leave the "saved answers" this
    // button promises to forget still on disk.
    await ref.read(snapshotCacheProvider)?.clear();
    await ref.read(artworkCacheProvider)?.clear();
    ref.invalidate(responseCacheTotalsProvider);
  }
}

/// Backups and the raw database file.
class _DataSection extends ConsumerWidget {
  const _DataSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsSection(
      title: 'settingsSectionData'.tr(),
      child: Column(
        children: [
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.upload_rounded),
            title: Text('settingsExportBackup'.tr()),
            subtitle: Text('settingsExportBackupSubtitle'.tr()),
            onTap: () =>
                ref.read(backupServiceProvider).exportBackupFile(context),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.download_rounded),
            title: Text('settingsImportBackup'.tr()),
            subtitle: Text('settingsImportBackupSubtitle'.tr()),
            onTap: () =>
                ref.read(backupServiceProvider).importBackupFile(context),
          ),
          ListTile(
            contentPadding: _rowPadding,
            leading: const Icon(Symbols.database_rounded),
            title: Text('settingsExportDatabase'.tr()),
            subtitle: Text('settingsExportDatabaseSubtitle'.tr()),
            onTap: () => BackupService.exportRawDatabase(context),
          ),
        ],
      ),
    );
  }
}

/// Where the app says what it is: version, source, credits and licenses.
class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      title: 'settingsSectionAbout'.tr(),
      child: ListTile(
        contentPadding: _rowPadding,
        leading: const Icon(Symbols.info_rounded),
        title: Text('aboutTitle'.tr()),
        subtitle: Text('settingsAboutHint'.tr()),
        trailing: const Icon(Symbols.chevron_right_rounded),
        onTap: () => context.router.push(const AboutRoute()),
      ),
    );
  }
}

/// Where a new release comes from: the channel followed, what is published
/// there, and the check for it.
///
/// Last before About because it is read once in a while, and it belongs beside
/// "which build is this" rather than among playback settings.
class _UpdatesSection extends ConsumerStatefulWidget {
  const _UpdatesSection();

  @override
  ConsumerState<_UpdatesSection> createState() => _UpdatesSectionState();
}

class _UpdatesSectionState extends ConsumerState<_UpdatesSection> {
  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(updateChecksEnabledProvider);
    final channel = ref.watch(updateChannelProvider);
    final feed = ref.watch(releaseFeedProvider);
    final published = feed.isConfigured;
    final channels = ref.watch(releaseChannelsProvider).value ?? const [];
    final channelNames = <String>{
      kDefaultUpdateChannel,
      channel,
      ...channels.map((item) => item.name),
    }.toList();
    final latest = ref.watch(latestReleaseProvider);

    return _SettingsSection(
      title: 'settingsSectionUpdates'.tr(),
      child: Column(
        children: [
          if (!published)
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.science_rounded),
              title: Text('settingsUpdatesUnpublished'.tr()),
              subtitle: Text('settingsUpdatesUnpublishedHint'.tr()),
            )
          else if (channels.isEmpty && latest.value?.release == null)
            // The product exists but has nowhere to publish yet — every
            // new product's state, and a different answer from "this
            // build names no product".
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.rocket_launch_rounded),
              title: Text('settingsUpdatesNoChannels'.tr()),
              subtitle: Text('settingsUpdatesNoChannelsHint'.tr()),
            )
          else ...[
            SwitchListTile(
              contentPadding: _rowPadding,
              secondary: const Icon(Symbols.system_update_rounded),
              value: enabled,
              onChanged: (value) =>
                  ref.read(updateChecksEnabledProvider.notifier).set(value),
              title: Text('settingsUpdatesCheckOnLaunch'.tr()),
              subtitle: Text('settingsUpdatesCheckOnLaunchHint'.tr()),
            ),
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.new_releases_rounded),
              title: Text('settingsUpdatesChannel'.tr()),
              subtitle: Text(
                _channelLabel(channel, channels),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _SettingsDropdown<String>(
                value: channel,
                items: [
                  for (final name in channelNames)
                    DropdownMenuItem(
                      value: name,
                      child: Text(_channelLabel(name, channels)),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  ref.read(updateChannelProvider.notifier).set(value);
                },
              ),
            ),
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.history_rounded),
              title: Text('settingsUpdatesLatest'.tr()),
              subtitle: Text(
                switch (latest) {
                  AsyncData(:final value) => _latestLabel(value),
                  AsyncError() => 'settingsUpdatesLatestFailed'.tr(),
                  _ => 'settingsUpdatesLatestLoading'.tr(),
                },
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: latest.value?.release == null
                  ? null
                  : const Icon(Symbols.chevron_right_rounded),
              onTap: latest.value?.release == null
                  ? null
                  : () => _showRelease(
                      latest.value!.release!,
                      updateAvailable: false,
                    ),
            ),
            ListTile(
              contentPadding: _rowPadding,
              leading: const Icon(Symbols.refresh_rounded),
              title: Text('settingsUpdatesCheckNow'.tr()),
              subtitle: Text('settingsUpdatesCheckNowHint'.tr()),
              onTap: () => _checkNow(channel),
            ),
          ],
        ],
      ),
    );
  }

  /// The newest release, or why there is none to name.
  String _latestLabel(LatestRelease latest) {
    final release = latest.release;
    if (latest.unavailable) return 'settingsUpdatesLatestDisabled'.tr();
    if (latest.failed) return 'settingsUpdatesLatestFailed'.tr();
    if (release == null) return 'settingsUpdatesLatestNone'.tr();
    if (release.name.trim().isEmpty) {
      return 'updatesVersionValue'.tr(args: [release.tagName]);
    }
    return '${release.name}  ·  ${release.tagName}';
  }

  /// The channel's own label when the publisher sent one, else the bare name,
  /// with `stable` always reading as a word rather than a database value.
  String _channelLabel(String name, List<DistributionChannel> channels) {
    if (name == kDefaultUpdateChannel) {
      return 'settingsUpdatesChannelStable'.tr();
    }
    for (final item in channels) {
      if (item.name != name) continue;
      // `Localizations` rather than easy_localization's `context.locale`: the
      // label is a server-supplied string keyed by tag, and this reads the
      // same locale from the widget tree without requiring the plugin's scope.
      final label = item.label(Localizations.localeOf(context).toLanguageTag());
      if (label.trim().isNotEmpty) return label;
    }
    return name;
  }

  /// Asks the feed about the running build and reports the answer.
  ///
  /// Separate from [latestReleaseProvider] because this is the only place
  /// that says "you are current" or "the feed did not answer": a silent
  /// refetch would look like a failed tap.
  Future<void> _checkNow(String channel) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!ref.read(networkStatusProvider)) {
      messenger?.showSnackBar(
        SnackBar(content: Text('settingsUpdatesCheckFailed'.tr())),
      );
      return;
    }
    final target = await ref.read(appTargetProvider.future);
    if (!mounted) return;
    if (target == null) {
      messenger?.showSnackBar(
        SnackBar(content: Text('settingsUpdatesUnavailable'.tr())),
      );
      return;
    }
    final check = await ref
        .read(releaseFeedProvider)
        .check(
          target,
          channel: channel,
          locale: Localizations.localeOf(context).toLanguageTag(),
        );
    if (!mounted) return;
    // The row above the row that was tapped shows what this check found.
    ref.invalidate(latestReleaseProvider);
    if (check == null) {
      messenger?.showSnackBar(
        SnackBar(content: Text('settingsUpdatesCheckFailed'.tr())),
      );
      return;
    }
    if (!check.updateAvailable) {
      messenger?.showSnackBar(
        SnackBar(content: Text('settingsUpdatesUpToDate'.tr())),
      );
      return;
    }
    await ReleaseSheet.show(
      context,
      release: check.release,
      currentVersion: check.currentVersion,
      // Without this the sheet could only offer the release page, even
      // though the feed published a file for exactly this platform.
      artifact: check.release.artifactFor(target.platform, target.architecture),
    );
  }

  /// Opens a release for reading, with the download this platform would take
  /// when the feed published one.
  void _showRelease(
    DistributionReleaseInfo release, {
    required bool updateAvailable,
  }) {
    final target = ref.read(appTargetProvider).value;
    ReleaseSheet.show(
      context,
      release: release,
      currentVersion: target?.version,
      artifact: target == null
          ? null
          : release.artifactFor(target.platform, target.architecture),
      updateAvailable: updateAvailable,
    );
  }
}

/// What the app promises to do with the user's music, said once at the end.
class _StreamsFooter extends StatelessWidget {
  const _StreamsFooter();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.xl,
        SolSpace.xxl,
        SolSpace.xl,
      ),
      child: Text(
        'settingsStreamsFooter'.tr(),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }
}

/// The language picker: a row with a dropdown of the app's locales.
///
/// `savedLocale` is null until the user picks one, and null means "follow the
/// device" — the first entry clears the saved choice back to that, so a later
/// change of system language still moves the app with it.
class _LanguageTile extends StatelessWidget {
  const _LanguageTile();

  /// The names a speaker of each language expects to read, not what the other
  /// locale would call them: a switcher you cannot read is useless.
  static const _names = {'en': 'English', 'zh': '中文'};

  @override
  Widget build(BuildContext context) {
    // The row only means anything under an EasyLocalization ancestor, which
    // every real caller has. Without one (a widget test mounting the page
    // alone) there is nothing to switch, so the row is simply absent rather
    // than crashing the settings page.
    if (EasyLocalization.of(context) == null) return const SizedBox.shrink();
    final saved = context.savedLocale;

    // The value must be one of the dropdown's items, so "follow system" is its
    // own entry rather than the absence of one.
    final current = saved?.languageCode ?? _systemValue;
    final items = {
      _systemValue: 'settingsLanguageSystem'.tr(),
      for (final locale in context.supportedLocales)
        locale.languageCode:
            _names[locale.languageCode] ?? locale.toLanguageTag(),
    };

    return ListTile(
      contentPadding: _rowPadding,
      leading: const Icon(Symbols.translate_rounded),
      title: Text('settingsLanguageLabel'.tr()),
      subtitle: Text('settingsLanguageSubtitle'.tr()),
      trailing: _SettingsDropdown<String>(
        value: items.containsKey(current) ? current : _systemValue,
        items: [
          for (final entry in items.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (language) => _select(context, language),
      ),
    );
  }

  Future<void> _select(BuildContext context, String? language) async {
    if (language == null) return;
    // Read before the first await: the locale change may unmount this context,
    // and both the locale list and the switch have to come from a live one.
    final locales = context.supportedLocales;
    final easy = EasyLocalization.of(context)!;
    if (language == _systemValue) {
      // Reset first, then forget: `resetLocale` goes through `setLocale`,
      // which writes the choice back, so deleting before it would be undone.
      await easy.resetLocale();
      await easy.deleteSaveLocale();
      return;
    }
    await easy.setLocale(
      locales.firstWhere((locale) => locale.languageCode == language),
    );
  }
}

/// The dropdown value that means "no saved locale": follow the device.
///
/// Deliberately not the empty string: [DropdownButton] reads `''` as "nothing
/// selected" and then never calls `onChanged`, so picking it would be a no-op.
const _systemValue = 'system';

/// One account's own line in the libraries list: who is signed in, and how
/// many tracks the account holds.
///
/// Only an account-backed source answers a digest at all; a server's rows are
/// the app's, not the server's, so its row never grows this line. Only a
/// digest with a count is listed (`LibraryDigests` drops the empty ones), so
/// the count is here whenever the line is.
String _describeDigest(LibraryDigest digest) => [
  'libraryAccountLabel'.tr(),
  'libraryDigestTracks'.tr(args: ['${digest.libraryTracks}']),
].join(' · ');

/// One sentence about the local library: how many songs it knows, and how many
/// of them only a removed server could play.
String _describeLibrary(({int tracks, int orphaned}) stats) {
  if (stats.tracks == 0) {
    return 'settingsLibraryEmpty'.tr();
  }
  if (stats.orphaned == 0) {
    return 'settingsLibraryKnown'.plural(stats.tracks);
  }
  return 'settingsLibraryOrphaned'.plural(
    stats.tracks,
    args: ['${stats.tracks}', '${stats.orphaned}'],
  );
}

/// The preference that makes one library the copy playback looks for first.
///
/// The list is every source that can stream — the local library included,
/// which is what "always prefer my own files" means — plus an entry that keeps
/// the old rule: each track plays from the library it came from, and another
/// copy is only a fallback. A source the preference names is asked for the
/// recording before its own library is (see `Playback._openCurrent`).
class _PreferredSourceTile extends ConsumerWidget {
  const _PreferredSourceTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(librarySourcesWithLocalProvider);
    final preferred = ref.watch(preferredPlaybackSourceProvider);
    // The value must be one of the dropdown's items, so "the track's own
    // library" is its own entry rather than the absence of one — and a saved
    // library that was since disconnected falls back to it instead of showing
    // an item that no longer exists.
    final current = sources.any((source) => source.id == preferred)
        ? preferred!
        : _rowSourceValue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: _rowPadding,
          leading: const Icon(Symbols.play_circle_rounded),
          title: Text('settingsPreferredSourceLabel'.tr()),
          subtitle: Text('settingsPreferredSourceSubtitle'.tr()),
        ),
        // The dropdown gets a row of its own: library names are the user's,
        // and a trailing one would either clip them or squeeze the sentence
        // beside it.
        Padding(
          padding: _indentedRowPadding,
          child: _SettingsDropdown<String>(
            value: current,
            isExpanded: true,
            items: [
              DropdownMenuItem(
                value: _rowSourceValue,
                child: Text('settingsPreferredSourceNone'.tr()),
              ),
              for (final source in sources)
                DropdownMenuItem(
                  value: source.id,
                  child: Text(
                    source.displayName,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => ref
                .read(preferredPlaybackSourceProvider.notifier)
                .set(value == null || value == _rowSourceValue ? null : value),
          ),
        ),
      ],
    );
  }
}

/// The dropdown value that means "play from the track's own library".
///
/// Not the empty string: [DropdownButton] reads `''` as "nothing selected",
/// and not null, for the same reason `_systemValue` is a word of its own.
const _rowSourceValue = 'row';
