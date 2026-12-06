import 'dart:async';
import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_query.dart';
import 'package:groovy_box/library/lyrics_store.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/pulsar/lyrics.dart';
import 'package:groovy_box/pulsar/lyrics_providers.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Hand-picking the words for the song that is playing.
///
/// The automatic chain — library, NetEase, LRCLIB, then the fleet's listener
/// contributions — fails on the same tracks every time: a mistagged title, a
/// cover whose artist is the original performer, a local release the service
/// has never heard of. This sheet is the way out, and it answers both ways a
/// user can:
///
/// - a free-text search over LRCLIB, typed however they think of the song,
///   so the library's tags stop deciding what is findable;
/// - their own `.lrc` or plain-text file, for anything no service has.
///
/// Either answer is stored as [LyricsOrigin.manual], which no automatic
/// fetch ever displaces: a deliberate choice outlives every re-ask.
///
/// A third source sits above the search: what other listeners contributed for
/// the same recording, ranked by what they kept. Adopting one records the
/// adoption on the fleet, which is what moves it up the list for the next
/// reader.
class LyricsPickerSheet extends ConsumerStatefulWidget {
  const LyricsPickerSheet({super.key, required this.song});

  final LibrarySong song;

  /// Opens the sheet for [song], returning when a lyric was chosen.
  static Future<void> show(BuildContext context, LibrarySong song) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: LyricsPickerSheet(song: song),
        ),
      );

  @override
  ConsumerState<LyricsPickerSheet> createState() => _LyricsPickerSheetState();
}

class _LyricsPickerSheetState extends ConsumerState<LyricsPickerSheet> {
  late final TextEditingController _query = TextEditingController(
    text: [
      if (widget.song.artist?.isNotEmpty ?? false) widget.song.artist!,
      widget.song.title,
    ].join(' '),
  );
  late final FocusNode _queryFocus = FocusNode();

  /// Null means the answer could not be had — a rate limit or a dead
  /// network — which reads differently from an honest empty page.
  AsyncValue<List<LyricsCandidate>?> _results = const AsyncValue.data(null);
  bool _importing = false;

  @override
  void dispose() {
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  /// Searches every lyrics service with whatever the field holds. The field
  /// is prefilled with the playing track's tags, so a mistagged title is
  /// exactly the case where the user edits it before submitting.
  ///
  /// The services are asked in parallel and the answers concatenated in the
  /// chain's order: a slow account must not hold back the results that came
  /// back, and one that answers `null` (unreachable) does not make the whole
  /// search a failure — it only contributes nothing.
  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    setState(() => _results = const AsyncValue.loading());
    final sources = ref.read(lyricsQuerySourcesProvider);
    final answers = await Future.wait([
      for (final source in sources) source.searchLyrics(query),
    ]);
    if (!mounted) return;
    // All unreachable is a failure the retry button is for; a partial answer
    // is still a list to pick from.
    final found = answers.every((rows) => rows == null)
        ? null
        : [for (final rows in answers) ...?rows];
    setState(() => _results = AsyncValue.data(found));
  }

