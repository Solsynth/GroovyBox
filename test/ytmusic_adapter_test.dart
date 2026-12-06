import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/source_identity.dart';
import 'package:groovy_box/library/ytmusic_adapter.dart';

/// Minimal local InnerTube server for exercising [YoutubeMusicAdapter] and
/// [YoutubeMusicSource] without hitting the network.
class _FakeYoutubeMusic {
  _FakeYoutubeMusic(this._server);

  final HttpServer _server;

  bool accountAccepted = true;
  bool visionosUnplayable = false;
  int playerCalls = 0;

  final List<({String path, Map<String, dynamic> body, HttpHeaders headers})>
  requests = [];

  static Future<_FakeYoutubeMusic> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeYoutubeMusic(server);
    server.listen(fake._handle);
    return fake;
  }

  String get apiRoot => 'http://127.0.0.1:${_server.port}/youtubei/v1';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final rawBody = await utf8.decoder.bind(request).join();
    final body = rawBody.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(rawBody) as Map);
    final endpoint = request.uri.path.replaceFirst('/youtubei/v1/', '');
    requests.add((path: endpoint, body: body, headers: request.headers));

    final response = request.response;
    response.headers.contentType = ContentType.json;

    switch (endpoint) {
      case 'visitor_id':
        response.write(
          jsonEncode({
            'responseContext': {'visitorData': 'visitor-test'},
          }),
        );

      case 'account/account_menu':
        if (!accountAccepted ||
            request.headers.value('authorization') == null) {
          response.write(jsonEncode({'actions': []}));
        } else {
          response.write(
            jsonEncode({
              'actions': [
                {
                  'openPopupAction': {
                    'popup': {
                      'multiPageMenuRenderer': {
                        'header': {
                          'activeAccountHeaderRenderer': {
                            'accountName': {
                              'runs': [
                                {'text': 'Alice Music'},
                              ],
                            },
                          },
                        },
                      },
                    },
                  },
                },
              ],
            }),
          );
        }

      case 'browse':
        response.write(
          jsonEncode(_browseResponse(body['browseId'] as String?)),
        );

      case 'search':
        response.write(jsonEncode(_searchResponse(body['params'] as String?)));

      case 'next':
        response.write(jsonEncode(_nextResponse()));

      case 'player':
        playerCalls++;
        final clientName =
            ((body['context'] as Map?)?['client'] as Map?)?['clientName']
                as String?;
        if (visionosUnplayable && clientName == 'VISIONOS') {
          response.write(
            jsonEncode({
              'playabilityStatus': {
                'status': 'UNPLAYABLE',
                'reason': 'Not available on visionOS',
              },
            }),
          );
        } else {
          final expire = (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 3600;
          final payload = <String, dynamic>{
            'playabilityStatus': {'status': 'OK'},
            'streamingData': {
              'formats': [
                {
                  'itag': 18,
                  'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
                  'width': 640,
                  'height': 360,
                  'averageBitrate': 500000,
                  'url': 'https://cdn.example/muxed?expire=$expire',
                },
              ],
              'adaptiveFormats': [
                {
                  'itag': 249,
                  'mimeType': 'audio/webm; codecs="opus"',
                  'averageBitrate': 50000,
                  'url': 'https://cdn.example/low?expire=$expire',
                },
                {
                  'itag': 251,
                  'mimeType': 'audio/webm; codecs="opus"',
                  'averageBitrate': 160000,
                  'url': 'https://cdn.example/high-$clientName?expire=$expire',
                },
                {
                  'itag': 137,
                  'mimeType': 'video/mp4',
                  'averageBitrate': 2000000,
                  'url': 'https://cdn.example/video?expire=$expire',
                },
              ],
            },
          };
          if (body['videoId'] == 'vid-captions-1') {
            final base = 'http://127.0.0.1:${_server.port}/youtubei/v1';
            payload['captions'] = {
              'playerCaptionsTracklistRenderer': {
                'captionTracks': [
                  {'languageCode': 'en', 'baseUrl': '$base/timedtext?lang=en'},
                  {
                    'languageCode': 'en',
                    'kind': 'asr',
                    'baseUrl': '$base/timedtext?lang=en&kind=asr',
                  },
                ],
              },
            };
          }
          response.write(jsonEncode(payload));
        }

      case 'timedtext':
        response.headers.contentType = ContentType(
          'text',
          'xml',
          charset: 'utf-8',
        );
        response.write(
          '<?xml version="1.0" encoding="utf-8" ?><timedtext format="3">'
          '<body>'
          '<p t="1000" d="2000">♪ First caption line ♪</p>'
          '<p t="3000" d="2000">Second &amp; caption</p>'
          '</body></timedtext>',
        );

      case 'like/like':
      case 'like/removelike':
      case 'browse/edit_playlist':
        response.write(jsonEncode({'status': 'STATUS_SUCCEEDED'}));

      default:
        response.statusCode = 404;
        response.write(jsonEncode({'error': 'unknown endpoint $endpoint'}));
    }

    await response.close();
  }

  Map<String, dynamic> _browseResponse(String? browseId) {
    return switch (browseId) {
      'FEmusic_home' => {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Quick picks'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              _songItem(
                                videoId: 'vid-home-1',
                                title: 'Home Track',
                                artist: 'Home Artist',
                                artistId: 'UCartist1',
                                album: 'Home Album',
                                albumId: 'MPREb_home1',
                                duration: '3:45',
                              ),
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      },
      'FEmusic_liked_playlists' => {
        'contents': [
          _playlistTwoRow(
            browseId: 'VLLM',
            title: 'Liked Music',
            owner: 'YouTube Music',
          ),
          _playlistTwoRow(
            browseId: 'VLPL_custom1',
            title: 'Late Night',
            owner: 'Alice',
          ),
        ],
      },
      'FEmusic_liked_albums' => {
        'contents': [
          _albumTwoRow(
            browseId: 'MPREb_alb1',
            title: 'Midnight Echoes',
            artist: 'Neon Wave',
            year: '2024',
          ),
        ],
      },
      'FEmusic_library_corpus_track_artists' => {
        'contents': [
          {
            'musicResponsiveListItemRenderer': {
              'navigationEndpoint': {
                'browseEndpoint': {'browseId': 'UCartist1'},
              },
              'flexColumns': [
                {
                  'musicResponsiveListItemFlexColumnRenderer': {
                    'text': {
                      'runs': [
                        {'text': 'Neon Wave'},
                      ],
                    },
                  },
                },
              ],
              'thumbnail': _thumb(
                'https://lh3.googleusercontent.com/art=w120-h120-l90-rj',
              ),
            },
          },
        ],
      },
      'VLLM' => {
        'contents': [
          _songItem(
            videoId: 'vid-liked-1',
            title: 'Starlight',
            artist: 'Neon Wave',
            artistId: 'UCartist1',
            album: 'Midnight Echoes',
            albumId: 'MPREb_alb1',
            duration: '4:10',
          ),
        ],
      },
      'VLPL_custom1' => {
        'contents': [
          _songItem(
            videoId: 'vid-pl-1',
            title: 'City Rain',
            artist: 'LoFi Cat',
            artistId: 'UCartist2',
            duration: '2:30',
          ),
        ],
      },
      'MPREb_alb1' => {
        'header': {
          'musicDetailHeaderRenderer': {
            'title': {
              'runs': [
                {'text': 'Midnight Echoes'},
              ],
            },
            'subtitle': {
              'runs': [
                {'text': 'Album'},
                {'text': ' • '},
                {'text': 'Neon Wave'},
                {'text': ' • '},
                {'text': '2024'},
              ],
            },
            'thumbnail': _thumb(
              'https://lh3.googleusercontent.com/cov=w226-h226-l90-rj',
            ),
          },
        },
        'contents': [
          {
            'playlistId': 'OLAK5uy_album_pl1',
            ..._songItem(
              videoId: 'vid-alb-1',
              title: 'Opening Track',
              duration: '3:05',
            ),
          },
        ],
      },
      'UCartist1' => {
        'contents': [
          _albumTwoRow(
            browseId: 'MPREb_alb1',
            title: 'Midnight Echoes',
            artist: 'Neon Wave',
            year: '2024',
          ),
        ],
      },
      'MPLYt_lyrics1' => {
        'contents': {
          'musicDescriptionShelfRenderer': {
            'description': {
              'runs': [
                {'text': 'Line one\nLine two\n'},
              ],
            },
          },
        },
      },
      _ => {'contents': []},
    };
  }

  Map<String, dynamic> _searchResponse(String? params) {
    if (params == 'agIYAw%3D%3D') {
      return {
        'contents': [
          _songItem(
            videoId: 'vid-lib-hit',
            title: 'Library Hit',
            artist: 'Neon Wave',
            duration: '3:20',
          ),
        ],
      };
    }
    if (params == 'EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D') {
      return {
        'contents': [
          _albumTwoRow(
            browseId: 'MPREb_search1',
            title: 'Search Album',
            artist: 'Search Artist',
            year: '2023',
          ),
        ],
      };
    }
    if (params == 'EgeKAQQoAEABagoQAxAEEAkQChAF') {
      return {
        'contents': [
          _playlistTwoRow(
            browseId: 'VLPL_search1',
            title: 'Search Playlist',
            owner: 'Curator',
          ),
        ],
      };
    }
    return {
      'contents': [
        _songItem(
          videoId: 'vid-cat-hit',
          title: 'Catalog Hit',
          artist: 'Global Artist',
          artistId: 'UCglobal1',
          album: 'Global Album',
          albumId: 'MPREb_global1',
          duration: '3:55',
          musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
        ),
      ],
    };
  }

  Map<String, dynamic> _nextResponse() => {
    'contents': {
      'singleColumnMusicWatchNextResultsRenderer': {
        'tabbedRenderer': {
          'watchNextTabbedResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'title': 'Up next',
                  'content': {
                    'musicQueueRenderer': {
                      'content': {
                        'playlistPanelRenderer': {
                          'contents': [
                            {
                              'playlistPanelVideoRenderer': {
                                'videoId': 'vid-radio-1',
                                'title': {
                                  'runs': [
                                    {'text': 'Radio Neighbour'},
                                  ],
                                },
                                'longBylineText': {
                                  'runs': [
                                    {
                                      'text': 'Radio Artist',
                                      'navigationEndpoint': {
                                        'browseEndpoint': {
                                          'browseId': 'UCradio1',
                                        },
                                      },
                                    },
                                    {'text': ' • '},
                                    {
                                      'text': 'Radio Album',
                                      'navigationEndpoint': {
                                        'browseEndpoint': {
                                          'browseId': 'MPREb_radio1',
                                        },
                                      },
                                    },
                                  ],
                                },
                                'lengthText': {
                                  'runs': [
                                    {'text': '4:02'},
                                  ],
                                },
                                'thumbnail': {
                                  'thumbnails': [
                                    {
                                      'url': 'https://lh3.googleusercontent.com/r=w120-h120-l90-rj',
                                      'width': 120,
                                    },
                                  ],
                                },
                              },
                            },
                          ],
                        },
                      },
                    },
                  },
                },
              },
              {
                'tabRenderer': {
                  'title': 'Lyrics',
                  'endpoint': {
                    'browseEndpoint': {'browseId': 'MPLYt_lyrics1'},
                  },
                },
              },
            ],
          },
        },
      },
    },
  };

  static Map<String, dynamic> _thumb(String url) => {
    'musicThumbnailRenderer': {
      'thumbnail': {
        'thumbnails': [
          {'url': url, 'width': 226},
        ],
      },
    },
  };

  static Map<String, dynamic> _songItem({
    required String videoId,
    required String title,
    String? artist,
    String? artistId,
    String? album,
    String? albumId,
    String? duration,
    String? musicVideoType,
  }) {
    final secondRuns = <Map<String, dynamic>>[];
    if (artist != null) {
      secondRuns.add({
        'text': artist,
        if (artistId != null)
          'navigationEndpoint': {
            'browseEndpoint': {'browseId': artistId},
          },
      });
    }
    if (album != null) {
      if (secondRuns.isNotEmpty) secondRuns.add({'text': ' • '});
      secondRuns.add({
        'text': album,
        if (albumId != null)
          'navigationEndpoint': {
            'browseEndpoint': {'browseId': albumId},
          },
      });
    }
    if (duration != null) {
      if (secondRuns.isNotEmpty) secondRuns.add({'text': ' • '});
      secondRuns.add({'text': duration});
    }
    return {
      'musicResponsiveListItemRenderer': {
        'playlistItemData': {'videoId': videoId},
        'flexColumns': [
          {
            'musicResponsiveListItemFlexColumnRenderer': {
              'text': {
                'runs': [
                  {
                    'text': title,
                    if (musicVideoType != null)
                      'navigationEndpoint': {
                        'watchEndpoint': {
                          'videoId': videoId,
                          'watchEndpointMusicSupportedConfigs': {
                            'watchEndpointMusicConfig': {
                              'musicVideoType': musicVideoType,
                            },
                          },
                        },
                      },
                  },
                ],
              },
            },
          },
          {
            'musicResponsiveListItemFlexColumnRenderer': {
              'text': {'runs': secondRuns},
            },
          },
        ],
        'thumbnail': _thumb(
          'https://lh3.googleusercontent.com/$videoId=w120-h120-l90-rj',
        ),
      },
    };
  }

  static Map<String, dynamic> _albumTwoRow({
    required String browseId,
    required String title,
    required String artist,
    required String year,
  }) => {
    'musicTwoRowItemRenderer': {
      'navigationEndpoint': {
        'browseEndpoint': {'browseId': browseId},
      },
      'title': {
        'runs': [
          {'text': title},
        ],
      },
      'subtitle': {
        'runs': [
          {'text': 'Album'},
          {'text': ' • '},
          {'text': artist},
          {'text': ' • '},
          {'text': year},
        ],
      },
      'thumbnailRenderer': _thumb(
        'https://lh3.googleusercontent.com/$browseId=w226-h226-l90-rj',
      ),
    },
  };

  static Map<String, dynamic> _playlistTwoRow({
    required String browseId,
    required String title,
    required String owner,
  }) => {
    'musicTwoRowItemRenderer': {
      'navigationEndpoint': {
        'browseEndpoint': {'browseId': browseId},
      },
      'title': {
        'runs': [
          {'text': title},
        ],
      },
      'subtitle': {
        'runs': [
          {'text': 'Playlist'},
          {'text': ' • '},
          {'text': owner},
        ],
      },
      'thumbnailRenderer': _thumb(
        'https://lh3.googleusercontent.com/$browseId=w226-h226-l90-rj',
      ),
    },
  };
}

