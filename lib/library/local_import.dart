/// Bringing files the user already owns into the library.
///
/// Import is a *copy*: the picked file is streamed into the app's own support
/// directory, so the song keeps playing when the original folder is moved,
/// renamed, unmounted or deleted. Tags are read from the copy, a cover is
/// extracted next to it, and the song is adopted under the same canonical track
/// a server's copy of it would get — so lyrics and play history survive a
/// switch of where a song comes from.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:auto_route/auto_route.dart';
import 'package:drift/drift.dart' show Value;
import 'package:groovy_box/data/local/library_database.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/router.gr.dart';
import 'catalog.dart';
import 'local_library.dart';
import 'lyrics.dart';
import 'lyrics_store.dart';
import 'models.dart';
import 'providers.dart';
import 'source.dart';
import 'store.dart';

part 'local_import.g.dart';

/// The default root for local libraries kept in app storage, under the app's
/// support directory. A library created here gets its own subfolder.
const kLocalMusicDirectory = 'local_music';
const kLocalArtDirectory = 'art';

/// Holds picked files that arrive without a path until they are copied in.
const kLocalStagingDirectory = 'staging';

/// The audio files the picker offers, without leading dots.
final List<String> kImportableExtensions = [
  for (final extension in supportedFileExtensions)
    extension.replaceFirst('.', ''),
];

/// What one import run did, in the words the UI reports.
class LocalImportResult {
  final int imported;
  final int skipped;

  /// One message per file that could not be imported, already naming it.
  final List<String> failures;

  const LocalImportResult({
    this.imported = 0,
    this.skipped = 0,
    this.failures = const [],
  });
}

/// What one reindex pass over a Local Files library found.
class LocalRescanResult {
  /// Files the library's folder holds, including ones whose tags could not be
  /// read: those keep the row they already had.
  final int scanned;

  /// Files newly discovered in the folder.
  final int added;

  /// Existing rows whose metadata was read again.
  final int updated;

  /// Rows dropped because their file is no longer in the folder.
  final int removed;

  /// One message per file that could not be read, already naming it.
  final List<String> failures;

  const LocalRescanResult({
    this.scanned = 0,
    this.added = 0,
    this.updated = 0,
    this.removed = 0,
    this.failures = const [],
  });
}

/// Copies picked audio files into one Local Files library, reads their tags and
/// adopts them.
class LocalImportService {
  LocalImportService({
    required this.database,
    required this.directory,
    required this.lyrics,
    required this.onImported,
    this.sourceId = kLocalSourceId,
  });

  /// Null when the local database could not be opened: importing would copy
  /// files nothing could remember, so the caller refuses first.
  final LibraryDatabase? database;

  /// The catalog over [database]; null exactly when [database] is.
  late final LibraryCatalog? catalog = database == null
      ? null
      : LibraryCatalog(database!);

  /// Absolute path of the library's folder; song ids are relative to it.
  final String directory;

  /// The Local Files library these files belong to.
  final String sourceId;

  final LyricsStore? lyrics;

  /// Called once after a run that added anything, so cached reads rebuild.
  final void Function() onImported;

