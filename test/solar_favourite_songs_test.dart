import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/pulsar/favourites.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('deduplicateSolarFavourites collapses duplicate tracks by fingerprint', () {
    final items = [
      PlaylistItem(
        id: 'row-1',
        catalogId: 'cat-1',
        catalogItem: const CatalogItem(
          id: 'cat-1',
          domain: 'music',
          provider: 'groovybox',
          providerKey: 'apple:100',
          title: 'Hyperballad',
          subtitle: 'Björk',
        ),
      ),
      PlaylistItem(
        id: 'row-2',
        catalogId: 'cat-2',
        catalogItem: const CatalogItem(
          id: 'cat-2',
          domain: 'music',
          provider: 'groovybox',
          providerKey: 'subsonic:home:200',
          title: 'Hyperballad (Remastered 2011)',
          subtitle: 'Bjork',
        ),
      ),
      _item('Other'),
    ];

    final deduped = deduplicateSolarFavourites(items);
    expect(deduped.map((e) => e.catalogId), ['cat-1', 'cat-Other']);
  });

  test(
    'deduplicateSolarFavourites recognizes same song across Apple Music and NetEase',
    () {
      final items = [
        const PlaylistItem(
          id: 'row-apple',
          catalogId: 'cat-apple',
          catalogItem: CatalogItem(
            id: 'cat-apple',
            domain: 'music',
            provider: 'groovybox',
            providerKey: 'apple:1440892',
            title: 'Lemon',
            subtitle: 'Kenshi Yonezu',
            durationSeconds: 256,
          ),
        ),
        const PlaylistItem(
          id: 'row-netease',
          catalogId: 'cat-netease',
          catalogItem: CatalogItem(
            id: 'cat-netease',
            domain: 'music',
            provider: 'groovybox',
            providerKey: 'netease:536622304',
            title: 'Lemon（电视剧《非自然死亡》主题曲）',
            subtitle: '米津玄師',
            durationSeconds: 255,
          ),
        ),
        const PlaylistItem(
          id: 'row-other',
          catalogId: 'cat-other',
          catalogItem: CatalogItem(
            id: 'cat-other',
            domain: 'music',
            provider: 'groovybox',
            providerKey: 'apple:7777',
            title: 'Lemon',
            subtitle: 'U2',
            durationSeconds: 416,
          ),
        ),
      ];

      final deduped = deduplicateSolarFavourites(items);
      expect(deduped.map((e) => e.catalogId), ['cat-apple', 'cat-other']);
    },
  );

  test('manual match override pins a favourite and persists across reads', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const manualChoice = LibrarySong(
      sourceId: 'b',
      id: 's-manual',
      title: 'Remote (Acoustic)',
      artist: 'Artist',
      duration: Duration(minutes: 4),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pulsarFavouritesProvider.overrideWith(
          () => _Favourites([_item('Local'), _item('Remote')]),
        ),
        solarFavouriteResolverProvider.overrideWith(
          (ref) => _Resolver(ref, (_) async => null),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(await container.read(solarFavouriteSongsProvider.future), [
      _local,
      null,
    ]);

    final notifier = container.read(solarFavouriteSongsProvider.notifier);
    await notifier.setManualMatch('cat-Remote', manualChoice);

    expect(container.read(solarFavouriteSongsProvider).value, [
      _local,
      manualChoice,
    ]);
    expect(notifier.hasManualMatch('cat-Remote'), isTrue);
    expect(
      readSolarFavouriteMatchOverrides(prefs)['cat-Remote']?.id,
      's-manual',
    );
  });
}
