// NetEase Cloud Music through a self-hosted NeteaseCloudMusicApi bridge.
//
// Contract: every function is synchronous. To reach the network it returns
// {http: {...}}; the host performs the request and calls the same function
// again with args.__response = {status, headers, body}. The host serialises
// calls per plugin, so the one chain state below is safe.
//
// The bridge is the user's own deployment (NeteaseCloudMusicApiEnhanced).
// Its address is typed once at connect time and kept in
// __groovybox_auth__.bridge; the stored config's baseUrl is the manifest id,
// not an address. Sign-in is the bridge's QR flow: /login/qr/key minted a
// unikey, /login/qr/create rendered it, /login/qr/check reports 800/801/802/803
// and returns the session cookie with the 803.

var LEVELS = ['exhigh', 'standard'];

// One login code at a time; the host serialises calls per plugin.
var qrStage = 0;
var qrKey = null;

// Per-function chain state.
var PLAYLIST_FLOW = null;
var DIGEST_FLOW = null;
var STREAM = null;
var SEARCH = null;
var FAV_CHECK = null;
var FAVOURITES = null;
var EDITABLE = null;
var CATALOG = null;
var LIBRARY = null;
var SHELVES = null;

// The account's own holdings, kept for ten minutes: the bridge has no
// account-scoped search, so a library search is the catalogue filtered by it.
var HOLDINGS = {};

// What the bridge told us about an account, kept for a short while because
// /user/account is otherwise paid for on every playlist or digest read.
var ACCOUNTS = {};

// ---- plumbing -------------------------------------------------------------

// The host publishes the app's locale and this plugin's own translation table
// before every call; a missing key falls back to the English text here.
function T(key, fallback) {
  var table = typeof __groovybox_i18n__ === 'object' ? __groovybox_i18n__ : null;
  var value = table ? table[key] : null;
  return typeof value === 'string' && value ? value : fallback;
}

function now() {
  return Date.now();
}

