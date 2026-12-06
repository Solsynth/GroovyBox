import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Format a duration the way a player does: `m:ss`, or `h:mm:ss` past an hour.
String formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);
  final paddedSeconds = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$paddedSeconds';
  }
  return '$minutes:$paddedSeconds';
}

/// Total time listened, in the units a person would say it in.
///
/// Play history adds up to hours fast, so seconds are dropped past a minute
/// and minutes past an hour: "3 h 12 min" is the useful part of 3:12:47.
String formatListeningTime(Duration duration) {
  final minutes = duration.inMinutes;
  if (minutes < 1) {
    return duration.inSeconds < 1
        ? 'formatNothingYet'.tr()
        : 'formatUnderAMinute'.tr();
  }
  if (minutes < 60) return 'formatMinutes'.tr(args: ['$minutes']);
  final hours = duration.inHours;
  final rest = minutes.remainder(60);
  if (hours < 24) {
    return rest == 0
        ? 'formatHours'.tr(args: ['$hours'])
        : 'formatHoursMinutes'.tr(args: ['$hours', '$rest']);
  }
  final days = duration.inDays;
  final dayHours = hours.remainder(24);
  return dayHours == 0
      ? 'formatDays'.tr(args: ['$days'])
      : 'formatDaysHours'.tr(args: ['$days', '$dayHours']);
}

/// `1 play` / `12 plays`.
String formatPlayCount(int plays) => 'formatPlayCount'.plural(plays);

/// When something happened, as a person would say it.
///
/// Days rather than hours past yesterday: a play history is read at the scale
/// of a week, and "17 hours ago" makes the reader do the arithmetic.
String formatRelativeTime(DateTime at, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final elapsed = reference.difference(at);
  final minutes = elapsed.inMinutes;
  if (minutes < 1) return 'formatJustNow'.tr();
  if (minutes < 60) return 'formatMinutesAgo'.tr(args: ['$minutes']);

  // Calendar days, not 24-hour spans: a play at 23:00 and a look at 01:00 are
  // "yesterday", even though barely two hours passed.
  final days = DateTime(
    reference.year,
    reference.month,
    reference.day,
  ).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'formatToday'.tr();
  if (days == 1) return 'formatYesterday'.tr();
  if (days < 7) return 'formatDaysAgo'.tr(args: ['$days']);
  if (days < 30) {
    final weeks = days ~/ 7;
    return weeks == 1
        ? 'formatLastWeek'.tr()
        : 'formatWeeksAgo'.tr(args: ['$weeks']);
  }
  if (days < 365) {
    final months = days ~/ 30;
    return months == 1
        ? 'formatLastMonth'.tr()
        : 'formatMonthsAgo'.tr(args: ['$months']);
  }
  final years = days ~/ 365;
  return years == 1
      ? 'formatLastYear'.tr()
      : 'formatYearsAgo'.tr(args: ['$years']);
}

/// A song row's second line: the usual subtitle, plus the library name when
/// the track carries no album and several libraries are connected.
///
/// With one library the name is noise; with several it is the only way to tell
/// two identically-titled tracks apart.
String songRowSubtitle(WidgetRef ref, LibrarySong song) => song.album == null
    ? '${song.subtitle}${sourceSuffix(ref, song.sourceId) ?? ''}'
    : song.subtitle;

/// Which library a now-playing track came from, for the places that name it
/// while it plays: the dock and the player page.
///
/// Unlike [sourceSuffix], this is not conditional on how many libraries are
/// connected: the question "where is this playing from?" is worth one word
/// even with a single library, and it is the only line that says a track is
/// Apple Music's rather than the device's own.
String? playingSourceLabel(WidgetRef ref, LibrarySong song) {
  final source = ref.watch(librarySourceByIdProvider)[song.sourceId];
  if (source == null) return null;
  // A source whose playback differs from its kind's default names itself
  // instead of borrowing the mark (Apple Music Web, for one).
  final ownLabel = source.playSourceLabel;
  if (ownLabel != null) return ownLabel;
  // A kind with its own mark is drawn as that mark: "· Apple Music" beside a
  // title costs the title space and says less than the glyph does.
  if (source.kind.mark != null) return null;
  if (song.isRadio) return 'formatRadioFrom'.tr(args: [source.displayName]);
  return source.displayName;
}

/// The mark for the library a song plays from, when that library has one.
///
/// The companion to [playingSourceLabel]: exactly one of the two is set, so a
/// row never shows both a glyph and a name for the same library.
IconData? playingSourceMark(WidgetRef ref, LibrarySong song) {
  final source = ref.watch(librarySourceByIdProvider)[song.sourceId];
  if (source?.playSourceLabel != null) return null;
  return source?.kind.mark;
}

/// `' · <library name>'`, or null when the name would be noise.
///
/// With a single server every row would carry the same name; with several the
/// name is the only way to tell two identically-titled tracks apart. A local
/// file is always labelled, because "on this device" is the one distinction a
/// merged list cannot make on its own.
String? sourceSuffix(WidgetRef ref, String sourceId) {
  final servers = ref.watch(librarySourcesProvider);
  if (servers.length < 2 && sourceId != kLocalSourceId) return null;
  final source = ref.watch(librarySourceByIdProvider)[sourceId];
  if (source == null) return null;
  return 'formatSourceSuffix'.tr(args: [source.displayName]);
}

/// `'12 tracks'` / `'12 tracks  ·  shuffled'`, for the queue panel and the
/// dock's queue sheet, which show the same line for the same state.
String queueSummary(int count, bool shuffled) => shuffled
    ? 'queueTrackCountShuffled'.plural(count)
    : 'queueTrackCount'.plural(count);

/// A size a person can read: `840 KB`, `1.2 GB`.
///
/// Binary units, because that is what every file browser shows for the same
/// file; one decimal past the unit keeps a list from jumping widths.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = value >= 100
      ? value.round().toString()
      : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}
