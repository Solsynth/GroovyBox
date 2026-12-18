import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Shared layout for the bottom sheets that search for another copy of a
/// track, album or artist: title, comparison card, search field, source
/// filter and result list.

/// Orders [sourceIds] by the user's library order, appending unknown ids.
List<String> orderedSourceIds(
  Iterable<String> sourceIds,
  Map<String, LibrarySource> sources,
) {
  final present = sourceIds.toSet();
  return [
    for (final id in sources.keys)
      if (present.contains(id)) id,
    for (final id in present)
      if (!sources.containsKey(id)) id,
  ];
}

/// Formats a candidate's duration and its delta against [referenceSeconds].
String? matchDurationTrailing(Duration candidate, {int? referenceSeconds}) {
  if (candidate == Duration.zero) return null;
  final formatted = formatDuration(candidate);
  if (referenceSeconds == null || referenceSeconds <= 0) return formatted;
  final delta = candidate.inSeconds - referenceSeconds;
  if (delta.abs() <= 1) return formatted;
  final sign = delta > 0 ? '+' : '';
  return '$formatted ($sign${delta}s)';
}

class MatchSearchField extends StatelessWidget {
  const MatchSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    this.onClear,
    this.showSubmitButton = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  /// When null, clearing the field submits an empty query.
  final VoidCallback? onClear;
  final bool showSubmitButton;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showClear = controller.text.isNotEmpty;
    final suffix = showClear || showSubmitButton
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showClear)
                IconButton(
                  icon: const Icon(Symbols.close_rounded, size: 18),
                  onPressed:
                      onClear ??
                      () {
                        controller.clear();
                        onSubmitted('');
                      },
                ),
              if (showSubmitButton)
                IconButton(
                  icon: const Icon(Symbols.arrow_forward_rounded, size: 18),
                  onPressed: () => onSubmitted(controller.text),
                ),
            ],
          )
        : null;
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: 'favouriteMatchSearchHint'.tr(),
        prefixIcon: const Icon(Symbols.search_rounded, size: 20),
        suffixIcon: suffix,
        isDense: true,
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SolRadius.md),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class MatchSheetScaffold extends StatelessWidget {
  const MatchSheetScaffold({
    super.key,
    required this.title,
    required this.hasOverride,
    required this.onReset,
    required this.comparison,
    required this.searchField,
    required this.loading,
    required this.error,
    required this.isEmpty,
    required this.emptyText,
    required this.resultsList,
    this.sourceFilter,
    this.footer,
  });

  final String title;
  final bool hasOverride;
  final VoidCallback onReset;
  final Widget comparison;
  final Widget searchField;
  final Widget? sourceFilter;
  final bool loading;
  final Object? error;
  final bool isEmpty;
  final String emptyText;
  final Widget resultsList;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            0,
            SolSpace.lg,
            SolSpace.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hasOverride)
                TextButton(
                  onPressed: onReset,
                  child: Text('favouriteMatchReset'.tr()),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: comparison,
        ),
        const SizedBox(height: SolSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: searchField,
        ),
        const SizedBox(height: SolSpace.sm),
        ?sourceFilter,
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? EmptyState(
                  compact: true,
                  icon: Symbols.error_rounded,
                  title: 'versionsFailedTitle'.tr(),
                  message: describeServerError(error!),
                )
              : isEmpty
              ? EmptyState(
                  compact: true,
                  icon: Symbols.search_off_rounded,
                  title: emptyText,
                  message: '',
                )
              : resultsList,
        ),
        ?footer,
      ],
    );
  }
}

class ComparisonCard extends StatelessWidget {
  const ComparisonCard({
    super.key,
    required this.reference,
    this.current,
    this.unmatchedText,
    this.unmatchedIsWarning = true,
  });

  final Widget reference;
  final Widget? current;
  final String? unmatchedText;
  final bool unmatchedIsWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final showSecond = current != null || unmatchedText != null;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(SolRadius.md),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.all(SolSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          reference,
          if (showSecond)
            Divider(
              height: SolSpace.lg,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          if (current != null)
            current!
          else if (unmatchedText != null)
            Row(
              children: [
                Icon(
                  unmatchedIsWarning
                      ? Symbols.warning_rounded
                      : Symbols.check_circle_rounded,
                  size: 18,
                  color: unmatchedIsWarning
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: SolSpace.sm),
                Expanded(
                  child: Text(
                    unmatchedText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: unmatchedIsWarning
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class ComparisonSection extends StatelessWidget {
  const ComparisonSection({
    super.key,
    required this.label,
    required this.title,
    required this.subtitle,
    required this.artwork,
  });

  final String label;
  final String title;
  final String subtitle;
  final Widget artwork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: SolSpace.xs),
        Row(
          children: [
            artwork,
            const SizedBox(width: SolSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class MiniArtwork extends StatelessWidget {
  const MiniArtwork({
    super.key,
    this.sourceId,
    this.artId,
    this.artworkUrl,
    required this.fallbackIcon,
    this.circular = false,
  });

  final String? sourceId;
  final String? artId;
  final String? artworkUrl;
  final IconData fallbackIcon;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = circular ? 18.0 : SolRadius.xs;
    if (artId != null && artId!.isNotEmpty) {
      return LibraryArtwork(
        sourceId: sourceId,
        artId: artId,
        size: 36,
        radius: radius,
        fallbackIcon: fallbackIcon,
      );
    }
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: Icon(fallbackIcon, size: 18, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: 36,
        child: artworkUrl == null || artworkUrl!.isEmpty
            ? fallback
            : CachedNetworkImage(
                url: artworkUrl!,
                size: 36,
                fit: BoxFit.cover,
                placeholder: fallback,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
