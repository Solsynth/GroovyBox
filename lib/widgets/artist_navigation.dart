import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/local_library.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/track_identity.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the artist page for a song or album credit.
///
/// When [artistName] names a single act, navigates straight to [ArtistDetailRoute].
/// When it credits multiple artists (e.g. `"周杰伦 & 费玉清"` or `"A / B"`), opens
/// a picker so the listener can choose which artist's page to view — and passes
/// the individual name rather than the joined string so bio/portrait lookup
/// resolves cleanly.
Future<void> openArtistFromCredit(
  BuildContext context, {
  required String sourceId,
  required String? artistId,
  required String? artistName,
}) async {
  final names = splitArtistNames(artistName);
  if (names.length <= 1) {
    if (artistId == null) return;
    await context.router.push(
      ArtistDetailRoute(
        sourceId: sourceId,
        artistId: artistId,
        artistName: names.firstOrNull ?? artistName,
      ),
    );
    return;
  }

  final pickedIndex = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.xl,
                0,
                SolSpace.xl,
                SolSpace.sm,
              ),
              child: Text(
                'playerGoToArtist'.tr(),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (var i = 0; i < names.length; i++)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: SolSpace.xl,
                ),
                leading: const Icon(Symbols.person_rounded),
                title: Text(names[i]),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(sheetContext).pop(i),
              ),
            const SizedBox(height: SolSpace.md),
          ],
        ),
      );
    },
  );
  if (pickedIndex == null || !context.mounted) return;

  final pickedName = names[pickedIndex];
  final container = ProviderScope.containerOf(context, listen: false);
  final source = container.read(librarySourceByIdProvider)[sourceId];

  // Local library keys artists by their lowercase individual name.
  if (source is LocalLibrarySource) {
    await context.router.push(
      ArtistDetailRoute(
        sourceId: sourceId,
        artistId: pickedName.toLowerCase(),
        artistName: pickedName,
      ),
    );
    return;
  }

  // Primary artist already has its native id on the track/album.
  if (pickedIndex == 0 && artistId != null) {
    await context.router.push(
      ArtistDetailRoute(
        sourceId: sourceId,
        artistId: artistId,
        artistName: pickedName,
      ),
    );
    return;
  }

  // Secondary artist on a remote provider: resolve its native id on the same
  // source first, then across any connected library.
  LibraryArtist? match;
  final needle = pickedName.toLowerCase();
  if (source != null) {
    try {
      final groups = await source.searchGroups(pickedName, limit: 10);
      match = _bestArtistMatch(groups.artists, needle);
    } catch (_) {}
  }
  if (match == null) {
    try {
      final groups = await container
          .read(libraryAggregatorProvider)
          .searchGroups(pickedName, limit: 10);
      match = _bestArtistMatch(groups.artists, needle);
    } catch (_) {}
  }
  if (!context.mounted) return;

  if (match != null) {
    await context.router.push(
      ArtistDetailRoute(
        sourceId: match.sourceId,
        artistId: match.id,
        artistName: match.name,
      ),
    );
    return;
  }

  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text('artistsRecordUnavailable'.tr())),
  );
}

LibraryArtist? _bestArtistMatch(List<LibraryArtist> artists, String needle) {
  for (final artist in artists) {
    if (artist.name.trim().toLowerCase() == needle) return artist;
  }
  return artists.firstOrNull;
}
