import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/playlist_picker.dart';
import 'package:groovy_box/widgets/track_selection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Batch actions shared by the playlist-like pages: add the ticked tracks to
/// another playlist, download them, and report the outcome.

/// Puts [songs] into another playlist, ends selection on success, and reports
/// both the count and any server failure.
Future<void> addSelectedSongsToPlaylist(
  BuildContext context,
  TrackSelection selection,
  List<LibrarySong> songs,
) async {
  if (songs.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final result = await addTracksToPlaylist(context, songs: songs);
    if (result == null) return;
    selection.end();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'playlistSelectionAdded'.plural(result.added, args: [result.name]),
        ),
      ),
    );
  } catch (error) {
    messenger?.showSnackBar(
      SnackBar(content: Text(describeServerError(error))),
    );
  }
}

/// Downloads [songs] to this device and reports how many were added.
Future<void> downloadSongsWithFeedback(
  BuildContext context,
  WidgetRef ref,
  Iterable<LibrarySong> songs,
) async {
  final downloadable = [
    for (final song in songs)
      if (!song.isRadio) song,
  ];
  if (downloadable.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final added = await ref
      .read(downloadsControllerProvider.notifier)
      .downloadAll(downloadable);
  if (!context.mounted) return;
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        added == 0
            ? 'downloadsNothingNew'.tr()
            : 'downloadsAdded'.plural(added),
      ),
    ),
  );
}
