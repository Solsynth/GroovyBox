import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/pulsar/metadata.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The fleet's knowledge of one artist or album, as a single liner-note block:
/// what the record is, what it says about itself, and where to read more.
///
/// Facts, prose and links used to be three sibling widgets with three gutters
/// and two headers, which read as three unrelated notes. They are one thing,
/// so they share one card and one rhythm: a compact dateline of facts, the
/// prose beneath it, and a quiet footer carrying the source and the outward
/// links. The article the prose was drawn from is not drawn twice.
class EntityOverview extends StatelessWidget {
  final PulsarEntityMetadata metadata;

  /// What the block is called: "About this album" on an album, "About" on an
  /// artist.
  final String? title;

  /// The hero above may already state the release year or the act's lifespan;
  /// repeating them here would read as two records of the same fact.
  final bool showReleaseYear;
  final bool showLifespan;

  const EntityOverview({
    super.key,
    required this.metadata,
    this.title,
    this.showReleaseYear = true,
    this.showLifespan = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final prose = metadata.prose;
    final source = metadata.proseSource;
    final links = _links();

    // Attributes a reader scans read as one line — "Album · Japan · 1973 ·
    // 1.2M plays" — while genres stay pills, because they are tags rather
    // than a description of the record.
    final dateline =
        [
              metadata.artist?.type,
              metadata.origin,
              if (showReleaseYear) metadata.releaseDate?.split('-').first,
              if (showLifespan) metadata.lifespan,
              if (metadata.scrobbleCount > 0)
                'entityPlays'.plural(metadata.scrobbleCount),
            ]
            .whereType<String>()
            .map((fact) => fact.trim())
            .where((fact) {
              return fact.isNotEmpty;
            })
            .join('  ·  ');
    final genres = metadata.genres.take(4).toList();

    final hasFacts = dateline.isNotEmpty || genres.isNotEmpty;
    final hasFooter = source != null || links.isNotEmpty;

    if (prose == null && !hasFacts && !hasFooter) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title ?? 'entityAbout'.tr()),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xxl,
            0,
            SolSpace.xxl,
            SolSpace.sm,
          ),
          child: IslandCard(
            padding: const EdgeInsets.all(SolSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasFacts)
                  Wrap(
                    spacing: SolSpace.sm,
                    runSpacing: SolSpace.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (dateline.isNotEmpty)
                        Text(
                          dateline,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            letterSpacing: 0.1,
                          ),
                        ),
                      for (final genre in genres) _FactPill(label: genre),
                    ],
                  ),
                if (prose != null) ...[
                  if (hasFacts) const SizedBox(height: SolSpace.lg),
                  // A liner note is read, not skimmed: cap the measure so a
                  // wide window does not turn a paragraph into a long line.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Text(
                      prose,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
                if (hasFooter) ...[
                  if (hasFacts || prose != null)
                    const SizedBox(height: SolSpace.lg),
                  Wrap(
                    spacing: SolSpace.sm,
                    runSpacing: SolSpace.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (source != null)
                        Padding(
                          padding: const EdgeInsets.only(right: SolSpace.xs),
                          child: Text(
                            'entityProseSource'.tr(args: [source]),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.72,
                              ),
                            ),
                          ),
                        ),
                      for (final link in links)
                        _LinkButton(label: _labelOf(link), url: link.url),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Every outward link once: the record's own list, plus the article the
  /// prose was drawn from when the list did not carry it.
  List<PulsarExternalLink> _links() {
    final links = <PulsarExternalLink>[];
    final seen = <String>{};
    for (final link in metadata.externalLinks) {
      final url = link.url.trim();
      if (url.isEmpty || !seen.add(url)) continue;
      links.add(link);
    }
    final article = metadata.wikipedia;
    final url = article?.url.trim() ?? '';
    if (article != null && url.isNotEmpty && seen.add(url)) {
      links.add(article);
    }
    return links;
  }

  /// A link's own label, falling back to its platform and finally its URL so
  /// a row never renders as an empty pill.
  static String _labelOf(PulsarExternalLink link) {
    final label = link.label.trim();
    if (label.isNotEmpty) return label;
    final platform = link.platform.trim();
    return platform.isNotEmpty ? platform : link.url;
  }
}

/// A genre, as a quiet tag on the overview's dateline.
class _FactPill extends StatelessWidget {
  final String label;

  const _FactPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(SolRadius.chip),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SolSpace.sm + 2,
          vertical: SolSpace.xs + 1,
        ),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 12,
            color: colorScheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

/// One external link — MusicBrainz, Wikipedia, the artist's own site — as a
/// small tonal pill so it reads as a destination rather than another fact.
class _LinkButton extends StatelessWidget {
  final String label;
  final String url;

  const _LinkButton({required this.label, required this.url});

  @override
  Widget build(BuildContext context) {
    if (url.trim().isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return TextButton.icon(
      onPressed: () =>
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      icon: Icon(
        Symbols.open_in_new_rounded,
        size: 15,
        color: colorScheme.onSurfaceVariant,
      ),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.onSurface,
        backgroundColor: colorScheme.surfaceContainerHigh,
        textStyle: theme.textTheme.labelMedium?.copyWith(fontSize: 12),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.sm + 2),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SolRadius.chip),
        ),
      ),
    );
  }
}
