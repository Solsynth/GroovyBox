import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_query.dart';
import 'package:groovy_box/library/lyrics_store.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/library/plugins/plugin_source.dart';
import 'package:groovy_box/library/source.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubDio implements HttpClientAdapter {
  _StubDio(this.respond);

  final ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final Directory root;

  @override
  Future<String?> getApplicationSupportPath() async => root.path;

  @override
  Future<String?> getTemporaryPath() async => root.path;
}

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;

  Future<PluginHost> boot(ResponseBody Function(RequestOptions) respond) async {
    support = Directory.systemTemp.createTempSync('groovybox_support_');
    addTearDown(() => support.deleteSync(recursive: true));
    PathProviderPlatform.instance = _FakePathProvider(support);
    SharedPreferences.setMockInitialValues({});
    final client = Dio()..httpClientAdapter = _StubDio(respond);
    final host = PluginHost(dio: client);
    PluginHost.instance = host;
    await host.boot();
    addTearDown(() {
      host.controller.dispose();
      PluginHost.instance = null;
    });
    return host;
  }

  _StubDio stubOf(PluginHost host) => host.dio.httpClientAdapter as _StubDio;

  test(
    'the NetEase bridge is an installed plugin, not a declaration',
    () async {
      final host = await boot((options) => _json({'code': 200}));
      final folder = Directory('plugins/netease').absolute.path;
      expect(await host.installFromFolder(folder), isTrue);

      final netease = host.providers.singleWhere(
        (provider) => provider.providerId == 'netease',
      );
      expect(netease.pluginId, 'dev.groovybox.netease');
      // A JS plugin declares no builtinKind; that field is only for the app's
      // own migration declarations.
      expect(netease.builtinKind, isNull);
      expect(netease.functions, contains('qrPrepare'));
      expect(netease.functions, contains('streamUri'));

      // An installed plugin shadows the built-in declaration of the same ids.
      final merged = pluginProvidersWithBuiltins([netease]);
      expect(
        merged.where((provider) => provider.providerId == 'netease'),
        hasLength(1),
      );
      expect(
        merged.singleWhere((provider) => provider.providerId == 'netease'),
        same(netease),
      );
    },
  );

  test('the NetEase plugin maps a bridge search and mints a stream', () async {
    final host = await boot((options) {
      if (options.uri.path == '/cloudsearch') {
        return _json({
          'code': 200,
          'result': {
            'songs': [
              {
                'id': 42,
                'name': '晴天',
                'ar': [
                  {'id': 7, 'name': '周杰伦'},
                ],
                'al': {
                  'id': 9,
                  'name': '叶惠美',
                  'picUrl': '//p1.music.126.net/a.jpg',
                },
                'dt': 269000,
                'no': 3,
                'cd': '01',
                'publishTime': 1057017600000,
              },
            ],
          },
        });
      }
      if (options.uri.path == '/song/url/v1') {
        return _json({
          'code': 200,
          'data': [
            {'url': 'https://m10.music.126.net/song.mp3', 'time': 269000},
          ],
        });
      }
      return _json({'code': 200});
    });

    expect(
      await host.installFromFolder(Directory('plugins/netease').absolute.path),
      isTrue,
    );

    final source = PluginSource(
      const SourceConfig(
        id: 'plugin-1',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.netease',
        displayName: 'NetEase',
        auth: {
          'providerId': 'netease',
          'bridge': 'https://bridge.test',
          'cookie': 'MUSIC_U=1',
        },
        streaming: true,
      ),
      host: host,
    );

    final songs = await source.searchCatalogue('晴天');
    expect(songs, hasLength(1));
    expect(songs.single.title, '晴天');
    expect(songs.single.id, '42');
    expect(songs.single.artist, '周杰伦');
    expect(songs.single.album, '叶惠美');
    expect(
      songs.single.artId,
      'https://p1.music.126.net/a.jpg?param={size}y{size}',
    );

    final request = stubOf(host).requests.single;
    expect(request.uri.host, 'bridge.test');
    expect(request.uri.queryParameters['keywords'], '晴天');
    expect(request.uri.queryParameters['cookie'], 'MUSIC_U=1');

    final uri = await source.resolveStreamUri(songs.single);
    expect(uri.toString(), 'https://m10.music.126.net/song.mp3');
  });

  test(
    'the YouTube Music plugin bootstraps a visitor and maps a search',
    () async {
      final host = await boot((options) {
        if (options.uri.path.endsWith('/visitor_id')) {
          return _json({
            'responseContext': {'visitorData': 'visitor-1'},
          });
        }
        if (options.uri.path.endsWith('/search')) {
          return _json({
            'contents': {
              'section': {
                'musicResponsiveListItemRenderer': {
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {
                              'text': 'Yellow',
                              'navigationEndpoint': {
                                'watchEndpoint': {'videoId': 'vid-1'},
                              },
                            },
                          ],
                        },
                      },
                    },
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {
                              'text': 'Coldplay',
                              'navigationEndpoint': {
                                'browseEndpoint': {'browseId': 'UC-coldplay'},
                              },
                            },
                            {'text': ' • '},
                            {
                              'text': 'Parachutes',
                              'navigationEndpoint': {
                                'browseEndpoint': {
                                  'browseId': 'MPREb_parachutes',
                                },
                              },
                            },
                          ],
                        },
                      },
                    },
                  ],
                  'fixedColumns': [
                    {
                      'musicResponsiveListItemFixedColumnRenderer': {
                        'text': {
                          'runs': [
                            {'text': '4:29'},
                          ],
                        },
                      },
                    },
                  ],
                  'thumbnail': {
                    'musicThumbnailRenderer': {
                      'thumbnail': {
                        'thumbnails': [
                          {
                            'url': 'https://img.test/a=w120-h120-l90-rj',
                            'width': 120,
                          },
                        ],
                      },
                    },
                  },
                  'navigationEndpoint': {
                    'watchEndpoint': {'videoId': 'vid-1'},
                  },
                },
              },
            },
          });
        }
        return _json({});
      });

      expect(
        await host.installFromFolder(
          Directory('plugins/ytmusic').absolute.path,
        ),
        isTrue,
      );

      final source = PluginSource(
        const SourceConfig(
          id: 'plugin-2',
          kind: LibraryKind.plugin,
          baseUrl: 'dev.groovybox.youtube-music',
          displayName: 'YouTube Music',
          auth: {'providerId': 'youtube-music'},
          streaming: true,
        ),
        host: host,
      );

      final songs = await source.searchCatalogue('Yellow');
      expect(songs, hasLength(1));
      expect(songs.single.id, 'vid-1');
      expect(songs.single.title, 'Yellow');
      expect(songs.single.artist, 'Coldplay');
      expect(songs.single.album, 'Parachutes');
      expect(songs.single.albumId, 'MPREb_parachutes');
      expect(songs.single.duration, const Duration(minutes: 4, seconds: 29));
      expect(songs.single.artId, 'https://img.test/a=w{size}-l90-rj');

      // The visitor bootstrap is one request, then the search itself.
      expect(stubOf(host).requests, hasLength(2));
      expect(stubOf(host).requests.first.uri.path, endsWith('/visitor_id'));
      expect(stubOf(host).requests.last.uri.path, endsWith('/search'));
    },
  );

  test('the YouTube Music plugin resolves an audio stream', () async {
    final host = await boot((options) {
      if (options.uri.path.endsWith('/player')) {
        return _json({
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            'adaptiveFormats': [
              {
                'mimeType': 'audio/mp4',
                'url': 'https://googlevideo.test/audio',
                'averageBitrate': 128000,
              },
            ],
          },
        });
      }
      return _json({
        'responseContext': {'visitorData': 'visitor-1'},
      });
    });

    expect(
      await host.installFromFolder(Directory('plugins/ytmusic').absolute.path),
      isTrue,
    );

    final source = PluginSource(
      const SourceConfig(
        id: 'plugin-3',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.youtube-music',
        displayName: 'YouTube Music',
        auth: {'providerId': 'youtube-music'},
        streaming: true,
      ),
      host: host,
    );

    final uri = await source.resolveStreamUri(
      const LibrarySong(
        sourceId: 'plugin-3',
        id: 'vid-1',
        title: 'Yellow',
        duration: Duration(minutes: 4),
      ),
    );
    expect(uri.toString(), 'https://googlevideo.test/audio');
    expect(
      source.streamHeaders(
        const LibrarySong(
          sourceId: 'plugin-3',
          id: 'vid-1',
          title: 'Yellow',
          duration: Duration(minutes: 4),
        ),
      ),
      contains('User-Agent'),
    );
  });

  test('the NetEase plugin answers the full account capability set', () async {
    final host = await boot((options) {
      final path = options.uri.path;
      final type = options.uri.queryParameters['type'];
      if (path == '/cloudsearch') {
        if (type == '10') {
          return _json({
            'code': 200,
            'result': {
              'albums': [
                {
                  'id': 9,
                  'name': '叶惠美',
                  'artist': {'id': 7, 'name': '周杰伦'},
                },
              ],
            },
          });
        }
        if (type == '1000') {
          return _json({
            'code': 200,
            'result': {
              'playlists': [
                {
                  'id': 5,
                  'name': 'Mine',
                  'creator': {'nickname': 'me'},
                },
              ],
            },
          });
        }
        return _json({
          'code': 200,
          'result': {
            'songs': [
              {
                'id': 42,
                'name': '晴天',
                'ar': [
                  {'id': 7, 'name': '周杰伦'},
                ],
                'al': {
                  'id': 9,
                  'name': '叶惠美',
                  'picUrl': 'http://p1.music.126.net/a.jpg',
                },
                'dt': 269000,
                'tns': ['Qing Tian'],
              },
            ],
          },
        });
      }
      if (path == '/likelist') {
        return _json({
          'code': 200,
          'ids': [42],
        });
      }
      if (path == '/album') {
        return _json({
          'code': 200,
          'album': {
            'id': 9,
            'name': '叶惠美',
            'size': 11,
            'publishTime': 1057017600000,
            'artist': {'id': 7, 'name': '周杰伦'},
            'picUrl': 'http://p1.music.126.net/a.jpg',
            // The real bridge leaves this empty and answers the tracks at
            // the top level, which is what albumSongs must read.
            'songs': [],
          },
          'songs': [
            {
              'id': 42,
              'name': '晴天',
              'no': 1,
              'ar': [
                {'id': 7, 'name': '周杰伦'},
              ],
              'al': {'id': 9, 'name': '叶惠美'},
              'dt': 269000,
            },
          ],
        });
      }
      if (path == '/song/detail') {
        return _json({
          'code': 200,
          'songs': [
            {
              'id': 42,
              'name': '晴天',
              'ar': [
                {'id': 7, 'name': '周杰伦'},
              ],
              'al': {'id': 9, 'name': '叶惠美'},
              'dt': 269000,
            },
          ],
        });
      }
      if (path == '/user/account') {
        return _json({
          'code': 200,
          'profile': {'userId': 9, 'nickname': 'me'},
        });
      }
      if (path == '/user/playlist') {
        return _json({
          'code': 200,
          'playlist': [
            {
              'id': 5,
              'userId': 9,
              'name': 'Mine',
              'trackCount': 1,
              'creator': {'nickname': 'me'},
            },
          ],
        });
      }
      if (path == '/recommend/songs') {
        return _json({
          'code': 200,
          'data': {
            'dailySongs': [
              {
                'id': 42,
                'name': '晴天',
                'ar': [
                  {'id': 7, 'name': '周杰伦'},
                ],
                'al': {'id': 9, 'name': '叶惠美'},
                'dt': 269000,
              },
            ],
          },
        });
      }
      if (path == '/recommend/resource') {
        return _json({
          'code': 200,
          'recommend': [
            {
              'id': 5,
              'name': 'Mine',
              'creator': {'nickname': 'me'},
            },
          ],
        });
      }
      if (path == '/personal_fm') {
        return _json({
          'code': 200,
          'data': [
            {'id': 42, 'name': '晴天', 'dt': 269000},
          ],
        });
      }
      if (path == '/album/newest') {
        return _json({
          'code': 200,
          'albums': [
            {'id': 9, 'name': '叶惠美'},
          ],
        });
      }
      if (path == '/toplist') {
        return _json({
          'code': 200,
          'list': [
            {'id': 5, 'name': 'Mine'},
          ],
        });
      }
      if (path == '/lyric') {
        return _json({
          'code': 200,
          'lrc': {'lyric': '[00:01.00]line'},
          'tlyric': {'lyric': '[00:01.00]翻译'},
        });
      }
      if (path == '/simi/song') {
        return _json({
          'code': 200,
          'songs': [
            {'id': 43, 'name': '七里香', 'dt': 200000},
          ],
        });
      }
      return _json({'code': 200});
    });

    expect(
      await host.installFromFolder(Directory('plugins/netease').absolute.path),
      isTrue,
    );

    final source = pluginSourceFor(
      const SourceConfig(
        id: 'plugin-1',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.netease',
        displayName: 'NetEase',
        auth: {
          'providerId': 'netease',
          'bridge': 'https://bridge.test',
          'cookie': 'MUSIC_U=1',
        },
        streaming: true,
      ),
      host: host,
    );

    expect(source, isA<RatedSource>());
    expect(source, isA<ExtendableSource>());
    expect(source, isA<SimilarSource>());
    expect(source, isA<LyricsQuerySource>());
    expect(source, isA<CuratedSource>());

    // The path the app itself takes — a stored config through the provider
    // declaration — lands on the same capability-aware source.
    final resolved = librarySourceFromConfig(source.config);
    expect(resolved, isA<ExtendableSource>());
    expect(resolved, isA<LyricsQuerySource>());

    const song = LibrarySong(
      sourceId: 'plugin-1',
      id: '42',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      duration: Duration(milliseconds: 269000),
    );

    final favourites = await source.favouriteSongs();
    expect(favourites, hasLength(1));
    expect(await source.isFavourite(song), isTrue);
    await source.setFavourite(song, value: true);

    // The album detail and its tracks come from one endpoint; the tracks are
    // at the top level of the answer, not inside the album object.
    final album = await source.album('9');
    expect(album, isNotNull);
    expect(album!.name, '叶惠美');
    expect(album.artist, '周杰伦');
    expect(album.songCount, 11);
    expect(album.year, 2003);

    final albumSongs = await source.albumSongs('9');
    expect(albumSongs, hasLength(1));
    expect(albumSongs.single.id, '42');
    expect(albumSongs.single.title, '晴天');
    expect(albumSongs.single.albumId, '9');

    final similar = await source.similarSongs(song);
    expect(similar.single.title, '七里香');

    final shelves = await source.landingShelves();
    expect(shelves, hasLength(5));
    expect(shelves.first.featured, isTrue);

    final catalog = await source.searchCatalog('晴天');
    expect(catalog.songs, hasLength(1));
    expect(catalog.albums.single.name, '叶惠美');
    expect(catalog.playlists.single.name, 'Mine');
    expect(await source.addToLibrary(CatalogKind.songs, ['42']), 1);

    final editable = await source.editablePlaylists();
    expect(editable.single.id, '5');
    await source.addToPlaylist(editable.single, song);

    final freeLyrics = await source.lyrics(song);
    expect(freeLyrics.lines, isNotEmpty);
    expect(freeLyrics.lines.first.translation, isNotNull);

    final lookup = await source.findLyrics(
      const LyricsRequest(
        sourceId: 'local',
        id: 'local-1',
        title: '晴天',
        artist: '周杰伦',
        duration: Duration(milliseconds: 269000),
      ),
    );
    expect(lookup.settled, isTrue);
    expect(lookup.result, isNotNull);
    expect(lookup.result!.origin, LyricsOrigin.netease);
    expect(lookup.result!.lyrics.lines, isNotEmpty);

    final manual = await source.searchLyrics('晴天');
    expect(manual, isNotNull);
    expect(manual, isNotEmpty);
  });

  test(
    'the YouTube Music plugin answers the full account capability set',
    () async {
      final host = await boot((options) {
        final path = options.uri.path;
        if (path.endsWith('/visitor_id')) {
          return _json({
            'responseContext': {'visitorData': 'visitor-1'},
          });
        }
        if (path.endsWith('/browse')) {
          final body = jsonDecode(options.data as String) as Map;
          final browseId = body['browseId'];
          if (browseId == 'VLLM') {
            return _json({
              'contents': {
                'musicResponsiveListItemRenderer': {
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {
                              'text': 'Yellow',
                              'navigationEndpoint': {
                                'watchEndpoint': {'videoId': 'vid-1'},
                              },
                            },
                          ],
                        },
                      },
                    },
                  ],
                  'navigationEndpoint': {
                    'watchEndpoint': {'videoId': 'vid-1'},
                  },
                },
              },
            });
          }
          if (browseId == 'FEmusic_liked_playlists') {
            return _json({
              'contents': {
                'musicTwoRowItemRenderer': {
                  'navigationEndpoint': {
                    'browseEndpoint': {'browseId': 'VLplaylist-1'},
                  },
                  'title': {
                    'runs': [
                      {'text': 'Mine'},
                    ],
                  },
                },
              },
            });
          }
          if (browseId == 'FEmusic_home') {
            return _json({
              'contents': {
                'musicCarouselShelfRenderer': {
                  'header': {
                    'musicCarouselShelfBasicHeaderRenderer': {
                      'title': {
                        'runs': [
                          {'text': 'Shelf'},
                        ],
                      },
                    },
                  },
                  'contents': {
                    'musicResponsiveListItemRenderer': {
                      'flexColumns': [
                        {
                          'musicResponsiveListItemFlexColumnRenderer': {
                            'text': {
                              'runs': [
                                {
                                  'text': 'Yellow',
                                  'navigationEndpoint': {
                                    'watchEndpoint': {'videoId': 'vid-1'},
                                  },
                                },
                              ],
                            },
                          },
                        },
                      ],
                      'navigationEndpoint': {
                        'watchEndpoint': {'videoId': 'vid-1'},
                      },
                    },
                  },
                },
              },
            });
          }
          return _json({'contents': {}});
        }
        if (path.endsWith('/account/account_menu')) {
          return _json({
            'actions': [
              {
                'openPopupAction': {
                  'popup': {
                    'multiPageMenuRenderer': {
                      'header': {
                        'activeAccountHeaderRenderer': {
                          'accountName': {
                            'runs': [
                              {'text': 'Listener'},
                            ],
                          },
                        },
                      },
                    },
                  },
                },
              },
            ],
          });
        }
        if (path.endsWith('/next')) {
          return _json({
            'contents': {
              'playlistPanelVideoRenderer': {
                'videoId': 'vid-2',
                'title': {
                  'runs': [
                    {'text': 'Next'},
                  ],
                },
                'longBylineText': {
                  'runs': [
                    {'text': 'Coldplay'},
                  ],
                },
                'lengthText': {
                  'runs': [
                    {'text': '3:30'},
                  ],
                },
              },
            },
          });
        }
        if (path.endsWith('/search')) {
          return _json({
            'contents': {
              'musicResponsiveListItemRenderer': {
                'flexColumns': [
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {
                            'text': 'Yellow',
                            'navigationEndpoint': {
                              'watchEndpoint': {'videoId': 'vid-1'},
                            },
                          },
                        ],
                      },
                    },
                  },
                ],
                'navigationEndpoint': {
                  'watchEndpoint': {'videoId': 'vid-1'},
                },
              },
            },
          });
        }
        return _json({});
      });

      expect(
        await host.installFromFolder(
          Directory('plugins/ytmusic').absolute.path,
        ),
        isTrue,
      );

      final source = pluginSourceFor(
        const SourceConfig(
          id: 'plugin-2',
          kind: LibraryKind.plugin,
          baseUrl: 'dev.groovybox.youtube-music',
          displayName: 'YouTube Music',
          auth: {
            'providerId': 'youtube-music',
            'cookie': 'SAPISID=abc; __Secure-3PAPISID=abc',
          },
          streaming: true,
        ),
        host: host,
      );

      expect(source, isA<RatedSource>());
      expect(source, isA<ExtendableSource>());
      expect(source, isA<SimilarSource>());
      expect(source, isA<CuratedSource>());
      expect(source, isNot(isA<LyricsQuerySource>()));

      const song = LibrarySong(
        sourceId: 'plugin-2',
        id: 'vid-1',
        title: 'Yellow',
        duration: Duration(minutes: 4),
      );

      final favourites = await source.favouriteSongs();
      expect(favourites, hasLength(1));
      expect(await source.isFavourite(song), isTrue);
      await source.setFavourite(song, value: true);

      final similar = await source.similarSongs(song);
      expect(similar.single.id, 'vid-2');

      final shelves = await source.landingShelves();
      expect(shelves.single.title, 'Shelf');

      final catalog = await source.searchCatalog('Yellow');
      expect(catalog.songs, isNotEmpty);

      final editable = await source.editablePlaylists();
      expect(editable.single.id, 'playlist-1');
      await source.addToPlaylist(editable.single, song);
      expect(await source.addToLibrary(CatalogKind.songs, ['vid-1']), 1);
    },
  );
}
