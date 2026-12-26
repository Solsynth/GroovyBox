import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/apple_adapter.dart';
import 'package:groovy_box/library/apple_catalog_metadata.dart';
import 'package:groovy_box/library/apple_metadata_cache.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/pulsar/client.dart';
import 'package:groovy_box/pulsar/metadata.dart';
import 'package:groovy_box/solarpass/models.dart';

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  static ResponseBody json(Object body, int status) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

void main() {
  group('AppleCatalogMetadataClient', () {
    test('fetches catalog artist profile, artwork, editorial notes and discography', () async {
      final paths = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options) async {
        paths.add(options.path);
        expect(options.headers['Authorization'], 'Bearer dev-jwt');
        if (options.path.endsWith('/v1/catalog/us/search')) {
          expect(options.queryParameters['types'], 'artists');
          return _MockDioAdapter.json({
            'results': {
              'artists': {
                'data': [
                  {
                    'id': '657515',
                    'type': 'artists',
                    'attributes': {'name': 'Radiohead'},
                  },
                ],
              },
            },
          }, 200);
        }
        if (options.path.endsWith('/v1/catalog/us/artists/657515')) {
          expect(options.queryParameters['views'], contains('full-albums'));
          expect(options.queryParameters['extend'], 'editorialNotes');
          return _MockDioAdapter.json({
            'data': [
              {
                'id': '657515',
                'type': 'artists',
                'attributes': {
                  'name': 'Radiohead',
                  'genreNames': ['Alternative', 'Music'],
                  'url': 'https://music.apple.com/us/artist/radiohead/657515',
                  'artwork': {
                    'url': 'https://is1-ssl.mzstatic.com/image/thumb/artist/{w}x{h}bb.jpg',
                  },
                  'editorialNotes': {
                    'standard': 'English rock band <i>formed</i> in Abingdon.<br>Pioneers of art rock.',
                  },
                },
                'views': {
                  'full-albums': {
                    'data': [
                      {
                        'id': '1097861387',
                        'type': 'albums',
                        'attributes': {
                          'name': 'OK Computer',
                          'releaseDate': '1997-05-21',
                          'artwork': {
                            'url': 'https://is1-ssl.mzstatic.com/image/thumb/okc/{w}x{h}bb.jpg',
                          },
                        },
                      },
                    ],
                  },
                },
              },
            ],
          }, 200);
        }
        return _MockDioAdapter.json({'errors': []}, 404);
      });

      final client = AppleCatalogMetadataClient(
        dio: dio,
        developerTokenProvider: () async => 'dev-jwt',
        storefrontProvider: () async => 'us',
      );

      final meta = await client.fetchArtist(name: 'Radiohead');
      expect(meta, isNotNull);
      expect(meta!.title, 'Radiohead');
      expect(meta.urn, 'apple_music:artist:657515');
      expect(
        meta.artworkUrl,
        'https://is1-ssl.mzstatic.com/image/thumb/artist/600x600bb.jpg',
      );
      expect(meta.genres, ['Alternative']);
      expect(
        meta.bio,
        'English rock band formed in Abingdon.\nPioneers of art rock.',
      );
      expect(meta.bioSource, 'Apple Music');
      expect(meta.albums, hasLength(1));
      expect(meta.albums.first.title, 'OK Computer');
      expect(meta.albums.first.year, 1997);
      expect(meta.externalLinks.single.platform, 'apple_music');
      expect(paths, hasLength(2));
    });

    test('fetches catalog album with tracks, cover and release date', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options) async {
        if (options.path.endsWith('/v1/catalog/us/albums/1097861387')) {
          return _MockDioAdapter.json({
            'data': [
              {
                'id': '1097861387',
                'type': 'albums',
                'attributes': {
                  'name': 'OK Computer',
                  'artistName': 'Radiohead',
                  'recordLabel': 'XL Recordings',
                  'releaseDate': '1997-05-21',
                  'genreNames': ['Alternative', 'Music'],
                  'url':
                      'https://music.apple.com/us/album/ok-computer/1097861387',
                  'artwork': {
                    'url': 'https://is1-ssl.mzstatic.com/image/thumb/okc/{w}x{h}bb.jpg',
                  },
                },
                'relationships': {
                  'tracks': {
                    'data': [
                      {
                        'id': '1097861388',
                        'type': 'songs',
                        'attributes': {
                          'name': 'Airbag',
                          'artistName': 'Radiohead',
                          'discNumber': 1,
                          'trackNumber': 1,
                          'durationInMillis': 284400,
                        },
                      },
                    ],
                  },
                },
              },
            ],
          }, 200);
        }
        return _MockDioAdapter.json({'errors': []}, 404);
      });

      final client = AppleCatalogMetadataClient(
        dio: dio,
        developerTokenProvider: () async => 'dev-jwt',
        storefrontProvider: () async => 'us',
      );

      final meta = await client.fetchAlbum(
        title: 'OK Computer',
        artist: 'Radiohead',
        catalogId: '1097861387',
      );
      expect(meta, isNotNull);
      expect(meta!.title, 'OK Computer');
      expect(meta.subtitle, 'Radiohead');
      expect(meta.caption, 'XL Recordings');
      expect(meta.releaseDate, '1997-05-21');
      expect(
        meta.artworkUrl,
        'https://is1-ssl.mzstatic.com/image/thumb/okc/600x600bb.jpg',
      );
      expect(meta.tracks, hasLength(1));
      expect(meta.tracks.first.title, 'Airbag');
    });

    test('falls back to unauthenticated iTunes Search API when no token is present', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options) async {
        expect(options.path, 'https://itunes.apple.com/search');
        return _MockDioAdapter.json({
          'results': [
            {
              'collectionId': 1097861387,
              'collectionName': 'OK Computer',
              'artistName': 'Radiohead',
              'primaryGenreName': 'Alternative',
              'releaseDate': '1997-05-21T07:00:00Z',
              'artworkUrl100':
                  'https://is1-ssl.mzstatic.com/image/thumb/okc/100x100bb.jpg',
              'collectionViewUrl':
                  'https://music.apple.com/us/album/ok-computer/1097861387',
            },
          ],
        }, 200);
      });

      final client = AppleCatalogMetadataClient(
        dio: dio,
        developerTokenProvider: () async => null,
      );

      final meta = await client.fetchAlbum(
        title: 'OK Computer',
        artist: 'Radiohead',
      );
      expect(meta, isNotNull);
      expect(
        meta!.artworkUrl,
        'https://is1-ssl.mzstatic.com/image/thumb/okc/600x600bb.jpg',
      );
      expect(meta.releaseDate, '1997-05-21');
      expect(meta.genres, ['Alternative']);
    });

    test('fetches track cover artwork for Taste rows', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options) async {
        expect(options.path, endsWith('/v1/catalog/us/search'));
        expect(options.queryParameters['types'], 'songs');
        return _MockDioAdapter.json({
          'results': {
            'songs': {
              'data': [
                {
                  'id': '111',
                  'type': 'songs',
                  'attributes': {
                    'name': 'Yellow',
                    'artistName': 'Coldplay',
                    'artwork': {
                      'url': 'https://is1-ssl.mzstatic.com/image/thumb/yellow/{w}x{h}bb.jpg',
                    },
                  },
                },
              ],
            },
          },
        }, 200);
      });

      final client = AppleCatalogMetadataClient(
        dio: dio,
        developerTokenProvider: () async => 'dev-jwt',
        storefrontProvider: () async => 'us',
      );

      final url = await client.fetchTrackArtwork(
        title: 'Yellow',
        artist: 'Coldplay',
      );
      expect(
        url,
        'https://is1-ssl.mzstatic.com/image/thumb/yellow/600x600bb.jpg',
      );
    });
  });

  group('AppleCatalogMetadataClient matching', () {
    test(
      'picks the confident album match over an earlier loose title hit',
      () async {
        final requested = <String>[];
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) async {
          requested.add(options.path);
          if (options.path.endsWith('/v1/catalog/us/search')) {
            return _MockDioAdapter.json({
              'results': {
                'albums': {
                  'data': [
                    {
                      'id': '1',
                      'type': 'albums',
                      'attributes': {
                        'name': 'OK Computer Tribute',
                        'artistName': 'Radiohead Tribute Band',
                      },
                    },
                    {
                      'id': '2',
                      'type': 'albums',
                      'attributes': {
                        'name': 'OK Computer',
                        'artistName': 'Radiohead',
                      },
                    },
                  ],
                },
              },
            }, 200);
          }
          if (options.path.endsWith('/v1/catalog/us/albums/2')) {
            return _MockDioAdapter.json({
              'data': [
                {
                  'id': '2',
                  'type': 'albums',
                  'attributes': {
                    'name': 'OK Computer',
                    'artistName': 'Radiohead',
                  },
                },
              ],
            }, 200);
          }
          return _MockDioAdapter.json({'errors': []}, 404);
        });

        final client = AppleCatalogMetadataClient(
          dio: dio,
          developerTokenProvider: () async => 'dev-jwt',
          storefrontProvider: () async => 'us',
        );
        final meta = await client.fetchAlbum(
          title: 'OK Computer',
          artist: 'Radiohead',
        );
        expect(meta?.urn, 'apple_music:album:2');
        expect(requested.any((path) => path.endsWith('/albums/1')), isFalse);
      },
    );

    test(
      'rejects low-confidence candidates instead of attaching them',
      () async {
        final requested = <String>[];
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) async {
          requested.add(options.path);
          if (options.path.endsWith('/v1/catalog/us/search')) {
            final types = options.queryParameters['types'];
            if (types == 'artists') {
              return _MockDioAdapter.json({
                'results': {
                  'artists': {
                    'data': [
                      {
                        'id': '10',
                        'type': 'artists',
                        'attributes': {'name': 'Radiohead Tribute Band'},
                      },
                    ],
                  },
                },
              }, 200);
            }
            if (types == 'albums') {
              return _MockDioAdapter.json({
                'results': {
                  'albums': {
                    'data': [
                      {
                        'id': '20',
                        'type': 'albums',
                        'attributes': {
                          'name': 'OK Computer',
                          'artistName': 'Radiohead Tribute Band',
                        },
                      },
                    ],
                  },
                },
              }, 200);
            }
            return _MockDioAdapter.json({
              'results': {
                'songs': {
                  'data': [
                    {
                      'id': '30',
                      'type': 'songs',
                      'attributes': {
                        'name': 'Yellow',
                        'artistName': 'Coldplay Tribute Band',
                      },
                    },
                  ],
                },
              },
            }, 200);
          }
          if (options.path == 'https://itunes.apple.com/search') {
            return _MockDioAdapter.json({'results': []}, 200);
          }
          return _MockDioAdapter.json({'errors': []}, 404);
        });

        final client = AppleCatalogMetadataClient(
          dio: dio,
          developerTokenProvider: () async => 'dev-jwt',
          storefrontProvider: () async => 'us',
        );
        expect(await client.fetchArtist(name: 'Radiohead'), isNull);
        expect(
          await client.fetchAlbum(title: 'OK Computer', artist: 'Radiohead'),
          isNull,
        );
        expect(
          await client.fetchTrackArtwork(title: 'Yellow', artist: 'Coldplay'),
          isNull,
        );
        expect(requested.any((path) => path.endsWith('/artists/10')), isFalse);
        expect(requested.any((path) => path.endsWith('/albums/20')), isFalse);
      },
    );

    test(
      'rejects short and remix titles that only contain the query',
      () async {
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) async {
          if (options.path.endsWith('/v1/catalog/us/search')) {
            return _MockDioAdapter.json({
              'results': {
                'songs': {
                  'data': [
                    {
                      'id': '1',
                      'type': 'songs',
                      'attributes': {
                        'name': 'If I Were a Boy',
                        'artistName': 'Beyoncé',
                      },
                    },
                    {
                      'id': '2',
                      'type': 'songs',
                      'attributes': {
                        'name': 'Yellow (Remix)',
                        'artistName': 'Coldplay',
                      },
                    },
                  ],
                },
              },
            }, 200);
          }
          if (options.path == 'https://itunes.apple.com/search') {
            return _MockDioAdapter.json({'results': []}, 200);
          }
          return _MockDioAdapter.json({'errors': []}, 404);
        });

        final client = AppleCatalogMetadataClient(
          dio: dio,
          developerTokenProvider: () async => 'dev-jwt',
          storefrontProvider: () async => 'us',
        );
        expect(
          await client.fetchTrackArtwork(title: 'If', artist: 'Beyoncé'),
          isNull,
        );
        expect(
          await client.fetchTrackArtwork(title: 'Yellow', artist: 'Coldplay'),
          isNull,
        );
      },
    );
  });

  group('AppleCatalogMetadataClient SQLite cache', () {
    test(
      'persists hits across clients and expires misses after an hour',
      () async {
        final db = LibraryDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        var now = DateTime(2026, 1, 1, 12);
        var requests = 0;
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) async {
          requests++;
          if (options.path.endsWith('/v1/catalog/us/search')) {
            return _MockDioAdapter.json({
              'results': {
                'artists': {
                  'data': [
                    {
                      'id': '657515',
                      'type': 'artists',
                      'attributes': {'name': 'Radiohead'},
                    },
                  ],
                },
              },
            }, 200);
          }
          if (options.path.endsWith('/v1/catalog/us/artists/657515')) {
            return _MockDioAdapter.json({
              'data': [
                {
                  'id': '657515',
                  'type': 'artists',
                  'attributes': {
                    'name': 'Radiohead',
                    'artwork': {
                      'url': 'https://mzstatic.com/artist/{w}x{h}bb.jpg',
                    },
                  },
                },
              ],
            }, 200);
          }
          return _MockDioAdapter.json({'results': []}, 200);
        });

        final firstClient = AppleCatalogMetadataClient(
          dio: dio,
          cache: AppleMetadataCache(db, clock: () => now),
          developerTokenProvider: () async => 'dev-jwt',
          storefrontProvider: () async => 'us',
        );
        final first = await firstClient.fetchArtist(name: 'Radiohead');
        expect(first?.title, 'Radiohead');
        final afterHit = requests;
        expect(afterHit, 2);

        final secondClient = AppleCatalogMetadataClient(
          dio: dio,
          cache: AppleMetadataCache(db, clock: () => now),
          developerTokenProvider: () async => 'dev-jwt',
          storefrontProvider: () async => 'us',
        );
        final second = await secondClient.fetchArtist(name: 'Radiohead');
        expect(second?.urn, first?.urn);
        expect(requests, afterHit);

        expect(await secondClient.fetchArtist(name: 'Nobody At All'), isNull);
        final afterMiss = requests;
        expect(afterMiss, greaterThan(afterHit));
        expect(await secondClient.fetchArtist(name: 'Nobody At All'), isNull);
        expect(requests, afterMiss);

        now = now.add(const Duration(hours: 1, minutes: 1));
        expect(await secondClient.fetchArtist(name: 'Nobody At All'), isNull);
        expect(requests, greaterThan(afterMiss));
      },
    );

    test('does not cache transient network failures', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var requests = 0;
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options) async {
        requests++;
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        );
      });

      final client = AppleCatalogMetadataClient(
        dio: dio,
        cache: AppleMetadataCache(db),
        developerTokenProvider: () async => 'dev-jwt',
        storefrontProvider: () async => 'us',
      );
      expect(await client.fetchArtist(name: 'Radiohead'), isNull);
      final afterFirst = requests;
      expect(afterFirst, 2);
      expect(await client.fetchArtist(name: 'Radiohead'), isNull);
      expect(requests, afterFirst * 2);
    });

    test('forwards the requested language on catalog searches', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options) async {
        expect(options.queryParameters['l'], 'ja');
        if (options.path.endsWith('/v1/catalog/jp/search')) {
          return _MockDioAdapter.json({
            'results': {
              'artists': {
                'data': [
                  {
                    'id': '1',
                    'type': 'artists',
                    'attributes': {'name': '米津玄師'},
                  },
                ],
              },
            },
          }, 200);
        }
        expect(options.path, endsWith('/v1/catalog/jp/artists/1'));
        return _MockDioAdapter.json({
          'data': [
            {
              'id': '1',
              'type': 'artists',
              'attributes': {'name': '米津玄師'},
            },
          ],
        }, 200);
      });

      final client = AppleCatalogMetadataClient(
        dio: dio,
        developerTokenProvider: () async => 'dev-jwt',
        storefrontProvider: () async => 'jp',
      );
      final meta = await client.fetchArtist(name: '米津玄師', language: 'ja');
      expect(meta?.title, '米津玄師');
    });
  });

  group('PulsarEntityMetadata.mergeWith', () {
    test(
      'prefers Apple Music primary fields and fills missing facts from Pulsar',
      () {
        const apple = PulsarEntityMetadata(
          urn: 'apple_music:artist:657515',
          title: 'Radiohead',
          artworkUrl: 'https://mzstatic.com/artist/600x600bb.jpg',
          genres: ['Alternative'],
          externalLinks: [
            PulsarExternalLink(
              platform: 'apple_music',
              label: 'Apple Music',
              url: 'https://music.apple.com/us/artist/radiohead/657515',
            ),
          ],
        );
        const pulsar = PulsarEntityMetadata(
          id: 'cat-42',
          title: 'Radiohead',
          subtitle: 'Group · United Kingdom',
          bio: 'English rock band formed in Abingdon.',
          bioSource: 'EN Wikipedia',
          artworkUrl: 'https://coverartarchive.org/old.jpg',
          genres: ['Alternative', 'Art Rock'],
          artist: PulsarArtistProfile(
            mbid: 'mbid-1',
            type: 'Group',
            area: 'United Kingdom',
            born: '1985',
          ),
          externalLinks: [
            PulsarExternalLink(
              platform: 'wikipedia',
              label: 'Wikipedia',
              url: 'https://en.wikipedia.org/wiki/Radiohead',
            ),
          ],
        );

        final merged = apple.mergeWith(pulsar);
        expect(merged.id, 'cat-42');
        expect(merged.artworkUrl, 'https://mzstatic.com/artist/600x600bb.jpg');
        expect(merged.bio, 'English rock band formed in Abingdon.');
        expect(merged.bioSource, 'EN Wikipedia');
        expect(merged.artist?.type, 'Group');
        expect(merged.artist?.born, '1985');
        expect(merged.genres, ['Alternative', 'Art Rock']);
        expect(merged.externalLinks, hasLength(2));
      },
    );
  });

  group('PulsarClient.submitCatalogMetadata', () {
    test(
      'POSTs enriched metadata to /pulsar/catalog for web previewing',
      () async {
        RequestOptions? recorded;
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) async {
          recorded = options;
          return _MockDioAdapter.json({
            'id': 'cat-99',
            'domain': 'music',
            'provider': 'apple_music',
            'provider_key': 'apple_music:artist:657515',
            'title': 'Radiohead',
            'artwork_url': 'https://mzstatic.com/artist/600x600bb.jpg',
          }, 201);
        });
        final client = PulsarClient(
          dio: dio,
          baseUrl: 'https://api.solian.app',
        );

        final item = await client.submitCatalogMetadata(
          const OAuthSession(accessToken: 'tok'),
          const PulsarEntityMetadata(
            urn: 'apple_music:artist:657515',
            title: 'Radiohead',
            artworkUrl: 'https://mzstatic.com/artist/600x600bb.jpg',
            genres: ['Alternative'],
            bio: 'English rock band.',
          ),
        );

        expect(recorded!.method, 'POST');
        expect(recorded!.path, 'https://api.solian.app/pulsar/catalog');
        final body = recorded!.data as Map<String, dynamic>;
        expect(body['provider'], 'apple_music');
        expect(body['provider_key'], 'apple_music:artist:657515');
        expect(
          body['artwork_url'],
          'https://mzstatic.com/artist/600x600bb.jpg',
        );
        expect(body['genres'], ['Alternative']);
        expect(item.id, 'cat-99');
      },
    );
  });

  group('AppleMusicSource.artists catalog portrait enrichment', () {
    test(
      'populates artId from include=catalog and batched /v1/catalog artists',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((request) async {
          request.response.headers.contentType = ContentType.json;
          if (request.uri.path == '/v1/me/library/artists') {
            expect(request.uri.queryParameters['include'], 'catalog');
            request.response.write(
              jsonEncode({
                'data': [
                  {
                    'id': 'r.1',
                    'type': 'library-artists',
                    'attributes': {'name': 'Orville Peck'},
                    'relationships': {
                      'catalog': {
                        'data': [
                          {
                            'id': '1450000001',
                            'type': 'artists',
                            'attributes': {
                              'artwork': {
                                'url':
                                    'https://mzstatic.com/inline/{w}x{h}bb.jpg',
                              },
                            },
                          },
                        ],
                      },
                    },
                  },
                  {
                    'id': 'r.2',
                    'type': 'library-artists',
                    'attributes': {'name': 'Radiohead'},
                    'relationships': {
                      'catalog': {
                        'data': [
                          {'id': '657515', 'type': 'artists'},
                        ],
                      },
                    },
                  },
                ],
              }),
            );
          } else if (request.uri.path == '/v1/me/storefront') {
            request.response.write(
              jsonEncode({
                'data': [
                  {'id': 'us', 'type': 'storefronts'},
                ],
              }),
            );
          } else if (request.uri.path == '/v1/catalog/us/artists') {
            expect(request.uri.queryParameters['ids'], '657515');
            request.response.write(
              jsonEncode({
                'data': [
                  {
                    'id': '657515',
                    'type': 'artists',
                    'attributes': {
                      'artwork': {
                        'url': 'https://mzstatic.com/batched/{w}x{h}bb.jpg',
                      },
                    },
                  },
                ],
              }),
            );
          } else {
            request.response.statusCode = 404;
            request.response.write('{}');
          }
          await request.response.close();
        });

        final source = AppleMusicSource(
          SourceConfig(
            id: 'apple-1',
            kind: LibraryKind.appleMusic,
            baseUrl: 'http://127.0.0.1:${server.port}',
            displayName: 'Apple Music',
            auth: const {'developerToken': 'dev', 'userToken': 'usr'},
          ),
        );

        final artists = await source.artists();
        expect(artists, hasLength(2));
        expect(artists[0].artId, 'https://mzstatic.com/inline/{w}x{h}bb.jpg');
        expect(artists[1].artId, 'https://mzstatic.com/batched/{w}x{h}bb.jpg');
      },
    );
  });
}