  /// Opens the picker and imports whatever the user chose.
  ///
  /// Picked files arrive as bytes or as a temporary copy, depending on the
  /// platform; both are read into a local path here, because the copy into the
  /// library is the same either way.
  Future<LocalImportResult> pickAndImport() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'localImportPickTitle'.tr(),
      type: FileType.custom,
      allowedExtensions: kImportableExtensions,
    );
    if (picked.isEmpty) return const LocalImportResult();

    final staging = await Directory(p.join(directory, kLocalStagingDirectory))
        .create(recursive: true);
    final sources = <File>[];
    try {
      for (final file in picked) {
        final path = file.path;
        if (path != null) {
          sources.add(File(path));
          continue;
        }
        // A platform that hands over bytes without a path (web, some Android
        // providers): keep them just long enough to copy them in.
        final staged = File(p.join(staging.path, _safeFileName(file.name)));
        await staged.writeAsBytes(await file.readAsBytes(), flush: true);
        sources.add(staged);
      }
      return await importFiles(sources);
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  /// Copies and adopts [files]. One bad file does not stop the rest.
  Future<LocalImportResult> importFiles(Iterable<File> files) async {
    if (catalog == null) {
      return LocalImportResult(failures: ['localImportUnavailable'.tr()]);
    }
    await Directory(directory).create(recursive: true);

    var imported = 0;
    var skipped = 0;
    final failures = <String>[];

    for (final source in files) {
      try {
        if (await _importOne(source)) {
          imported++;
        } else {
          skipped++;
        }
      } catch (error) {
        debugPrint('[Import] ${source.path}: $error');
        failures.add(
          'localImportFailedFile'.tr(args: [p.basename(source.path), '$error']),
        );
      }
    }

    if (imported > 0) onImported();
    return LocalImportResult(
      imported: imported,
      skipped: skipped,
      failures: failures,
    );
  }

  /// Reads the library's folder again and rebuilds its index from what is
  /// actually there.
  ///
  /// Import copies files in and records them once; this is the other half, for
  /// the states that happen afterwards: a file removed outside the app, tags
  /// edited by another program, a row left behind by a failed import, or a
  /// database that lost a link. Files are not moved or copied here — the
  /// folder is authoritative — and a file whose tags cannot be read keeps the
  /// row it already had rather than disappearing from the library.
  Future<LocalRescanResult> rescan() async {
    final catalog = this.catalog;
    final database = this.database;
    if (catalog == null || database == null) {
      return LocalRescanResult(failures: ['localImportUnavailable'.tr()]);
    }

    final root = Directory(directory);
    if (!await root.exists()) {
      return LocalRescanResult(
        failures: [
          'localReindexFolderMissing'.tr(args: [directory]),
        ],
      );
    }

    final existing = {
      for (final row in await database.localFileRows(sourceId)) row.path: row,
    };
    final seen = <String>{};
    final failures = <String>[];
    var scanned = 0;
    var added = 0;
    var updated = 0;

    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final relative = p.relative(entity.path, from: directory);
      if (_isMaintenancePath(relative)) continue;
      final extension = p
          .extension(relative)
          .replaceFirst('.', '')
          .toLowerCase();
      if (!kImportableExtensions.contains(extension)) continue;

      // Counted as seen before it is read: a file that is still on disk must
      // not lose its row because its tags happened to be unreadable this time.
      seen.add(relative);
      scanned++;
      try {
        final previous = existing[relative];
        final metadata = await _readTags(entity);
        final artPath = await _writeCover(entity, metadata);
        final tags = _TaggedFile.of(
          fallbackTitle: p.basenameWithoutExtension(entity.path),
          metadata: metadata,
          artPath: artPath,
        );
        final stat = await entity.stat();
        final trackId = await catalog.adopt(tags.song(relative, sourceId));
        await database.upsertLocalFile(
          tags.fileRow(
            sourceId: sourceId,
            path: relative,
            sizeBytes: stat.size,
            addedAt: previous?.addedAt ?? stat.modified,
          ),
        );
        if (previous == null) {
          added++;
        } else {
          updated++;
        }

        final lyricSheet = tags.lyrics;
        if (lyricSheet != null && !lyricSheet.isEmpty) {
          // A hand-picked lyric is the user's answer, not the file's; a rescan
          // repairs missing or file-owned copies without overwriting that
          // choice.
          final stored = await lyrics?.read(trackId);
          if (stored == null ||
              stored.origin == LyricsOrigin.none ||
              stored.origin == LyricsOrigin.file) {
            await lyrics?.write(trackId, lyricSheet, origin: LyricsOrigin.file);
          }
        }
      } catch (error) {
        debugPrint('[Import] Rescan of $relative: $error');
        failures.add(
          'localImportFailedFile'.tr(args: [p.basename(relative), '$error']),
        );
      }
    }

    // Anything the folder no longer holds is no longer part of this library.
    // `seen` includes unreadable files, so a transient tag failure cannot
    // delete a song that is still there.
    final removedPaths = [
      for (final path in existing.keys)
        if (!seen.contains(path)) path,
    ];
    final removed = await database.removeLocalFiles(sourceId, removedPaths);
    // A link without a row can be left by an older failed import; the folder
    // is a complete answer, so links it did not name are stale too.
    await database.pruneLinks(sourceId, seen);

    if (added > 0 || updated > 0 || removed > 0) onImported();
    return LocalRescanResult(
      scanned: scanned,
      added: added,
      updated: updated,
      removed: removed,
      failures: failures,
    );
  }

  /// A path that belongs to the library's own bookkeeping rather than its
  /// music: extracted covers and staging copies.
  ///
  /// Hidden files are not skipped: a user's folder may legitimately hold one,
  /// and a file the importer copied in must not lose its row just because its
  /// name begins with a dot.
  static bool _isMaintenancePath(String relative) {
    final parts = p.split(relative);
    if (parts.isEmpty) return true;
    return parts.any(
      (part) => part == kLocalArtDirectory || part == kLocalStagingDirectory,
    );
  }

  /// Copies one file and adopts it. Returns false when an identical copy had
  /// already been imported, in which case its existing row is refreshed.
  Future<bool> _importOne(File source) async {
    final (target, isNew) = await _destinationFor(source);
    if (isNew) await _copyInto(source, target);

    final metadata = await _readTags(target);
    final artPath = await _writeCover(target, metadata);
    final tags = _TaggedFile.of(
      fallbackTitle: p.basenameWithoutExtension(target.path),
      metadata: metadata,
      artPath: artPath,
    );
    final songId = p.relative(target.path, from: directory);

    final trackId = await catalog!.adopt(tags.song(songId, sourceId));

    // The source answers from this row, not from the canonical track: a file
    // is playable exactly as long as its own copy exists.
    await database!.upsertLocalFile(
      tags.fileRow(
        sourceId: sourceId,
        path: songId,
        sizeBytes: await target.length(),
        addedAt: DateTime.now(),
      ),
    );

    final lyricSheet = tags.lyrics;
    if (lyricSheet != null && !lyricSheet.isEmpty) {
      await lyrics?.write(trackId, lyricSheet, origin: LyricsOrigin.file);
    }
    return isNew;
  }

  /// The file's place in the import directory, and whether it still has to be
  /// copied there.
  Future<(File, bool)> _destinationFor(File source) async {
    final name = _safeFileName(p.basename(source.path));
    final direct = File(p.join(directory, name));
    final size = await source.length();
    if (!await direct.exists()) return (direct, true);

    // The source *is* the copy: the user picked a file already imported (its
    // own path is inside the library, or a staging copy of it). Nothing to do.
    if (source.absolute.path == direct.absolute.path) return (direct, false);

    // Same name and same length: this file was imported before. Re-reading
    // its tags is enough; copying it again would only duplicate bytes.
    if (await direct.length() == size) return (direct, false);

    // A different file that happens to share a name: keep both, never
    // overwrite one song with another.
    final base = p.basenameWithoutExtension(name);
    final extension = p.extension(name);
    for (var index = 2; index < 1000; index++) {
      final candidate = File(p.join(directory, '$base ($index)$extension'));
      if (!await candidate.exists()) return (candidate, true);
    }
    final stamped = DateTime.now().millisecondsSinceEpoch;
    return (File(p.join(directory, '$base-$stamped$extension')), true);
  }

  /// Streams the picked bytes into the app's own directory.
  Future<void> _copyInto(File source, File target) async {
    final sink = target.openWrite();
    try {
      await sink.addStream(source.openRead());
      await sink.flush();
    } catch (error) {
      if (await target.exists()) await target.delete();
      rethrow;
    } finally {
      await sink.close();
    }
  }

  /// Tag reading is file-format work with a real allocation cost, so it runs
  /// off the UI isolate. A file with no readable tags is not an error: its
  /// file name is used instead.
  Future<AudioMetadata?> _readTags(File file) async {
    try {
      return await Isolate.run(() => readMetadata(file, getImage: true));
    } catch (error) {
      debugPrint('[Import] No tags in ${file.path}: $error');
      return null;
    }
  }

  /// Writes the embedded cover beside the imports. Tracks sharing a cover
  /// reuse one file, so an album stores one image.
  Future<String?> _writeCover(File file, AudioMetadata? metadata) async {
    final pictures = metadata?.pictures ?? const <Picture>[];
    if (pictures.isEmpty || pictures.first.bytes.isEmpty) return null;
    final picture = pictures.first;

    final artDirectory = Directory(p.join(directory, kLocalArtDirectory));
    await artDirectory.create(recursive: true);
    final extension = switch (picture.mimetype) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      _ => 'jpg',
    };
    final name = '${p.basenameWithoutExtension(file.path)}.$extension';
    final target = File(p.join(artDirectory.path, name));
    if (!await target.exists()) {
      await target.writeAsBytes(picture.bytes, flush: true);
    }
    return p.relative(target.path, from: directory);
  }
}

