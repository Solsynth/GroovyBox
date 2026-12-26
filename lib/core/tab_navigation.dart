import 'package:auto_route/auto_route.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/tab_destinations.dart';

/// Holds a quick-search query submitted from outside the Search tab (such as
/// the desktop sidebar's search field). [SearchScreen] consumes it when active.
class PendingSearchQuery extends Notifier<String?> {
  @override
  String? build() => null;

  void submit(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    state = trimmed;
  }

  void clear() => state = null;
}

final pendingSearchQueryProvider =
    NotifierProvider<PendingSearchQuery, String?>(PendingSearchQuery.new);

/// Switches to the tab with [id] (see [allTabDestinations]).
///
/// A tab's landing page is not reachable as a push: it belongs to *another*
/// tab's collection, so no router in the current hierarchy matches it. Sending
/// the user to a tab means selecting it, the same way the rail and the bottom
/// bar do.
void activateTab(BuildContext context, String id) {
  final index = allTabDestinations.indexWhere(
    (destination) => destination.id == id,
  );
  if (index >= 0) context.tabsRouter.setActiveIndex(index);
}
