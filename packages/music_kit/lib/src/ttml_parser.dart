/// Pure-Dart parser for Apple Music TTML (`syllable-lyrics` and `lyrics`) XML.
///
/// Parses line-level `<p begin="..." end="...">` elements and optional
/// word/syllable-level `<span begin="..." end="...">` spans into structured
/// Dart objects without external XML dependencies.
class MusicLyricSpan {
  const MusicLyricSpan({
    required this.begin,
    required this.end,
    required this.text,
  });

  final Duration begin;
  final Duration end;
  final String text;
}

class MusicTtmlLine {
  const MusicTtmlLine({
    required this.begin,
    this.end,
    required this.text,
    this.spans = const [],
  });

  final Duration begin;
  final Duration? end;
  final String text;
  final List<MusicLyricSpan> spans;
}

class MusicTtmlLyrics {
  const MusicTtmlLyrics({
    required this.lines,
    required this.synced,
    this.language,
  });

  static const empty = MusicTtmlLyrics(lines: [], synced: false);

  final List<MusicTtmlLine> lines;
  final bool synced;
  final String? language;

  bool get isEmpty => lines.isEmpty;
}

/// Parses an Apple Music TTML XML document into [MusicTtmlLyrics].
MusicTtmlLyrics parseAppleMusicTtml(String ttml) {
  if (ttml.trim().isEmpty) return MusicTtmlLyrics.empty;

  final langMatch = RegExp(
    r'''<tt\b[^>]*\bxml:lang=["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(ttml);
  final language = langMatch?.group(1)?.trim();

  final pRegex = RegExp(
    r'<p\b([^>]*)>([\s\S]*?)</p>',
    caseSensitive: false,
  );
  final spanRegex = RegExp(
    r'<span\b([^>]*)>([\s\S]*?)</span>',
    caseSensitive: false,
  );

  final lines = <MusicTtmlLine>[];
  var hasTimestamps = false;

  for (final match in pRegex.allMatches(ttml)) {
    final attrs = match.group(1) ?? '';
    final inner = match.group(2) ?? '';

    final beginAttr = _attr(attrs, 'begin');
    final endAttr = _attr(attrs, 'end');
    final begin = beginAttr != null ? parseTtmlTimestamp(beginAttr) : null;
    final end = endAttr != null ? parseTtmlTimestamp(endAttr) : null;
    if (begin != null) hasTimestamps = true;

    final spans = <MusicLyricSpan>[];
    for (final sMatch in spanRegex.allMatches(inner)) {
      final sAttrs = sMatch.group(1) ?? '';
      final role = _attr(sAttrs, 'ttm:role');
      // Skip non-lyric translation/romanization metadata roles if embedded.
      if (role == 'x-translation' || role == 'x-roman') continue;
      final sBeginStr = _attr(sAttrs, 'begin');
      final sEndStr = _attr(sAttrs, 'end');
      final sBegin = sBeginStr != null ? parseTtmlTimestamp(sBeginStr) : null;
      final sEnd = sEndStr != null ? parseTtmlTimestamp(sEndStr) : null;
      final rawText = _unescapeXml(_stripTags(sMatch.group(2) ?? ''));
      if (sBegin != null && rawText.trim().isNotEmpty) {
        hasTimestamps = true;
        spans.add(
          MusicLyricSpan(
            begin: sBegin,
            end: sEnd ?? sBegin,
            text: rawText,
          ),
        );
      }
    }

    // Build readable line text preserving natural spacing between spans.
    final plainText = _unescapeXml(_stripTags(inner))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (plainText.isEmpty) continue;

    final lineBegin =
        begin ?? (spans.isNotEmpty ? spans.first.begin : Duration.zero);
    lines.add(
      MusicTtmlLine(
        begin: lineBegin,
        end: end ?? (spans.isNotEmpty ? spans.last.end : null),
        text: plainText,
        spans: spans,
      ),
    );
  }

  if (lines.isEmpty) return MusicTtmlLyrics.empty;
  if (hasTimestamps) {
    lines.sort((a, b) => a.begin.compareTo(b.begin));
  }
  return MusicTtmlLyrics(
    lines: lines,
    synced: hasTimestamps,
    language: (language != null && language.isNotEmpty) ? language : null,
  );
}

/// Parses TTML time expressions (`HH:MM:SS.mmm`, `MM:SS.mmm`, `SS.mmm`,
/// `12.34s`, `1234ms`) into a [Duration].
Duration? parseTtmlTimestamp(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;

  if (value.endsWith('ms')) {
    final ms = double.tryParse(value.substring(0, value.length - 2));
    return ms == null ? null : Duration(milliseconds: ms.round());
  }
  if (value.endsWith('s')) {
    final secs = double.tryParse(value.substring(0, value.length - 1));
    return secs == null
        ? null
        : Duration(microseconds: (secs * Duration.microsecondsPerSecond).round());
  }

  final parts = value.split(':');
  if (parts.length == 1) {
    final secs = double.tryParse(parts[0]);
    return secs == null
        ? null
        : Duration(microseconds: (secs * Duration.microsecondsPerSecond).round());
  }
  if (parts.length == 2) {
    final mins = int.tryParse(parts[0]);
    final secs = double.tryParse(parts[1]);
    if (mins == null || secs == null) return null;
    return Duration(
      microseconds:
          (mins * 60 * Duration.microsecondsPerSecond) +
          (secs * Duration.microsecondsPerSecond).round(),
    );
  }
  if (parts.length == 3) {
    final hours = int.tryParse(parts[0]);
    final mins = int.tryParse(parts[1]);
    final secs = double.tryParse(parts[2]);
    if (hours == null || mins == null || secs == null) return null;
    return Duration(
      microseconds:
          ((hours * 3600 + mins * 60) * Duration.microsecondsPerSecond) +
          (secs * Duration.microsecondsPerSecond).round(),
    );
  }
  return null;
}

String? _attr(String attrs, String name) {
  final escaped = RegExp.escape(name);
  final match = RegExp(
    '''(?:^|\\s)$escaped\\s*=\\s*["']([^"']*)["']''',
    caseSensitive: false,
  ).firstMatch(attrs);
  return match?.group(1);
}

String _stripTags(String xml) => xml.replaceAll(RegExp(r'<[^>]+>'), '');

String _unescapeXml(String text) {
  return text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
        final code = int.tryParse(m.group(1)!, radix: 16);
        return code == null ? m.group(0)! : String.fromCharCode(code);
      })
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final code = int.tryParse(m.group(1)!);
        return code == null ? m.group(0)! : String.fromCharCode(code);
      });
}
