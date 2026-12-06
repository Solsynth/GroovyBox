import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/pulsar/favourites.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Favourites extends PulsarFavourites {
  _Favourites(this.items);

  final List<PlaylistItem> items;

  @override
  Future<List<PlaylistItem>> build() async => items;
}

class _Resolver extends SolarFavouriteResolver {
  _Resolver(super._ref, this.onSearch);

  final Future<LibrarySong?> Function(CatalogItem item) onSearch;

  @override
  Future<LibrarySong?> resolve(CatalogItem item, {bool search = false}) async =>
      item.title == 'Local' ? _local : null;

  @override
  Future<LibrarySong?> search(CatalogItem item) => onSearch(item);
}

const _local = LibrarySong(
  sourceId: 'a',
  id: 's-local',
  title: 'Local',
  artist: 'Artist',
  duration: Duration(minutes: 3),
);

const _remote = LibrarySong(
  sourceId: 'a',
  id: 's-remote',
  title: 'Remote',
  artist: 'Artist',
  duration: Duration(minutes: 3),
);

PlaylistItem _item(String title) => PlaylistItem(
  id: 'cat-$title',
  catalogId: 'cat-$title',
  catalogItem: CatalogItem(
    id: 'cat-$title',
    domain: 'music',
    provider: 'test',
    title: title,
    subtitle: 'Artist',
  ),
);

void main() {
  test('local copies publish before the wide searches answer', () async {
    final search = Completer<LibrarySong?>();
    final container = ProviderContainer(
      overrides: [
        pulsarFavouritesProvider.overrideWith(
          () => _Favourites([_item('Local'), _item('Remote')]),
        ),
        solarFavouriteResolverProvider.overrideWith(
          (ref) => _Resolver(ref, (_) => search.future),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Keep the auto-disposed list alive while the background search runs.
    container.listen(
      solarFavouriteSongsProvider,
      (_, _) {},
      fireImmediately: true,
    );

    // The first answer is the device's own copy: it must not wait for the
    // library fan-out, or a long favourites list opens with nothing to play.
    expect(await container.read(solarFavouriteSongsProvider.future), [
      _local,
      null,
    ]);
    expect(search.isCompleted, isFalse);

    search.complete(_remote);
    await pumpEventQueue();

    expect(container.read(solarFavouriteSongsProvider).value, [
      _local,
      _remote,
    ]);
  });
}
