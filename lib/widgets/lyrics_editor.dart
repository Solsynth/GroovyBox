import 'dart:async';
import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/lyrics.dart';
import 'package:groovy_box/pulsar/lyrics_providers.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

enum _EditorMode { timing, text }

class _EditableLine {
  Duration at;
  final TextEditingController controller;
  final String originalText;
  final String? pronunciation;
  final String? translation;

  _EditableLine({
    required this.at,
    required String text,
    this.pronunciation,
    this.translation,
  }) : originalText = text,
       controller = TextEditingController(text: text);

  bool get textChanged => controller.text.trim() != originalText.trim();

  void dispose() => controller.dispose();
}

/// Sheet for adjusting lyric timing, editing existing lyrics, or authoring
/// new lyrics from scratch — with optional submission to Pulsar.
class LyricsEditorSheet extends ConsumerStatefulWidget {
  const LyricsEditorSheet({super.key, required this.song});

  final LibrarySong song;

  /// Opens the lyrics editor sheet for [song].
  static Future<void> show(BuildContext context, LibrarySong song) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.85,
          child: LyricsEditorSheet(song: song),
        ),
      );

  @override
  ConsumerState<LyricsEditorSheet> createState() => _LyricsEditorSheetState();
}

class _LyricsEditorSheetState extends ConsumerState<LyricsEditorSheet> {
  final TextEditingController _rawController = TextEditingController();
  final ScrollController _linesScrollController = ScrollController();

  final List<_EditableLine> _lines = [];
  _EditorMode _mode = _EditorMode.timing;
  bool _loading = true;
  bool _saving = false;
  bool _synced = false;
  bool _shareToPulsar = false;
  int _selectedIndex = 0;
  Duration _globalOffset = Duration.zero;

  String? _language;
  String? _translationLanguage;
  String? _translationEngine;

  @override
  void initState() {
    super.initState();
    unawaited(_loadInitialLyrics());
  }

  @override
  void dispose() {
    _disposeLines();
    _rawController.dispose();
    _linesScrollController.dispose();
    super.dispose();
  }

  void _disposeLines() {
    for (final line in _lines) {
      line.dispose();
    }
    _lines.clear();
  }

  Future<void> _loadInitialLyrics() async {
    final request = LyricsRequest.of(widget.song);
    Lyrics initial = Lyrics.empty;
    try {
      initial = await ref.read(songLyricsProvider(request).future);
    } catch (_) {
      initial = Lyrics.empty;
    }
    if (!mounted) return;
    setState(() {
      _seedFromLyrics(initial);
      // Start in text mode when authoring from scratch so the user can type or
      // paste lyrics right away, and in timing mode when lyrics already exist.
      _mode = initial.isEmpty ? _EditorMode.text : _EditorMode.timing;
      _loading = false;
    });
  }

  void _seedFromLyrics(Lyrics lyrics) {
    _disposeLines();
    _synced = lyrics.synced;
    _language = lyrics.language;
    _translationLanguage = lyrics.translationLanguage;
    _translationEngine = lyrics.translationEngine;
    _globalOffset = Duration.zero;
    _selectedIndex = 0;
    for (final line in lyrics.lines) {
      _lines.add(
        _EditableLine(
          at: line.at,
          text: line.text,
          pronunciation: line.pronunciation,
          translation: line.translation,
        ),
      );
    }
    _rawController.text = formatLrc(lyrics);
  }

  Duration _effectiveAt(Duration base) {
    final shifted = base + _globalOffset;
    return shifted.isNegative ? Duration.zero : shifted;
  }

  void _bakeGlobalOffset() {
    if (_globalOffset == Duration.zero) return;
    for (final line in _lines) {
      line.at = _effectiveAt(line.at);
    }
    _globalOffset = Duration.zero;
  }