void main() {
  group('SAPISID auth helpers', () {
    test('extracts SAPISID and falls back to __Secure-3PAPISID', () {
      expect(
        extractSapisid('PREF=1; SAPISID=abc123/xyz; __Secure-3PAPISID=other'),
        'abc123/xyz',
      );
      expect(
        extractSapisid('PREF=1; __Secure-3PAPISID=fallback99'),
        'fallback99',
      );
      expect(extractSapisid('PREF=1; HSID=nope'), isNull);
    });

    test('computes deterministic SAPISIDHASH', () {
      final hash = buildSapisidHash(
        'test-sapisid',
        now: DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000),
      );
      expect(hash, startsWith('SAPISIDHASH 1700000000_'));
      expect(hash.split('_').last.length, 40);
    });
  });

  group('YoutubeMusicAdapter & YoutubeMusicSource', () {
    late _FakeYoutubeMusic fake;
    late YoutubeMusicAdapter adapter;

    setUp(() async {
      fake = await _FakeYoutubeMusic.start();
      adapter = YoutubeMusicAdapter(apiRoot: fake.apiRoot);
    });

    tearDown(() async {
      await fake.close();
    });

    test(
      'guest connect works without cookie and serves catalog & playback',
      () async {
        final config = await adapter.connect(
          baseUrl: '',
          username: '',
          password: '',
        );
        expect(config.kind, LibraryKind.youtubeMusic);
        expect(config.displayName, 'YouTube Music');
        expect(config.auth, isEmpty);
        expect(libraryIdentityKey(config), 'ytmusic');

        final source = adapter.sourceFor(config) as YoutubeMusicSource;
        expect(source.isSignedIn, isFalse);
        expect(source.addressLabel, isEmpty);

        // Personal library reads stay cleanly empty in guest mode.
        expect(await source.playlists(), isEmpty);
        expect(await source.albums(), isEmpty);
        expect(await source.artists(), isEmpty);
        expect(await source.favouriteSongs(), isEmpty);
        expect(await source.editablePlaylists(), isEmpty);

        // Search falls back to catalog in guest mode.
        final hits = await source.search('test');
        expect(hits, hasLength(1));
        expect(hits.first.id, 'vid-cat-hit');
        expect(hits.first.artist, 'Global Artist');
        expect(hits.first.duration, const Duration(minutes: 3, seconds: 55));

        // Writes require signing in.
        await expectLater(
          source.setFavourite(hits.first, value: true),
          throwsA(
            isA<LibraryException>().having(
              (e) => e.messageKey,
              'messageKey',
              'libraryYtMusicSignInRequired',
            ),
          ),
        );
      },
    );

    test(
      'signed-in connect validates cookie and reads personal library',
      () async {
        // Missing SAPISID is rejected immediately.
        await expectLater(
          adapter.connect(baseUrl: '', username: '', password: 'PREF=1'),
          throwsA(
            isA<LibraryException>().having(
              (e) => e.messageKey,
              'messageKey',
              'libraryYtMusicInvalidCookie',
            ),
          ),
        );

        // Rejected session throws signedOut.
        fake.accountAccepted = false;
        await expectLater(
          adapter.connect(
            baseUrl: '',
            username: '',
            password: 'Cookie: SAPISID=bad-token',
          ),
          throwsA(
            isA<LibraryException>().having(
              (e) => e.messageKey,
              'messageKey',
              'libraryYtMusicSignedOut',
            ),
          ),
        );

        // Valid session stores cookie and account display name.
        fake.accountAccepted = true;
        final config = await adapter.connect(
          baseUrl: '',
          username: '',
          password: 'Cookie: SAPISID=good-token; PREF=1',
        );
        expect(config.displayName, 'Alice Music');
        expect(config.auth['cookie'], 'SAPISID=good-token; PREF=1');

        final source = adapter.sourceFor(config) as YoutubeMusicSource;
        expect(source.isSignedIn, isTrue);

        final playlists = await source.playlists();
        expect(playlists.map((p) => p.id), ['LM', 'PL_custom1']);
        final editable = await source.editablePlaylists();
        expect(editable.map((p) => p.id), ['PL_custom1']);

        final plSongs = await source.playlistSongs('PL_custom1');
        expect(plSongs.single.title, 'City Rain');

        final albums = await source.albums();
        expect(albums.single.id, 'MPREb_alb1');
        expect(albums.single.year, 2024);

        final albumInfo = await source.album('MPREb_alb1');
        expect(albumInfo?.name, 'Midnight Echoes');
        expect(albumInfo?.artist, 'Neon Wave');

        final albumTracks = await source.albumSongs('MPREb_alb1');
        expect(albumTracks.single.album, 'Midnight Echoes');
        expect(albumTracks.single.artist, 'Neon Wave');
        expect(albumTracks.single.track, 1);

        final artists = await source.artists();
        expect(artists.single.name, 'Neon Wave');
        final artistAlbums = await source.artistAlbums('UCartist1');
        expect(artistAlbums.single.id, 'MPREb_alb1');

        // Signed-in search uses library scope, searchCatalogue uses catalog scope.
        final libHits = await source.search('wave');
        expect(libHits.single.id, 'vid-lib-hit');
        final catHits = await source.searchCatalogue('wave');
        expect(catHits.single.id, 'vid-cat-hit');

        // Explore catalog search fans out songs, albums, playlists.
        final catalog = await source.searchCatalog('wave');
        expect(catalog.songs.single.id, 'vid-cat-hit');
        expect(catalog.songs.single.artAspectRatio, closeTo(16 / 9, 0.001));
        expect(catalog.songs.single.videoAspectRatio, closeTo(16 / 9, 0.001));
        expect(catalog.albums.single.id, 'MPREb_search1');
        expect(catalog.playlists.single.id, 'PL_search1');

        // Favourites read + write.
        final liked = await source.favouriteSongs();
        expect(liked.single.id, 'vid-liked-1');
        expect(await source.isFavourite(liked.single), isTrue);
        await source.setFavourite(liked.single, value: false);
        expect(fake.requests.last.path, 'like/removelike');

        // Library & playlist writes.
        expect(await source.addToLibrary(CatalogKind.songs, ['vid-1']), 1);
        expect(
          await source.addToLibrary(CatalogKind.albums, ['MPREb_alb1']),
          1,
        );
        await source.addToPlaylist(editable.single, liked.single);
        expect(fake.requests.last.path, 'browse/edit_playlist');
      },
    );

    test(
      'resolves highest-bitrate audio stream with client fallback and cache',
      () async {
        final config = await adapter.connect(
          baseUrl: '',
          username: '',
          password: '',
        );
        final source = adapter.sourceFor(config) as YoutubeMusicSource;
        final song = LibrarySong(
          sourceId: source.id,
          id: 'vid-stream-1',
          title: 'Stream Test',
          duration: Duration.zero,
        );

        // Force VISIONOS to fail so the TVHTML5 fallback is exercised.
        fake.visionosUnplayable = true;
        final uri = await source.resolveStreamUri(song);
        expect(uri.path, '/high-TVHTML5');
        expect(source.streamHeaders(song)['User-Agent'], contains('SMART-TV'));
        expect(fake.playerCalls, 2);
        // InnerTube needs the client identity in headers as well as context,
        // or `/player` treats the request as a bot and GVS refuses the URL.
        final player = fake.requests.last;
        expect(player.headers.value('x-youtube-client-name'), '7');
        expect(player.headers.value('x-youtube-client-version'), '5.20260707');
        // The visitor id is minted once and carried on player requests too;
        // without it YouTube answers `LOGIN_REQUIRED` as a bot check.
        expect(player.headers.value('x-goog-visitor-id'), 'visitor-test');
        expect(
          ((player.body['context'] as Map)['client'] as Map)['visitorData'],
          'visitor-test',
        );

        // Second call hits in-memory stream cache.
        final cached = await source.resolveStreamUri(song);
        expect(cached, uri);
        expect(fake.playerCalls, 2);
      },
    );

    test('video mode resolves the muxed format and its frame ratio', () async {
      final config = await adapter.connect(
        baseUrl: '',
        username: '',
        password: '',
      );
      final source = adapter.sourceFor(config) as YoutubeMusicSource;
      final song = LibrarySong(
        sourceId: source.id,
        id: 'vid-video-1',
        title: 'Video Test',
        duration: Duration.zero,
        videoAspectRatio: 16 / 9,
      );

      final video = await source.resolveVideoStream(song);
      expect(video, isNotNull);
      expect(video!.uri.path, '/muxed');
      expect(video.aspectRatio, closeTo(16 / 9, 0.001));
      expect(video.headers['User-Agent'], contains('android.youtube'));

      // A music track has no video, so the player never offers one.
      final track = LibrarySong(
        sourceId: source.id,
        id: 'vid-track-1',
        title: 'Track Test',
        duration: Duration.zero,
      );
      expect(await source.resolveVideoStream(track), isNull);
    });

    test('uses caption tracks as synced lyrics', () async {
      final config = await adapter.connect(
        baseUrl: '',
        username: '',
        password: '',
      );
      final source = adapter.sourceFor(config) as YoutubeMusicSource;
      final song = LibrarySong(
        sourceId: source.id,
        id: 'vid-captions-1',
        title: 'Captioned',
        duration: Duration.zero,
      );

      final lyrics = await source.lyrics(song);
      expect(lyrics.synced, isTrue);
      expect(lyrics.language, 'en');
      expect(lyrics.lines.map((l) => l.text), [
        'First caption line',
        'Second & caption',
      ]);
      expect(lyrics.lines.first.at, const Duration(seconds: 1));
      expect(lyrics.lines.last.at, const Duration(seconds: 3));
    });

    test(
      'reads radio similarSongs, lyrics, landingShelves and resizes artwork',
      () async {
        final config = await adapter.connect(
          baseUrl: '',
          username: '',
          password: '',
        );
        final source = adapter.sourceFor(config) as YoutubeMusicSource;
        final seed = LibrarySong(
          sourceId: source.id,
          id: 'vid-seed',
          title: 'Seed',
          duration: Duration.zero,
        );

        final radio = await source.similarSongs(seed);
        expect(radio.single.id, 'vid-radio-1');
        expect(radio.single.artist, 'Radio Artist');
        expect(radio.single.album, 'Radio Album');

        final lyrics = await source.lyrics(seed);
        expect(lyrics.isEmpty, isFalse);
        expect(lyrics.lines.map((l) => l.text), ['Line one', 'Line two']);

        final shelves = await source.landingShelves();
        expect(shelves.single.title, 'Quick picks');
        expect(shelves.single.songs.single.id, 'vid-home-1');

        final art = source.artworkUri(
          'https://lh3.googleusercontent.com/pic=w120-h120-l90-rj',
          size: 600,
        );
        // Width only: a video thumbnail must keep its 16:9 frame.
        expect(art.toString(), contains('=w600-l90-rj'));
      },
    );

    test('connectViaWebView connects with returned cookies and handles cancellation', () async {
      final cancelledAdapter = YoutubeMusicAdapter(
        apiRoot: fake.apiRoot,
        webSignIn: () async => null,
      );
      expect(cancelledAdapter.supportsWebSignIn, isTrue);
      expect(await cancelledAdapter.connectViaWebView(), isNull);

      final webAdapter = YoutubeMusicAdapter(
        apiRoot: fake.apiRoot,
        webSignIn: () async => 'SAPISID=sapisid-val; SID=sid-val',
      );
      final config = await webAdapter.connectViaWebView();
      expect(config, isNotNull);
      expect(config!.displayName, 'Alice Music');
      expect(config.auth['cookie'], 'SAPISID=sapisid-val; SID=sid-val');
    });
  });
}