/// Whether this platform lets a Local Files library live in a folder the user
/// chooses.
///
/// iOS and macOS keep the library in the app's sandbox, where a picked folder's
/// access does not survive a relaunch without security-scoped bookmarks; web
/// has no filesystem. Android, Linux and Windows expose a real path the app can
/// copy into.
bool get supportsCustomLocalLibraryDirectory =>
    !kIsWeb && (Platform.isAndroid || Platform.isLinux || Platform.isWindows);

/// Opens the folder picker, or returns null when this platform keeps local
/// libraries in app storage.
Future<String?> chooseLocalLibraryDirectory() async {
  if (!supportsCustomLocalLibraryDirectory) return null;
  try {
    // `getDirectoryPath` rather than `pickDirectory`: a library copies with
    // dart:io, and Android's SAF tree URI is not a path `File` can write
    // through, while this returns the real folder when the picker exposes one.
    // ignore: deprecated_member_use
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: 'localLibraryChooseFolder'.tr(),
    );
    final trimmed = path?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  } catch (error) {
    debugPrint('[Library] Could not choose a local folder: $error');
    return null;
  }
}

/// Creates the folder for a local library kept in app storage.
///
/// Each library gets its own subfolder under [kLocalMusicDirectory], so several
/// app-storage libraries can coexist without mixing their files.
Future<String> internalLocalLibraryDirectory(
  String sourceId, {
  String? root,
}) async {
  final base = root ?? await localMusicDirectory();
  final directory = Directory(p.join(base, sourceId));
  await directory.create(recursive: true);
  return directory.path;
}