function base() {
  var auth = __groovybox_auth__ || {};
  var config = __groovybox_config__ || {};
  var raw = auth.bridge || config.baseUrl || '';
  if (!/^https?:\/\//i.test(String(raw))) return '';
  return String(raw).replace(/\/+$/, '');
}

function cookie() {
  var auth = __groovybox_auth__ || {};
  return auth.cookie || '';
}

function accountKey() {
  return base() + '|' + cookie();
}

function cachedUid() {
  var hit = ACCOUNTS[accountKey()];
  if (!hit) return null;
  if (now() - hit.at > 10 * 60 * 1000) return null;
  return hit.uid;
}

function rememberUid(uid) {
  ACCOUNTS[accountKey()] = {uid: uid, at: now()};
}

function request(path, params, method) {
  var b = base();
  if (!b) return {ok: false, error: T('error.bridgeMissing', 'The bridge address is missing.')};
  var all = {};
  var key;
  for (key in params) {
    if (params[key] !== undefined && params[key] !== null) {
      all[key] = params[key];
    }
  }
  var c = cookie();
  if (c) all.cookie = c;
  var query = [];
  for (key in all) {
    query.push(encodeURIComponent(key) + '=' + encodeURIComponent(all[key]));
  }
  return {http: {
    method: method || 'GET',
    url: b + path + (query.length ? '?' + query.join('&') : ''),
  }};
}

function parse(args) {
  var body = args && args.__response && args.__response.body;
  if (!body) return null;
  try {
    return JSON.parse(body);
  } catch (e) {
    return null;
  }
}

// NetEase answers code 200 for success. A bridge that is signed out says 301
// rather than an HTTP status, so it has to be read from the body.
function failure(body) {
  if (!body) return T('error.unreadable', 'NetEase returned an unreadable answer.');
  var code = body.code;
  if (code === undefined || code === null || code === 200 || code === 0) {
    return null;
  }
  if (code === 301) {
    return T('error.notSignedIn', 'This NetEase account is not signed in. Connect it again from Settings.');
  }
  return body.msg || body.message || T('error.refused', 'NetEase refused the request.');
}

function setCookies(headers) {
  var raw = headers && (headers['set-cookie'] || headers['Set-Cookie']);
  if (!raw) return '';
  var out = [];
  var parts = String(raw).split(',');
  for (var i = 0; i < parts.length; i++) {
    var pair = parts[i].split(';')[0].replace(/^\s+|\s+$/g, '');
    if (pair.indexOf('=') > 0) out.push(pair);
  }
  return out.join('; ');
}

// ---- mapping --------------------------------------------------------------

function text(value) {
  return value === undefined || value === null ? '' : String(value);
}

// NetEase still returns protocol-relative and plain http covers. Both are
// served over TLS at the same path, and `?param=WyH` asks the CDN for the
// size the app needs; `{size}` is the token the host replaces.
function picUrl(json) {
  if (!json) return null;
  var url = json.picUrl || json.coverImgUrl || json.pic_str || json.picUrl_str;
  if (!url) return null;
  url = text(url);
  if (url.indexOf('//') === 0) {
    url = 'https:' + url;
  } else if (url.indexOf('http://') === 0) {
    url = 'https://' + url.substring(7);
  }
  if (!/^https?:\/\//i.test(url)) return null;
  return url + (url.indexOf('?') >= 0 ? '&' : '?') + 'param={size}y{size}';
}

function yearOf(json) {
  var publish = json && json.publishTime;
  if (typeof publish !== 'number' || publish <= 0) return undefined;
  return new Date(publish).getFullYear();
}

function discOf(raw) {
  if (typeof raw === 'number') return raw > 0 ? raw : undefined;
  if (typeof raw !== 'string') return undefined;
  var value = parseInt(raw.split('/')[0], 10);
  return value > 0 ? value : undefined;
}

function toSong(json) {
  if (!json) return null;
  var id = json.id !== undefined && json.id !== null ? text(json.id) : '';
  if (!id) return null;
  var artists = json.ar || json.artists;
  var first = artists && artists.length ? artists[0] : null;
  var album = json.al || json.album;
  var song = {
    id: id,
    title: text(json.name) || T('label.untitled', 'Untitled'),
  };
  if (first) {
    if (first.name) song.artist = text(first.name);
    if (first.id !== undefined && first.id !== null) song.artistId = text(first.id);
  }
  if (album) {
    if (album.name) song.album = text(album.name);
    if (album.id !== undefined && album.id !== null) song.albumId = text(album.id);
    var art = picUrl(album);
    if (art) song.artId = art;
  }
  var duration = json.dt !== undefined ? json.dt : json.duration;
  if (typeof duration === 'number' && duration > 0) song.durationMs = duration;
  if (typeof json.no === 'number' && json.no > 0) song.track = json.no;
  var disc = discOf(json.cd);
  if (disc) song.discNumber = disc;
  var year = yearOf(json);
  if (year) song.year = year;
  return song;
}

function songsOf(raw, limit) {
  var out = [];
  if (!raw || !raw.length) return out;
  for (var i = 0; i < raw.length; i++) {
    var song = toSong(raw[i]);
    if (song) out.push(song);
    if (limit > 0 && out.length >= limit) break;
  }
  return out;
}

function toAlbum(json) {
  if (!json) return null;
  var id = json.id !== undefined && json.id !== null ? text(json.id) : '';
  if (!id) return null;
  var artist = json.artist || json.ar;
  var album = {
    id: id,
    name: text(json.name) || T('label.untitled', 'Untitled'),
  };
  if (artist && artist.name) album.artist = text(artist.name);
  if (artist && artist.id !== undefined && artist.id !== null) {
    album.artistId = text(artist.id);
  }
  var art = picUrl(json);
  if (art) album.artId = art;
  if (typeof json.size === 'number' && json.size > 0) album.songCount = json.size;
  var year = yearOf(json);
  if (year) album.year = year;
  return album;
}

function albumsOf(raw) {
  var out = [];
  if (!raw || !raw.length) return out;
  for (var i = 0; i < raw.length; i++) {
    var album = toAlbum(raw[i]);
    if (album) out.push(album);
  }
  return out;
}

function toArtist(json) {
  if (!json) return null;
  var id = json.id !== undefined && json.id !== null ? text(json.id) : '';
  if (!id) return null;
  var artist = {id: id, name: text(json.name) || T('label.unknownArtist', 'Unknown artist')};
  var art = picUrl(json);
  if (art) artist.artId = art;
  return artist;
}

function artistsOf(raw) {
  var out = [];
  if (!raw || !raw.length) return out;
  for (var i = 0; i < raw.length; i++) {
    var artist = toArtist(raw[i]);
    if (artist) out.push(artist);
  }
  return out;
}

function toPlaylist(json) {
  if (!json) return null;
  var id = json.id !== undefined && json.id !== null ? text(json.id) : '';
  if (!id) return null;
  var creator = json.creator || {};
  var owner = text(creator.nickname);
  if (!owner) owner = text(json.updateFrequency);
  if (!owner) owner = text(json.copywriter);
  var playlist = {id: id, name: text(json.name) || T('label.untitledPlaylist', 'Untitled playlist')};
  if (owner) playlist.owner = owner;
  if (typeof json.trackCount === 'number') playlist.songCount = json.trackCount;
  var art = picUrl(json);
  if (art) playlist.artId = art;
  return playlist;
}

function playlistsOf(raw) {
  var out = [];
  if (!raw || !raw.length) return out;
  for (var i = 0; i < raw.length; i++) {
    var playlist = toPlaylist(raw[i]);
    if (playlist) out.push(playlist);
  }
  return out;
}

// ---- sign-in --------------------------------------------------------------

// The bridge mints a unikey, renders it as a base64 PNG, and later reports the
// scan. The app polls once every two seconds; each poll is a separate plugin
// call, so the key travels back as the session the prepare answered.
function qrPrepare(args) {
  if (!args.__response) {
    qrStage = 0;
    qrKey = null;
    return request('/login/qr/key', {timestamp: now()});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  var data = body.data || {};
  if (qrStage === 0) {
    if (!data.unikey) return {ok: false, error: T('error.noUnikey', 'The bridge did not mint a sign-in code.')};
    qrKey = text(data.unikey);
    qrStage = 1;
    return request('/login/qr/create', {
      key: qrKey,
      qrimg: true,
      timestamp: now(),
    });
  }
  if (!data.qrimg) return {ok: false, error: T('error.noQrImage', 'The bridge did not render a sign-in code.')};
  return {ok: true, image: text(data.qrimg), session: qrKey};
}

function qrPoll(args) {
  var key = text(args.session) || text(qrKey);
  if (!key) return {ok: false, error: T('error.qrNotPrepared', 'The sign-in code was not prepared. Start again.')};
  if (!args.__response) {
    return request('/login/qr/check', {key: key, timestamp: now()});
  }
  var body = parse(args);
  if (!body) return {ok: false, error: T('error.unreadable', 'NetEase returned an unreadable answer.')};
  var state = typeof body.code === 'number' ? body.code : parseInt(body.code, 10);
  if (state === 803) {
    var session = text(body.cookie) || setCookies(args.__response.headers);
    var auth = {};
    if (session) auth.cookie = session;
    if (base()) auth.bridge = base();
    return {ok: true, state: 803, auth: auth};
  }
  if (isNaN(state)) return {ok: false, error: T('error.noScanState', 'NetEase did not report the scan state.')};
  return {ok: true, state: state};
}

// ---- reads ----------------------------------------------------------------

function newSet() {
  return Object.create(null);
}

function holdingsKey() {
  return base() + '|' + cookie();
}

function cachedHoldings() {
  var hit = HOLDINGS[holdingsKey()];
  if (!hit) return null;
  if (now() - hit.at > 10 * 60 * 1000) return null;
  return hit;
}

function rememberHoldings(held) {
  HOLDINGS[holdingsKey()] = {
    songs: held.songs,
    albums: held.albums,
    own: held.own,
    at: now(),
  };
}

function clearHoldings() {
  HOLDINGS = {};
}

function heldSongs(held, songs, limit) {
  var out = [];
  if (!held) return out;
  for (var i = 0; i < songs.length; i++) {
    var song = songs[i];
    if (held.songs[song.id] ||
        (song.albumId && held.albums[song.albumId])) {
      out.push(song);
    }
    if (out.length >= limit) break;
  }
  return out;
}

// What this account holds that matches the query. The catalogue pool is wider
// than the answer so a held row that ranks below the first page is not missed.
function search(args) {
  var limit = args.limit > 0 ? args.limit : 40;
  if (!args.__response) {
    SEARCH = {stage: 'catalog', limit: limit, songs: []};
    return request('/cloudsearch', {
      keywords: args.query || '',
      type: 1,
      limit: limit * 4,
    });
  }
  if (!SEARCH) return {ok: false, error: T('error.searchLost', 'NetEase lost its search.')};
  var body = parse(args);
  var error = failure(body);
  if (error) {
    SEARCH = null;
    return {ok: false, error: error};
  }

  if (SEARCH.stage === 'catalog') {
    var result = body.result || {};
    SEARCH.songs = songsOf(result.songs, 0);
    var held = cachedHoldings();
    if (held) {
      var answer = heldSongs(held, SEARCH.songs, SEARCH.limit);
      SEARCH = null;
      return {ok: true, songs: answer};
    }
    var uid = cachedUid();
    if (uid) {
      SEARCH.uid = uid;
      SEARCH.stage = 'likes';
      return request('/likelist', {uid: uid});
    }
    SEARCH.stage = 'account';
    return request('/user/account');
  }

  if (SEARCH.stage === 'account') {
    var profile = body.profile || body.account || {};
    if (profile.userId === undefined || profile.userId === null) {
      SEARCH = null;
      return {ok: false, error: T('error.noAccount', 'NetEase did not name the signed-in account.')};
    }
    SEARCH.uid = profile.userId;
    rememberUid(profile.userId);
    SEARCH.stage = 'likes';
    return request('/likelist', {uid: SEARCH.uid});
  }

  if (SEARCH.stage === 'likes') {
    SEARCH.liked = newSet();
    var ids = body.ids || [];
    for (var i = 0; i < ids.length; i++) SEARCH.liked['' + ids[i]] = true;
    SEARCH.stage = 'playlists';
    return request('/user/playlist', {uid: SEARCH.uid});
  }

  if (SEARCH.stage === 'playlists') {
    SEARCH.own = newSet();
    var list = body.playlist || [];
    for (var j = 0; j < list.length; j++) {
      var item = list[j];
      if (!item || item.id === undefined) continue;
      if (item.userId == SEARCH.uid) SEARCH.own['' + item.id] = true;
      var trackIds = item.trackIds || [];
      for (var k = 0; k < trackIds.length; k++) {
        var track = trackIds[k];
        var id = track && track.id !== undefined ? track.id : track;
        if (id !== undefined && id !== null) SEARCH.liked['' + id] = true;
      }
    }
    SEARCH.stage = 'albums';
    return request('/album/sublist', {limit: 60});
  }

  var heldAlbums = newSet();
  var albums = body.data || [];
  for (var m = 0; m < albums.length; m++) {
    if (albums[m] && albums[m].id !== undefined) {
      heldAlbums['' + albums[m].id] = true;
    }
  }
  rememberHoldings({
    songs: SEARCH.liked,
    albums: heldAlbums,
    own: SEARCH.own,
  });
  var found = heldSongs(cachedHoldings(), SEARCH.songs, SEARCH.limit);
  SEARCH = null;
  return {ok: true, songs: found};
}

function searchCatalogue(args) {
  var limit = args.limit > 0 ? args.limit : 40;
  if (!args.__response) {
    return request('/cloudsearch', {
      keywords: args.query || '',
      type: 1,
      limit: limit,
    });
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  var result = body.result || {};
  return {ok: true, songs: songsOf(result.songs, limit)};
}

function album(args) {
  if (!args.__response) {
    return request('/album', {id: args.albumId});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  return {ok: true, album: toAlbum(body.album)};
}

function albumSongs(args) {
  if (!args.__response) {
    return request('/album', {id: args.albumId});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  // /album answers the track list at the top level; album.songs exists but is
  // always empty. Fall back to it in case a bridge fills it instead.
  var album = body.album || {};
  var rows = body.songs && body.songs.length ? body.songs : album.songs;
  return {ok: true, songs: songsOf(rows, 0)};
}

function albums(args) {
  if (!args.__response) {
    return request('/album/sublist', {
      limit: args.limit > 0 ? args.limit : 60,
      offset: args.offset > 0 ? args.offset : 0,
    });
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  return {ok: true, albums: albumsOf(body.data)};
}

// The subscription list has no "added at"; its own order is the newest the
// service can offer.
function recentlyAdded(args) {
  if (!args.__response) {
    return request('/album/sublist', {limit: args.limit > 0 ? args.limit : 50});
  }
  return albums(args);
}

function artists(args) {
  if (!args.__response) {
    return request('/artist/sublist', {limit: 200});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  return {ok: true, artists: artistsOf(body.data)};
}

function artistAlbums(args) {
  if (!args.__response) {
    return request('/artist/album', {id: args.artistId, limit: 100});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  return {ok: true, albums: albumsOf(body.hotAlbums)};
}

function playlists(args) {
  if (!args.__response) {
    var uid = cachedUid();
    if (uid) {
      PLAYLIST_FLOW = {stage: 'list'};
      return request('/user/playlist', {uid: uid});
    }
    PLAYLIST_FLOW = {stage: 'account'};
    return request('/user/account');
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  if (PLAYLIST_FLOW.stage === 'account') {
    var profile = body.profile || body.account || {};
    var id = profile.userId;
    if (id === undefined || id === null) {
      return {ok: false, error: T('error.noAccount', 'NetEase did not name the signed-in account.')};
    }
    rememberUid(id);
    PLAYLIST_FLOW.stage = 'list';
    return request('/user/playlist', {uid: id});
  }
  return {ok: true, playlists: playlistsOf(body.playlist)};
}

function playlistSongs(args) {
  if (!args.__response) {
    return request('/playlist/track/all', {id: args.playlistId, limit: 1000});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  return {ok: true, songs: songsOf(body.songs, 0)};
}

// The service has no random endpoint; the personalised new-song feed is the
// closest thing it curates itself.
function randomSongs(args) {
  var size = args.size > 0 ? args.size : 40;
  if (!args.__response) {
    return request('/personalized/newsong', {limit: size});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  var result = body.result;
  var rows = [];
  if (result && result.length) {
    for (var i = 0; i < result.length; i++) {
      var row = result[i] || {};
      rows.push(row.song || row);
    }
  } else if (result && result.songs) {
    rows = result.songs;
  }
  var songs = songsOf(rows, 0);
  for (var j = songs.length - 1; j > 0; j--) {
    var k = Math.floor(Math.random() * (j + 1));
    var swap = songs[j];
    songs[j] = songs[k];
    songs[k] = swap;
  }
  return {ok: true, songs: songs.slice(0, size)};
}


// ---- favourites -----------------------------------------------------------

function isFavourite(args) {
  var song = args.song || {};
  if (!args.__response) {
    FAV_CHECK = {};
    var uid = cachedUid();
    if (uid) {
      FAV_CHECK.uid = uid;
      return request('/likelist', {uid: uid});
    }
    return request('/user/account');
  }
  if (!FAV_CHECK) return {ok: true, value: false};
  var body = parse(args);
  var error = failure(body);
  if (error) {
    FAV_CHECK = null;
    return {ok: false, error: error};
  }
  if (!FAV_CHECK.uid) {
    var profile = body.profile || body.account || {};
    if (profile.userId === undefined || profile.userId === null) {
      FAV_CHECK = null;
      return {ok: false, error: T('error.noAccount', 'NetEase did not name the signed-in account.')};
    }
    FAV_CHECK.uid = profile.userId;
    rememberUid(profile.userId);
    return request('/likelist', {uid: profile.userId});
  }
  var ids = body.ids || [];
  var liked = false;
  for (var i = 0; i < ids.length; i++) {
    if ('' + ids[i] === '' + song.id) {
      liked = true;
      break;
    }
  }
  FAV_CHECK = null;
  return {ok: true, value: liked};
}

function setFavourite(args) {
  var song = args.song || {};
  if (!args.__response) {
    return request('/like', {
      id: song.id,
      like: args.value === true,
    }, 'POST');
  }
  var body = parse(args);
  var error = failure(body);
  clearHoldings();
  if (error) return {ok: false, error: error};
  return {ok: true};
}

// /likelist answers ids only; /song/detail resolves them a hundred at a time.
function favouriteSongs(args) {
  if (!args.__response) {
    FAVOURITES = {stage: 'account', ids: [], songs: [], index: 0};
    var uid = cachedUid();
    if (uid) {
      FAVOURITES.uid = uid;
      FAVOURITES.stage = 'likes';
      return request('/likelist', {uid: uid});
    }
    return request('/user/account');
  }
  if (!FAVOURITES) return {ok: true, songs: []};
  var body = parse(args);
  var error = failure(body);
  if (error) {
    FAVOURITES = null;
    return {ok: false, error: error};
  }
  if (FAVOURITES.stage === 'account') {
    var profile = body.profile || body.account || {};
    if (profile.userId === undefined || profile.userId === null) {
      FAVOURITES = null;
      return {ok: false, error: T('error.noAccount', 'NetEase did not name the signed-in account.')};
    }
    FAVOURITES.uid = profile.userId;
    rememberUid(profile.userId);
    FAVOURITES.stage = 'likes';
    return request('/likelist', {uid: profile.userId});
  }
  if (FAVOURITES.stage === 'likes') {
    var ids = body.ids || [];
    for (var i = 0; i < ids.length; i++) FAVOURITES.ids.push('' + ids[i]);
    if (!FAVOURITES.ids.length) {
      FAVOURITES = null;
      return {ok: true, songs: []};
    }
    FAVOURITES.stage = 'detail';
    return request('/song/detail', {
      ids: FAVOURITES.ids.slice(0, 100).join(','),
    });
  }
  FAVOURITES.songs = FAVOURITES.songs.concat(songsOf(body.songs, 0));
  FAVOURITES.index += 100;
  if (FAVOURITES.index < FAVOURITES.ids.length) {
    return request('/song/detail', {
      ids: FAVOURITES.ids
        .slice(FAVOURITES.index, FAVOURITES.index + 100)
        .join(','),
    });
  }
  var all = FAVOURITES.songs;
  FAVOURITES = null;
  return {ok: true, songs: all};
}

// ---- similar --------------------------------------------------------------

function similarSongs(args) {
  var song = args.song || {};
  if (!args.__response) {
    return request('/simi/song', {
      id: song.id,
      limit: args.limit > 0 ? args.limit : 30,
    });
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  return {ok: true, songs: songsOf(body.songs, args.limit)};
}

// ---- shelves --------------------------------------------------------------

function landingShelves(args) {
  if (!args.__response) {
    SHELVES = {step: 'daily', shelves: []};
    return request('/recommend/songs');
  }
  if (!SHELVES) return {ok: true, shelves: []};
  var body = parse(args) || {};
  var error = failure(body);
  var step = SHELVES.step;

  if (step === 'daily') {
    if (!error) {
      var data = body.data || {};
      var songs = songsOf(data.dailySongs, 0);
      if (songs.length) {
        SHELVES.shelves.push({
          title: T('shelf.daily', 'Daily recommendations'),
          featured: true,
          songs: songs,
        });
      }
    }
    SHELVES.step = 'resource';
    return request('/recommend/resource');
  }

  if (step === 'resource') {
    var playlists = error ? [] : playlistsOf(body.recommend);
    if (!playlists.length) {
      SHELVES.step = 'personalized';
      return request('/personalized', {limit: 16});
    }
    SHELVES.shelves.push({
      title: T('shelf.playlists', 'Recommended playlists'),
      playlists: playlists.slice(0, 16),
    });
    SHELVES.step = 'fm';
    return request('/personal_fm');
  }

  if (step === 'personalized') {
    if (!error) {
      var recommended = playlistsOf(body.result);
      if (recommended.length) {
        SHELVES.shelves.push({
          title: T('shelf.playlists', 'Recommended playlists'),
          playlists: recommended.slice(0, 16),
        });
      }
    }
    SHELVES.step = 'fm';
    return request('/personal_fm');
  }

  if (step === 'fm') {
    if (!error) {
      var fm = songsOf(body.data, 0);
      if (fm.length) SHELVES.shelves.push({title: T('shelf.fm', 'Personal FM'), songs: fm});
    }
    SHELVES.step = 'newest';
    return request('/album/newest');
  }

  if (step === 'newest') {
    if (!error) {
      var albums = albumsOf(body.albums);
      if (albums.length) {
        SHELVES.shelves.push({
          title: T('shelf.newAlbums', 'New albums'),
          albums: albums.slice(0, 16),
        });
      }
    }
    SHELVES.step = 'charts';
    return request('/toplist');
  }

  if (!error) {
    var charts = playlistsOf(body.list);
    if (charts.length) {
      SHELVES.shelves.push({title: T('shelf.charts', 'Charts'), playlists: charts.slice(0, 16)});
    }
  }
  var shelves = SHELVES.shelves;
  SHELVES = null;
  return {ok: true, shelves: shelves};
}

// ---- store ----------------------------------------------------------------

var CATALOG_TYPES = [1, 10, 1000];

function searchCatalog(args) {
  var limit = args.limit > 0 ? args.limit : 25;
  var term = text(args.query).replace(/^\s+|\s+$/g, '');
  if (!args.__response) {
    if (!term) return {ok: true, songs: [], albums: [], playlists: []};
    CATALOG = {index: 0, limit: limit, songs: [], albums: [], playlists: []};
    return request('/cloudsearch', {keywords: term, type: 1, limit: limit});
  }
  if (!CATALOG) {
    return {ok: true, songs: [], albums: [], playlists: []};
  }
  var body = parse(args);
  var error = failure(body);
  if (error) {
    CATALOG = null;
    return {ok: false, error: error};
  }
  var result = body.result || {};
  if (CATALOG.index === 0) {
    CATALOG.songs = songsOf(result.songs, 0);
  } else if (CATALOG.index === 1) {
    CATALOG.albums = albumsOf(result.albums);
  } else {
    CATALOG.playlists = playlistsOf(result.playlists);
  }
  CATALOG.index++;
  if (CATALOG.index < CATALOG_TYPES.length) {
    return request('/cloudsearch', {
      keywords: term,
      type: CATALOG_TYPES[CATALOG.index],
      limit: CATALOG.limit,
    });
  }
  var answer = {
    songs: CATALOG.songs,
    albums: CATALOG.albums,
    playlists: CATALOG.playlists,
  };
  CATALOG = null;
  return {
    ok: true,
    songs: answer.songs,
    albums: answer.albums,
    playlists: answer.playlists,
  };
}

function libraryWrite(kind, id) {
  if (kind === 'albums') {
    return request('/album/sub', {id: id, t: 1}, 'POST');
  }
  if (kind === 'playlists') {
    return request('/playlist/subscribe', {id: id, t: 1}, 'POST');
  }
  return request('/like', {id: id, like: true}, 'POST');
}

function addToLibrary(args) {
  var kind = text(args.kind);
  var ids = args.ids || [];
  if (!args.__response) {
    if (!ids.length) return {ok: true, added: 0};
    LIBRARY = {kind: kind, ids: ids, index: 0, added: 0};
    return libraryWrite(kind, ids[0]);
  }
  if (!LIBRARY) return {ok: true, added: 0};
  var body = parse(args);
  var code = body && typeof body.code === 'number' ? body.code : null;
  if (code === 200) {
    LIBRARY.added++;
  } else if (LIBRARY.kind === 'songs') {
    var error = failure(body);
    LIBRARY = null;
    clearHoldings();
    return {ok: false, error: error || T('error.refused', 'NetEase refused the request.')};
  }
  LIBRARY.index++;
  if (LIBRARY.index < LIBRARY.ids.length) {
    return libraryWrite(LIBRARY.kind, LIBRARY.ids[LIBRARY.index]);
  }
  var added = LIBRARY.added;
  LIBRARY = null;
  clearHoldings();
  return {ok: true, added: added};
}

function editablePlaylists(args) {
  if (!args.__response) {
    EDITABLE = {stage: 'account'};
    var uid = cachedUid();
    if (uid) {
      EDITABLE.uid = uid;
      EDITABLE.stage = 'list';
      return request('/user/playlist', {uid: uid});
    }
    return request('/user/account');
  }
  if (!EDITABLE) return {ok: true, playlists: []};
  var body = parse(args);
  var error = failure(body);
  if (error) {
    EDITABLE = null;
    return {ok: false, error: error};
  }
  if (EDITABLE.stage === 'account') {
    var profile = body.profile || body.account || {};
    if (profile.userId === undefined || profile.userId === null) {
      EDITABLE = null;
      return {ok: false, error: T('error.noAccount', 'NetEase did not name the signed-in account.')};
    }
    EDITABLE.uid = profile.userId;
    rememberUid(profile.userId);
    EDITABLE.stage = 'list';
    return request('/user/playlist', {uid: profile.userId});
  }
  var list = body.playlist || [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    if (list[i] && list[i].userId == EDITABLE.uid) out.push(toPlaylist(list[i]));
  }
  EDITABLE = null;
  return {ok: true, playlists: out};
}

function addToPlaylist(args) {
  var playlist = args.playlist || {};
  var song = args.song || {};
  if (!args.__response) {
    return request('/playlist/tracks', {
      op: 'add',
      pid: playlist.id,
      tracks: song.id,
    }, 'POST');
  }
  var body = parse(args);
  var error = failure(body);
  clearHoldings();
  if (error) return {ok: false, error: error};
  return {ok: true};
}

// ---- lyrics lookup --------------------------------------------------------

// Catalogue rows with the service's aliases and translated titles; the app
// ranks them with its own identity rules, so a plugin cannot make a different
// recording look like a match by ordering its own results.
function lyricCandidates(args) {
  if (!args.__response) {
    return request('/cloudsearch', {
      keywords: args.query || '',
      type: 1,
      limit: args.limit > 0 ? args.limit : 10,
    });
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  var result = body.result || {};
  var raw = result.songs || [];
  var rows = [];
  var keys = ['alia', 'alias', 'tns', 'transNames'];
  for (var i = 0; i < raw.length; i++) {
    var song = toSong(raw[i]);
    if (!song) continue;
    var titles = [];
    for (var k = 0; k < keys.length; k++) {
      var values = raw[i][keys[k]];
      if (!values || !values.length) continue;
      for (var j = 0; j < values.length; j++) {
        if (typeof values[j] === 'string' && values[j]) titles.push(values[j]);
      }
    }
    rows.push({song: song, titles: titles});
  }
  return {ok: true, rows: rows};
}

// ---- playback -------------------------------------------------------------

function isExcerpt(row, song) {
  if (!row || row.freeTrialInfo === undefined || row.freeTrialInfo === null) {
    return false;
  }
  var length = typeof row.time === 'number' ? row.time : null;
  var expected = song && song.durationMs ? song.durationMs : 0;
  if (length === null || expected <= 0) return true;
  return length < expected - 2000;
}

function streamUri(args) {
  var song = args.song || {};
  if (!args.__response) {
    if (!song.id) return {ok: false, error: T('error.missingTrackId', 'NetEase track id is missing.')};
    STREAM = {index: 0, excerpt: null, song: song};
  } else {
    var body = parse(args);
    var error = failure(body);
    if (error) {
      STREAM.index++;
    } else {
      var data = body.data;
      var row = data && data.length ? data[0] : null;
      var url = row && row.url;
      if (url) {
        if (isExcerpt(row, STREAM.song)) {
          if (!STREAM.excerpt) STREAM.excerpt = url;
        } else {
          var whole = url;
          STREAM = null;
          return {ok: true, url: whole};
        }
      }
      STREAM.index++;
    }
  }
  if (STREAM.index >= LEVELS.length) {
    if (STREAM.excerpt) {
      var preview = STREAM.excerpt;
      STREAM = null;
      return {ok: true, previewUrl: preview};
    }
    STREAM = null;
    return {
      ok: false,
      error: T('error.unplayable', 'This track cannot be played with the current account.'),
    };
  }
  return request('/song/url/v1', {
    id: song.id,
    level: LEVELS[STREAM.index],
  });
}

// ---- lyrics ---------------------------------------------------------------

// /lyric answers lrc.lyric (synced) and tlyric.lyric (translation). The
// contract carries them apart so the app can attach each translation to the
// line whose time it shares, exactly as the built-in source does.
function lyrics(args) {
  if (!args.__response) {
    return request('/lyric', {id: (args.song || {}).id});
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  var lrc = body.lrc && body.lrc.lyric ? text(body.lrc.lyric) : '';
  var tlyric = body.tlyric && body.tlyric.lyric ? text(body.tlyric.lyric) : '';
  var answer = {ok: true, lrc: lrc};
  if (tlyric) answer.translation = tlyric;
  return answer;
}

// ---- account summary ------------------------------------------------------

function digest(args) {
  if (!args.__response) {
    var uid = cachedUid();
    DIGEST_FLOW = {stage: uid ? 'list' : 'account', uid: uid};
    if (uid) return request('/user/playlist', {uid: uid});
    return request('/user/account');
  }
  var body = parse(args);
  var error = failure(body);
  if (error) return {ok: false, error: error};
  if (DIGEST_FLOW.stage === 'account') {
    var profile = body.profile || body.account || {};
    if (profile.userId === undefined || profile.userId === null) {
      return {ok: false, error: T('error.noAccount', 'NetEase did not name the signed-in account.')};
    }
    rememberUid(profile.userId);
    DIGEST_FLOW.uid = profile.userId;
    DIGEST_FLOW.stage = 'list';
    return request('/user/playlist', {uid: profile.userId});
  }
  var list = body.playlist || [];
  var tracks = 0;
  var own = false;
  for (var i = 0; i < list.length; i++) {
    if (!list[i] || list[i].userId != DIGEST_FLOW.uid) continue;
    own = true;
    if (typeof list[i].trackCount === 'number') tracks += list[i].trackCount;
  }
  DIGEST_FLOW = null;
  return own ? {ok: true, tracks: tracks} : {ok: true};
}