  Lyrics _buildLyricsFromLines() {
    final result = <LyricLine>[];
    var anyTimed = false;
    var preservedLayers = true;
    for (final line in _lines) {
      final text = line.controller.text.trim();
      final at = _synced ? _effectiveAt(line.at) : Duration.zero;
      if (at > Duration.zero) anyTimed = true;
      if (line.textChanged) {
        preservedLayers = false;
      }
      result.add(
        LyricLine(
          at,
          text,
          pronunciation: line.textChanged ? null : line.pronunciation,
          translation: line.textChanged ? null : line.translation,
        ),
      );
    }
    // Remove trailing/leading purely blank unsynced rows if everything is empty.
    final hasContent = result.any((l) => l.text.isNotEmpty);
    if (!hasContent) return Lyrics.empty;

    final synced = _synced || anyTimed;
    if (synced) {
      result.sort((a, b) => a.at.compareTo(b.at));
    }
    return Lyrics(
      lines: result,
      synced: synced,
      language: _language,
      translationLanguage: preservedLayers ? _translationLanguage : null,
      translationEngine: preservedLayers ? _translationEngine : null,
    );
  }

  Lyrics _parseRawText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return Lyrics.empty;
    final parsed = parseLrc(raw);
    if (parsed.lines.isNotEmpty) {
      return Lyrics(
        lines: parsed.lines,
        synced: parsed.synced,
        language: _language,
      );
    }
    final plainLines = [
      for (final line in const LineSplitter().convert(raw))
        if (line.trim().isNotEmpty) LyricLine(Duration.zero, line.trim()),
    ];
    if (plainLines.isEmpty) return Lyrics.empty;
    return Lyrics(lines: plainLines, synced: false, language: _language);
  }

  void _switchMode(_EditorMode next) {
    if (next == _mode) return;
    setState(() {
      if (next == _EditorMode.text) {
        final built = _buildLyricsFromLines();
        _rawController.text = formatLrc(built);
      } else {
        final parsed = _parseRawText(_rawController.text);
        _seedFromLyrics(parsed);
      }
      _mode = next;
    });
  }

  void _nudgeOffset(Duration delta) {
    setState(() {
      _synced = true;
      _globalOffset += delta;
    });
  }

  void _resetOffset() {
    setState(() {
      _globalOffset = Duration.zero;
    });
  }

  Duration _currentPlaybackPosition() => ref.read(playbackProvider).position;

  void _stampLine(int index, {bool advance = false}) {
    if (index < 0 || index >= _lines.length) return;
    final pos = _currentPlaybackPosition();
    setState(() {
      _bakeGlobalOffset();
      _synced = true;
      _lines[index].at = pos;
      if (advance && index + 1 < _lines.length) {
        _selectedIndex = index + 1;
      } else {
        _selectedIndex = index;
      }
    });
  }

  void _addLine() {
    final pos = _synced ? _currentPlaybackPosition() : Duration.zero;
    setState(() {
      _bakeGlobalOffset();
      _lines.add(_EditableLine(at: pos, text: ''));
      _selectedIndex = _lines.length - 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_linesScrollController.hasClients) {
        _linesScrollController.animateTo(
          _linesScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _removeLine(int index) {
    if (index < 0 || index >= _lines.length) return;
    setState(() {
      final removed = _lines.removeAt(index);
      removed.dispose();
      if (_selectedIndex >= _lines.length && _lines.isNotEmpty) {
        _selectedIndex = _lines.length - 1;
      }
    });
  }

  void _insertTimestampInRawText() {
    final stamp = '${formatLrcTimestamp(_currentPlaybackPosition())} ';
    final value = _rawController.value;
    final selection = value.selection;
    final text = value.text;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final nextText = text.replaceRange(start, end, stamp);
    _rawController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + stamp.length),
    );
  }

  void _clearAll() {
    setState(() {
      _disposeLines();
      _rawController.clear();
      _synced = false;
      _globalOffset = Duration.zero;
      _selectedIndex = 0;
    });
  }

  void _seekBy(Duration delta) {
    final playback = ref.read(playbackProvider);
    final duration = playback.duration > Duration.zero
        ? playback.duration
        : widget.song.duration;
    var target = playback.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    unawaited(ref.read(playbackProvider.notifier).seek(target));
  }

  Future<void> _save() async {
    if (_saving) return;
    final lyrics = _mode == _EditorMode.text
        ? _parseRawText(_rawController.text)
        : _buildLyricsFromLines();

    if (lyrics.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('lyricsEditorEmptyError'.tr())));
      }
      return;
    }

    setState(() => _saving = true);

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final languageCode = Localizations.localeOf(context).languageCode;
    final request = LyricsRequest.of(widget.song);
    final wordsProvider = songLyricsProvider(request);
    final translationProvider = songLyricsTranslationProvider(
      request,
      languageCode: languageCode,
    );
    final session = ref.read(pulsarSessionProvider).value;
    final sources = ref.read(librarySourceByIdProvider);
    final trackKey = lyricSuggestionKeyOf(widget.song, sources);
    final client = ref.read(pulsarClientProvider);

    try {
      final resolver = await ref.read(lyricsResolverProvider.future);
      final enriched = await resolver.adopt(
        request,
        lyrics,
        languageCode: languageCode,
      );

      if (mounted) {
        ref
          ..invalidate(wordsProvider)
          ..invalidate(translationProvider)
          ..invalidate(storedLyricsProvider)
          ..invalidate(lyricsOriginProvider(widget.song));
      }

      var shared = false;
      var shareFailed = false;
      if (_shareToPulsar && session != null && trackKey != null) {
        try {
          var item = await client.catalogForTrackKey(
            trackKey,
            session: session,
          );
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
            lines: encodeLyricLines(enriched.lines),
            synced: enriched.synced,
            language: enriched.language,
            translationLanguage: enriched.translationLanguage,
            translationEngine: enriched.translationEngine,
            origin: ContributionOrigin.manual,
          );
          if (mounted) {
            ref.invalidate(lyricSuggestionsProvider);
          }
          shared = true;
        } on PulsarException {
          shareFailed = true;
        }
      }

      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              shared
                  ? 'lyricsEditorSavedAndShared'.tr()
                  : shareFailed
                  ? 'lyricsEditorSavedShareFailed'.tr()
                  : 'lyricsEditorSaved'.tr(),
            ),
          ),
        );
        await navigator.maybePop();
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  String _formatOffset(Duration offset) {
    final ms = offset.inMilliseconds;
    final sign = ms > 0 ? '+' : '';
    final seconds = (ms / 1000).toStringAsFixed(2);
    return '$sign${seconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasSession = ref.watch(
      pulsarSessionProvider.select((s) => s.value != null),
    );
    final sources = ref.watch(librarySourceByIdProvider);
    final trackKey = lyricSuggestionKeyOf(widget.song, sources);
    final canShare = hasSession && trackKey != null;

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    // The keyboard already covers the shell's chrome, so only reserve the
    // dock and tab capsule while it is down.
    final chromeInset = keyboardInset == 0
        ? solSheetBottomInset(context, includeSafeArea: false)
        : 0.0;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboardInset + chromeInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.xl,
                0,
                SolSpace.xl,
                SolSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'lyricsEditorTitle'.tr(),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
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
                  const SizedBox(width: SolSpace.sm),
                  SegmentedButton<_EditorMode>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      ButtonSegment<_EditorMode>(
                        value: _EditorMode.timing,
                        icon: const Icon(Symbols.tune_rounded, size: 16),
                        label: Text('lyricsEditorModeTiming'.tr()),
                      ),
                      ButtonSegment<_EditorMode>(
                        value: _EditorMode.text,
                        icon: const Icon(Symbols.notes_rounded, size: 16),
                        label: Text('lyricsEditorModeText'.tr()),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (selection) {
                      if (selection.isNotEmpty) _switchMode(selection.first);
                    },
                  ),
                ],
              ),
            ),

            // Live playback mini-bar so the listener can audition & stamp
            _PlaybackMiniBar(
              onSeekBack: () => _seekBy(const Duration(seconds: -5)),
              onSeekForward: () => _seekBy(const Duration(seconds: 5)),
            ),

            const Divider(height: 1),

            // Main editor body
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _mode == _EditorMode.timing
                  ? _buildTimingBody(theme)
                  : _buildTextBody(theme),
            ),

            const Divider(height: 1),

            // Pulsar share toggle + actions
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.xl,
                SolSpace.sm,
                SolSpace.xl,
                SolSpace.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Symbols.public_rounded,
                        size: 18,
                        color: canShare
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: SolSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'lyricsEditorSharePulsar'.tr(),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              canShare
                                  ? 'lyricsEditorSharePulsarHint'.tr()
                                  : 'lyricsEditorSharePulsarSignIn'.tr(),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: canShare && _shareToPulsar,
                        onChanged: canShare
                            ? (value) => setState(() => _shareToPulsar = value)
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: SolSpace.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        child: Text('commonCancel'.tr()),
                      ),
                      const SizedBox(width: SolSpace.sm),
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                canShare && _shareToPulsar
                                    ? Symbols.cloud_upload_rounded
                                    : Symbols.check_rounded,
                                size: 18,
                              ),
                        label: Text(
                          canShare && _shareToPulsar
                              ? 'lyricsEditorSaveAndShare'.tr()
                              : 'lyricsEditorSave'.tr(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimingBody(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Global timing offset strip
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            SolSpace.sm,
            SolSpace.xl,
            SolSpace.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    'lyricsEditorTimingOffset'.tr(),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: SolSpace.sm),
                  Text(
                    _formatOffset(_globalOffset),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: _globalOffset == Duration.zero
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  if (_globalOffset != Duration.zero)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _resetOffset,
                      child: Text('lyricsEditorResetOffset'.tr()),
                    ),
                ],
              ),
              const SizedBox(height: SolSpace.xs),
              Wrap(
                spacing: SolSpace.xs,
                runSpacing: SolSpace.xs,
                children: [
                  for (final (label, delta) in const [
                    ('-1.0s', Duration(milliseconds: -1000)),
                    ('-0.5s', Duration(milliseconds: -500)),
                    ('-0.1s', Duration(milliseconds: -100)),
                    ('+0.1s', Duration(milliseconds: 100)),
                    ('+0.5s', Duration(milliseconds: 500)),
                    ('+1.0s', Duration(milliseconds: 1000)),
                  ])
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.sm,
                        ),
                      ),
                      onPressed: _lines.isEmpty
                          ? null
                          : () => _nudgeOffset(delta),
                      child: Text(label),
                    ),
                ],
              ),
            ],
          ),
        ),

        // Quick action bar: stamp selected & advance, add line
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            SolSpace.xs,
            SolSpace.xl,
            SolSpace.xs,
          ),
          child: Row(
            children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _lines.isEmpty
                    ? null
                    : () => _stampLine(_selectedIndex, advance: true),
                icon: const Icon(Symbols.timer_rounded, size: 18),
                label: Text('lyricsEditorStampNext'.tr()),
              ),
              const SizedBox(width: SolSpace.sm),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _addLine,
                icon: const Icon(Symbols.add_rounded, size: 18),
                label: Text('lyricsEditorAddLine'.tr()),
              ),
            ],
          ),
        ),

        // Editable lines list
        Expanded(
          child: _lines.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(SolSpace.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'lyricsEditorNoLines'.tr(),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: SolSpace.sm),
                        FilledButton.tonalIcon(
                          onPressed: () => _switchMode(_EditorMode.text),
                          icon: const Icon(Symbols.edit_note_rounded, size: 18),
                          label: Text('lyricsEditorWriteFromScratch'.tr()),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _linesScrollController,
                  padding: const EdgeInsets.fromLTRB(
                    SolSpace.lg,
                    SolSpace.xs,
                    SolSpace.lg,
                    SolSpace.lg,
                  ),
                  itemCount: _lines.length,
                  itemBuilder: (context, index) {
                    final line = _lines[index];
                    final selected = index == _selectedIndex;
                    final displayAt = _effectiveAt(line.at);
                    final stampLabel = _synced
                        ? formatLrcTimestamp(displayAt)
                        : '[--:--.--]';
                    return Container(
                      margin: const EdgeInsets.only(bottom: SolSpace.xs),
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.xs,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(SolRadius.sm),
                        color: selected
                            ? colorScheme.primaryContainer.withValues(
                                alpha: 0.35,
                              )
                            : Colors.transparent,
                      ),
                      child: Row(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(SolRadius.xs),
                            onTap: () {
                              setState(() => _selectedIndex = index);
                              if (_synced) {
                                unawaited(
                                  ref
                                      .read(playbackProvider.notifier)
                                      .seek(displayAt),
                                );
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: SolSpace.xs,
                                vertical: SolSpace.xs,
                              ),
                              child: Text(
                                stampLabel,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontFamily: 'monospace',
                                  color: selected
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: SolSpace.xs),
                          Expanded(
                            child: TextField(
                              controller: line.controller,
                              onTap: () =>
                                  setState(() => _selectedIndex = index),
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: 'lyricsEditorLineHint'.tr(),
                              ),
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: 'lyricsEditorStampLine'.tr(),
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: () => _stampLine(index),
                            icon: const Icon(Symbols.schedule_rounded),
                          ),
                          IconButton(
                            tooltip: 'lyricsEditorRemoveLine'.tr(),
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: () => _removeLine(index),
                            icon: const Icon(Symbols.close_rounded),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildTextBody(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xl,
        SolSpace.sm,
        SolSpace.xl,
        SolSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _insertTimestampInRawText,
                icon: const Icon(Symbols.timer_rounded, size: 18),
                label: Text('lyricsEditorInsertStamp'.tr()),
              ),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _clearAll,
                icon: const Icon(Symbols.delete_sweep_rounded, size: 18),
                label: Text('lyricsEditorClear'.tr()),
              ),
            ],
          ),
          const SizedBox(height: SolSpace.xs),
          Expanded(
            child: TextField(
              controller: _rawController,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              decoration: InputDecoration(
                hintText: 'lyricsEditorTextHint'.tr(),
                hintStyle: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.all(SolSpace.md),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact transport strip inside the editor so the listener can play, pause,
/// nudge playback, and read the live timestamp without closing the sheet.
class _PlaybackMiniBar extends ConsumerWidget {
  const _PlaybackMiniBar({
    required this.onSeekBack,
    required this.onSeekForward,
  });

  final VoidCallback onSeekBack;
  final VoidCallback onSeekForward;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playing = ref.watch(playbackProvider.select((s) => s.playing));
    final position = ref.watch(playbackProvider.select((s) => s.position));
    final controller = ref.read(playbackProvider.notifier);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SolSpace.xl,
        vertical: SolSpace.xs,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '-5s',
            visualDensity: VisualDensity.compact,
            onPressed: onSeekBack,
            icon: const Icon(Symbols.replay_5_rounded, size: 20),
          ),
          IconButton(
            tooltip: playing ? 'playerPause'.tr() : 'playerPlay'.tr(),
            visualDensity: VisualDensity.compact,
            onPressed: controller.togglePlayPause,
            icon: Icon(
              playing ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
              size: 22,
            ),
          ),
          IconButton(
            tooltip: '+5s',
            visualDensity: VisualDensity.compact,
            onPressed: onSeekForward,
            icon: const Icon(Symbols.forward_5_rounded, size: 20),
          ),
          const Spacer(),
          Text(
            formatLrcTimestamp(position),
            style: theme.textTheme.labelLarge?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