/// Builds the stored connection for a new Local Files library.
///
/// [directory] is the folder the user chose; null means app storage. [root] is
/// the app-storage root injected by `main`, used when there is no chosen
/// folder.
Future<SourceConfig> createLocalLibraryConfig({
  required String sourceId,
  String? directory,
  String? root,
}) async {
  final chosen = directory?.trim();
  final path = chosen == null || chosen.isEmpty
      ? await internalLocalLibraryDirectory(sourceId, root: root)
      : chosen;
  await Directory(path).create(recursive: true);
  final name = chosen == null || chosen.isEmpty ? '' : p.basename(path).trim();
  return SourceConfig(
    id: sourceId,
    kind: LibraryKind.local,
    baseUrl: path,
    displayName: name,
  );
}

/// One service per Local Files library, so concurrent imports into the same
/// library share one folder. Null when that library no longer exists.
@Riverpod(keepAlive: true)
Future<LocalImportService?> localImportService(Ref ref, String sourceId) async {
  final config = ref
      .watch(sourceStoreProvider)
      .where(
        (config) => config.id == sourceId && config.kind == LibraryKind.local,
      )
      .firstOrNull;
  if (config == null) return null;
  return LocalImportService(
    database: ref.watch(libraryDatabaseProvider),
    directory: config.baseUrl,
    sourceId: config.id,
    lyrics: ref.watch(lyricsStoreProvider),
    onImported: () {
      ref.invalidate(recentAlbumsProvider);
      ref.invalidate(randomSongsProvider);
      ref.invalidate(playlistsProvider);
      ref.invalidate(libraryStatsProvider);
    },
  );
}