  /// Adopts [lyrics] for the playing track and closes the sheet.
  ///
  /// The pane's provider is kept for the session, so the new lyric must be
  /// pushed into it: without the invalidate the words on screen stay whatever
  /// the failed fetch had left there, and the rescue reads as doing nothing.
  ///
  /// A deliberate pick is also what the fleet should learn from: when the
  /// account is signed in and the recording has a catalog record, the chosen
  /// words are contributed so the next listener finds them. [publish] is off
  /// for words that already came from the fleet — adopting somebody else's
  /// contribution is an adoption, and filing a second copy under the adopter
  /// would turn one lyric into two accounts' worth of support.
  Future<void> _adopt(
    Lyrics lyrics, {
    ContributionOrigin origin = ContributionOrigin.manual,
    int? remoteId,
    bool publish = true,
  }) async {
    // Everything context- or ref-derived is read before the first await: the
    // sheet can be dismissed while the resolver writes, and a `ref` touched
    // after that throws instead of doing the invalidation.
    final languageCode = Localizations.localeOf(context).languageCode;
    final request = LyricsRequest.of(widget.song);
    final wordsProvider = songLyricsProvider(request);
    final translationProvider = songLyricsTranslationProvider(
      request,
      languageCode: languageCode,
    );
    final resolver = await ref.read(lyricsResolverProvider.future);
    // The enriched result, not the raw pick: [LyricsResolver.adopt] adds the
    // translation layer, and contributing the words without it would share a
    // version the picker's own device never shows.
    final enriched = await resolver.adopt(
      request,
      lyrics,
      languageCode: languageCode,
    );
    if (!mounted) return;
    ref
      ..invalidate(wordsProvider)
      ..invalidate(translationProvider)
      ..invalidate(storedLyricsProvider);
    if (publish) {
      // Started before the pop so its first `ref` reads land while the sheet
      // is still mounted; the network round trip runs on past it.
      unawaited(_contribute(enriched, origin: origin, remoteId: remoteId));
    }
    Navigator.of(context).maybePop();
  }

