import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/library_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Horizontal chip bar (`[All] [Apple Music] [YouTube Music] ...`) for quickly
/// filtering candidate tracks by connected media library source.
class SourceFilterBar extends StatelessWidget {
  const SourceFilterBar({
    super.key,
    required this.sourceIds,
    required this.sources,
    required this.selectedSourceId,
    required this.onSelected,
  });

  final List<String> sourceIds;
  final Map<String, LibrarySource> sources;
  final String? selectedSourceId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (sourceIds.length < 2) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final effectiveSelected =
        selectedSourceId != null && sourceIds.contains(selectedSourceId)
        ? selectedSourceId
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: SolSpace.xs),
      child: SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          itemCount: sourceIds.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: SolSpace.sm),
          itemBuilder: (context, index) {
            if (index == 0) {
              final active = effectiveSelected == null;
              return ChoiceChip(
                selected: active,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                shape: const StadiumBorder(),
                label: Text('libraryFilterAll'.tr()),
                onSelected: (_) => onSelected(null),
              );
            }
            final id = sourceIds[index - 1];
            final source = sources[id];
            final active = effectiveSelected == id;
            return ChoiceChip(
              selected: active,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
              avatar: source == null
                  ? null
                  : LibraryIcon(
                      asset: source.iconAsset,
                      svg: source.iconSvg,
                      fallback: source.kind.mark ?? Symbols.cloud_rounded,
                      size: 15,
                      color: active
                          ? scheme.onSecondaryContainer
                          : scheme.onSurfaceVariant,
                    ),
              label: Text(source?.displayName ?? id),
              onSelected: (_) => onSelected(id),
            );
          },
        ),
      ),
    );
  }
}