/// Adds songs to a Local Files library, asking which one when there are
/// several, and pointing at setup when there is none yet.
///
/// One entry point for both places that offer it — the browse page's nudge and
/// the settings row — so the copy the user reads and the busy state they see
/// cannot drift between them.
Future<void> importMusicFiles(BuildContext context, WidgetRef ref) async {
  final locals = [
    for (final config in ref.read(sourceStoreProvider))
      if (config.kind == LibraryKind.local) config,
  ];
  if (locals.isEmpty) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('localImportNoLibrary'.tr()),
          action: SnackBarAction(
            label: 'settingsAddLibrary'.tr(),
            onPressed: () => context.router.push(const SetupRoute()),
          ),
        ),
      );
    return;
  }
  final target = locals.length == 1
      ? locals.single
      : await _chooseLocalLibrary(context, locals);
  if (target == null || !context.mounted) return;
  await importMusicFilesInto(context, ref, target.id);
}

/// Adds songs to one specific Local Files library, from its own page.
Future<void> importMusicFilesInto(
  BuildContext context,
  WidgetRef ref,
  String sourceId,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(days: 1),
        content: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('localImportBusy'.tr())),
          ],
        ),
      ),
    );

  LocalImportResult result;
  try {
    final service = await ref.read(localImportServiceProvider(sourceId).future);
    if (service == null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('localImportLibraryMissing'.tr())),
        );
      return;
    }
    result = await service.pickAndImport();
  } catch (error) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('localImportFailed'.tr(args: ['$error']))),
      );
    return;
  }

  messenger?.hideCurrentSnackBar();
  final message = switch (result) {
    LocalImportResult(imported: final imported, skipped: final skipped)
        when imported == 0 && skipped > 0 =>
      'localImportNothingNew'.plural(skipped),
    LocalImportResult(imported: final imported, skipped: final skipped)
        when imported > 0 && skipped > 0 =>
      'localImportPartial'.plural(
        imported,
        args: ['$imported', '$skipped', ...result.failures],
      ),
    LocalImportResult(imported: final imported) when imported > 0 =>
      'localImportDone'.plural(imported),
    _ => null,
  };

  if (result.failures.isNotEmpty && message == null) {
    messenger?.showSnackBar(SnackBar(content: Text(result.failures.first)));
    return;
  }
  if (message == null) return;
  messenger?.showSnackBar(
    SnackBar(
      content: Text(message),
      action: result.failures.isEmpty
          ? null
          : SnackBarAction(
              label: 'localImportShowErrors'.tr(),
              onPressed: () => _showFailures(context, result.failures),
            ),
    ),
  );
}