  /// Contributes the words the user just chose to the fleet's shared list.
  ///
  /// Best effort by design: the local adopt already happened, so a failed
  /// publish costs the shared list one row, never the user's words. A
  /// recording nobody has shared yet is registered first — find-or-create, the
  /// same write a share link performs — because a contribution filed under no
  /// record could never be read.
  Future<void> _contribute(
    Lyrics lyrics, {
    required ContributionOrigin origin,
    int? remoteId,
  }) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null || lyrics.isEmpty) return;
    final sources = ref.read(librarySourceByIdProvider);
    final trackKey = lyricSuggestionKeyOf(widget.song, sources);
    if (trackKey == null) return;
    final client = ref.read(pulsarClientProvider);
    try {
      var item = await client.catalogForTrackKey(trackKey, session: session);
      item ??= (await client.shareTrack(
        session,
        title: widget.song.title,
        artist: widget.song.artist,
        album: widget.song.album,
        durationSeconds: widget.song.duration.inSeconds,
        trackKey: trackKey,
      )).item;
      await client.contributeLyrics(
        session,
        catalogId: item.id,
        lines: encodeLyricLines(lyrics.lines),
        synced: lyrics.synced,
        language: lyrics.language,
        translationLanguage: lyrics.translationLanguage,
        translationEngine: lyrics.translationEngine,
        remoteId: remoteId,
        origin: origin,
      );
    } on PulsarException {
      // The local row is the user's; the shared copy is a bonus.
    }
  }

  /// Adopts another listener's words and records the adoption on the fleet.
  ///
  /// The adoption is what ranks the contribution for the next reader, so it
  /// is written even though the local result is the same as picking the same
  /// lines by hand. A failed write costs the ranking, never the words: the
  /// local adopt already happened.
  Future<void> _adoptContribution(LyricContribution contribution) async {
    final lyrics = Lyrics(
      lines: decodeLyricLines(contribution.lines),
      synced: contribution.synced,
      language: contribution.language.isEmpty ? null : contribution.language,
      translationLanguage: contribution.translationLanguage,
      translationEngine: contribution.translationEngine,
    );
    if (lyrics.isEmpty) return;
    final session = ref.read(pulsarSessionProvider).value;
    if (session != null) {
      // Fire-and-forget: the ranking must not hold the sheet open, and a
      // signed-out window has no adoption to record in the first place.
      ref
          .read(pulsarClientProvider)
          .adoptLyricContribution(session, contribution.id)
          .ignore();
    }
    await _adopt(lyrics, publish: false);
  }

  /// Asks for an `.lrc` or plain-text file and adopts what it parses.
  ///
  /// An LRC grammar yields timed lines; a plain file becomes an unsynced
  /// block, which the view scrolls by hand — the same two shapes a library
  /// answer can take.
  Future<void> _importFile() async {
    setState(() => _importing = true);
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'lyricsPickFile'.tr(),
        type: FileType.custom,
        allowedExtensions: ['lrc', 'txt'],
      );
      if (picked.isEmpty) return;
      final file = picked.first;
      final raw = utf8.decode(
        await file.readAsBytes(),
        allowMalformed: true,
      );
      final parsed = await parseLrcAsync(raw);
      final lyrics = parsed.lines.isNotEmpty
          ? parsed
          : Lyrics(
              lines: [
                for (final line in const LineSplitter().convert(raw))
                  if (line.trim().isNotEmpty)
                    LyricLine(Duration.zero, line.trim()),
              ],
              synced: false,
            );
      if (lyrics.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('lyricsPickFileEmpty'.tr())),
          );
        }
        return;
      }
      await _adopt(lyrics, origin: ContributionOrigin.file);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sourceCount = ref.watch(lyricsQuerySourcesProvider).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            0,
            SolSpace.xl,
            SolSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'lyricsPickerTitle'.tr(),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                // What was looked up, so the sheet is unambiguous when two
                // tracks share a title.
                '${widget.song.artist ?? 'playerUnknownArtist'.tr()}  ·  ${widget.song.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        _suggestions(),
        Padding(
          padding: const EdgeInsets.fromLTRB(SolSpace.xl, 0, SolSpace.xl, SolSpace.sm),
          child: TextField(
            controller: _query,
            focusNode: _queryFocus,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'lyricsPickerSearchHint'.tr(),
              prefixIcon: const Icon(Symbols.search_rounded, size: 20),
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'lyricsPickerSearch'.tr(),
                onPressed: _search,
                icon: const Icon(Symbols.arrow_forward_rounded, size: 20),
              ),
            ),
          ),
        ),
        Expanded(child: _resultsList(theme, sourceCount: sourceCount)),
        Padding(
          padding: EdgeInsets.fromLTRB(
            SolSpace.xl,
            0,
            SolSpace.xl,
            SolSpace.md + solSheetBottomInset(context),
          ),
          child: OutlinedButton.icon(
            onPressed: _importing ? null : _importFile,
            icon: _importing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.file_open_rounded, size: 18),
            label: Text('lyricsPickFile'.tr()),
          ),
        ),
      ],
    );
  }

  /// What other listeners contributed for this recording, when there is any.
  ///
  /// A horizontal strip rather than a list: these are alternatives to the
  /// search below, not its replacement, and a sheet that opened onto a wall of
  /// other people's rows would bury the field the user came to type in.
  Widget _suggestions() {
    final sources = ref.watch(librarySourceByIdProvider);
    final trackKey = lyricSuggestionKeyOf(widget.song, sources);
    if (trackKey == null) return const SizedBox.shrink();
    final language = Localizations.localeOf(context).languageCode;
    final suggestions = ref.watch(
      lyricSuggestionsProvider(
        LyricSuggestionRequest(
          trackKey: trackKey,
          language: language.isEmpty ? null : language,
        ),
      ),
    );
    final rows = suggestions.value ?? const <LyricContribution>[];
    // The language filter answers the reader's own language first; when
    // nobody contributed in it, every contribution is still worth offering —
    // being in another language is what the translation pass exists for.
    if (rows.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 84,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.fromLTRB(
          SolSpace.xl,
          0,
          SolSpace.xl,
          SolSpace.sm,
        ),
        itemCount: rows.length,
        separatorWidth: SolSpace.sm,
        itemBuilder: (context, index) {
          final contribution = rows[index];
          return _SuggestionChip(
            contribution: contribution,
            onTap: () => _adoptContribution(contribution),
          );
        },
      ),
    );
  }

  Widget _resultsList(ThemeData theme, {required int sourceCount}) {
    final colorScheme = theme.colorScheme;
    return _results.when(
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      error: (_, _) => EmptyState(
        compact: true,
        icon: Symbols.cloud_off_rounded,
        title: 'lyricsPickerFailedTitle'.tr(),
        message: 'lyricsPickerFailedDetail'.tr(),
        action: TextButton.icon(
          onPressed: _search,
          icon: const Icon(Symbols.refresh_rounded, size: 18),
          label: Text('lyricsAskAgain'.tr()),
        ),
      ),
      data: (candidates) {
        if (candidates == null) {
          // Not yet asked: the sheet opened, no request has gone out. The
          // field is already filled, so the one action is to submit it.
          return EmptyState(
            compact: true,
            icon: Symbols.search_rounded,
            title: 'lyricsPickerPrompt'.tr(),
            message: 'lyricsPickerPromptDetail'.tr(),
          );
        }
        if (candidates.isEmpty) {
          return EmptyState(
            compact: true,
            icon: Symbols.lyrics_rounded,
            title: 'lyricsPickerNoneTitle'.tr(),
            message: 'lyricsPickerNoneDetail'.tr(),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: SolSpace.md),
          itemCount: candidates.length,
          itemBuilder: (context, index) {
            final candidate = candidates[index];
            final timed = candidate.lyrics.synced;
            // The runtimes are what decide whether these words will land on
            // the right line, so a mismatch is worth naming, not hiding.
            final lengthNote = widget.song.duration == Duration.zero ||
                    candidate.duration == null
                ? null
                : formatDuration(candidate.duration!);
            final drift = lengthNote == null
                ? null
                : (candidate.duration! - widget.song.duration).abs();
            return TrackRow(
              title: candidate.title,
              subtitle: [
                if (candidate.artistName != null) candidate.artistName!,
                if (candidate.albumName != null) candidate.albumName!,
                ?lengthNote,
                timed ? 'lyricsPickerSynced'.tr() : 'lyricsPickerPlain'.tr(),
                // Which service offered the row, when more than one answered:
                // the same song exists in several and their words differ.
                if (sourceCount > 1) candidate.origin.labelKey.tr(),
              ].join('  ·  '),
              trailing: drift != null && drift > const Duration(seconds: 5)
                  ? 'lyricsPickerDrift'.tr()
                  : null,
              leading: Icon(
                timed ? Symbols.lyrics_rounded : Symbols.notes_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
              // The chosen row is contributed back under the service it came
              // from: a picked LRCLIB lyric is still an LRCLIB lyric, and a
              // later reader can re-fetch that record by its id.
              onTap: () => _adopt(
                candidate.lyrics,
                origin: switch (candidate.origin) {
                  LyricsOrigin.lrclib => ContributionOrigin.lrclib,
                  LyricsOrigin.netease => ContributionOrigin.other,
                  LyricsOrigin.manual => ContributionOrigin.manual,
                  LyricsOrigin.file => ContributionOrigin.file,
                  LyricsOrigin.library => ContributionOrigin.other,
                  LyricsOrigin.fleet => ContributionOrigin.other,
                  LyricsOrigin.none => ContributionOrigin.other,
                },
                remoteId: candidate.id,
                // Words that already came from the fleet are not filed back
                // under this account: they arrived as somebody else's
                // contribution, and re-publishing them would invent a second
                // supporter for one lyric.
                publish: candidate.origin != LyricsOrigin.fleet,
              ),
            );
          },
        );
      },
    );
  }
}

/// One listener's contribution, as a chip in the strip.
///
/// The standing is what distinguishes these rows from a plain search result:
/// two accounts adopting the same words and one nobody kept should not read
/// the same, and the origin says whether the words were fetched or typed.
class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.contribution, required this.onTap});

  final LyricContribution contribution;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // The strip previews the opening of the song: the stored row is line JSON,
    // and a chip showing raw JSON would say nothing about the words.
    final preview = decodeLyricLines(contribution.lines)
        .map((line) => line.text.trim())
        .firstWhere((text) => text.isNotEmpty, orElse: () => '');
    final meta = [
      if (contribution.synced) 'lyricsPickerSynced'.tr(),
      if (contribution.language.isNotEmpty) contribution.language.toUpperCase(),
      if (contribution.adoptionCount > 0) '${contribution.adoptionCount}',
      if (contribution.mine) 'lyricsPickerMine'.tr(),
    ].join('  ·  ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 200,
        padding: const EdgeInsets.all(SolSpace.md),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant),
          color: colorScheme.surfaceContainerHighest,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