/// Asks which Local Files library a picked batch belongs to.
Future<SourceConfig?> _chooseLocalLibrary(
  BuildContext context,
  List<SourceConfig> locals,
) {
  return showModalBottomSheet<SourceConfig>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'localImportChooseLibrary'.tr(),
              style: Theme.of(sheetContext).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          for (final config in locals)
            ListTile(
              leading: const Icon(Icons.library_music_rounded),
              title: Text(config.displayName),
              subtitle: Text(
                config.baseUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(sheetContext).pop(config),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

void _showFailures(BuildContext context, List<String> failures) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('localImportFailuresTitle'.tr()),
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

/// What one file's tags say, normalized into the library's own vocabulary.
class _TaggedFile {
  _TaggedFile({
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.genre,
    required this.year,
    required this.track,
    required this.discNumber,
    required this.duration,
    required this.albumKey,
    required this.artPath,
    required this.lyrics,
  });

  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? track;
  final int? discNumber;
  final Duration duration;
  final String? albumKey;
  final String? artPath;
  final Lyrics? lyrics;

  /// [fallbackTitle] is used when the file carries no title tag; it comes from
  /// the file name, which is the only name the user is likely to recognise.
  static _TaggedFile of({
    required String fallbackTitle,
    required AudioMetadata? metadata,
    required String? artPath,
  }) {
    final title = _clean(metadata?.title) ?? fallbackTitle;
    final artist = _clean(metadata?.artist);
    final album = _clean(metadata?.album);
    final albumArtist = _clean(metadata?.albumArtist) ?? artist;
    final year = metadata?.year;
    final rawLyrics = _clean(metadata?.lyrics);
    final genres = metadata?.genres ?? const <String>[];

    return _TaggedFile(
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genres.isEmpty ? null : _clean(genres.first),
      year: year == null || year.year <= 0 ? null : year.year,
      track: metadata?.trackNumber,
      discNumber: metadata?.discNumber,
      duration: metadata?.duration ?? Duration.zero,
      albumKey: album == null
          ? null
          : localAlbumKey(album: album, albumArtist: albumArtist),
      artPath: artPath,
      lyrics: rawLyrics == null
          ? null
          : _lyricsOf(rawLyrics, metadata?.language),
    );
  }

  /// The source's own row for this file. [path] is relative to the library's
  /// folder, which is what the route and the stream URI both use.
  LocalFilesCompanion fileRow({
    required String sourceId,
    required String path,
    required int sizeBytes,
    required DateTime addedAt,
  }) => LocalFilesCompanion.insert(
    sourceId: Value(sourceId),
    path: path,
    fileName: p.basename(path),
    sizeBytes: sizeBytes,
    title: title,
    addedAt: addedAt,
    artist: Value.absentIfNull(artist),
    albumArtist: Value.absentIfNull(albumArtist),
    album: Value.absentIfNull(album),
    genre: Value.absentIfNull(genre),
    year: Value.absentIfNull(year),
    albumKey: Value.absentIfNull(albumKey),
    trackNumber: Value.absentIfNull(track),
    discNumber: Value.absentIfNull(discNumber),
    durationMs: Value(duration.inMilliseconds),
    artPath: Value.absentIfNull(artPath),
  );

  LibrarySong song(String id, String sourceId) => LibrarySong(
    sourceId: sourceId,
    id: id,
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    albumId: albumKey,
    artId: artPath,
    duration: duration,
    track: track,
    discNumber: discNumber,
    year: year,
    genre: genre,
  );

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// Tags carry plain text and LRC alike; the parser tells them apart by the
  /// timestamps it finds.
  static Lyrics _lyricsOf(String raw, String? language) {
    final parsed = parseLrc(raw);
    if (parsed.lines.isNotEmpty) {
      return Lyrics(
        lines: parsed.lines,
        synced: parsed.synced,
        language: language,
      );
    }
    return Lyrics(
      lines: [
        for (final line in const LineSplitter().convert(raw))
          if (line.trim().isNotEmpty) LyricLine(Duration.zero, line.trim()),
      ],
      synced: false,
      language: language,
    );
  }
}

/// A file name that is safe on every platform the app runs on.
String _safeFileName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_');
  return cleaned.trim().isEmpty ? 'track' : cleaned;
}

/// The root app-storage directory for Local Files libraries, created on first
/// use. Each library kept in app storage lives in a subfolder of it; the
/// original implicit library used this directory directly.
Future<String> localMusicDirectory() async {
  final support = await getApplicationSupportDirectory();
  final dir = Directory(p.join(support.path, kLocalMusicDirectory));
  await dir.create(recursive: true);
  return dir.path;
}
