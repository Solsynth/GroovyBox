// YouTube Music through InnerTube's own JSON API.
//
// Contract: every function is synchronous. To reach the network it returns
// {http: {...}}; the host performs the request and calls the same function
// again with args.__response = {status, headers, body}. The host serialises
// calls per plugin, so the chain state below is safe.
//
// Sign-in is a browser cookie pasted or collected by the app's WebView sheet.
// A signed-in connection sends `Cookie` plus the `SAPISIDHASH` authorization
// InnerTube expects; a guest connection browses and plays anonymously. The
// host exposes SHA-1 because the sandbox has no `crypto`.

var API = 'https://music.youtube.com/youtubei/v1';
var ORIGIN = 'https://music.youtube.com';

var SONGS_PARAMS = 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D';
var ALBUMS_PARAMS = 'EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D';
var PLAYLISTS_PARAMS = 'EgeKAQQoAEABagoQAxAEEAkQChAF';
var LIBRARY_PARAMS = 'agIYAw%3D%3D';

var WEB = {
  name: 'WEB_REMIX',
  id: 67,
  version: '1.20260707.12.00',
  ua: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
      '(KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36',
  extra: {},
};

// Direct (non-ciphered) audio stream clients, tried in order. VISIONOS needs
// no JavaScript or PO token; the other two cover signed-in uploads.
var PLAYER_CLIENTS = [
  {
    name: 'VISIONOS',
    id: 101,
    version: '1.02',
    ua: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 ' +
        '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    extra: {
      deviceMake: 'Apple',
      deviceModel: 'RealityDevice17,1',
      userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) ' +
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
      osName: 'visionOS',
      osVersion: '26.5.23O471',
    },
    includeAuth: false,
  },
  {
    name: 'TVHTML5',
    id: 7,
    version: '5.20260707',
    ua: 'Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 ' +
        '(KHTML, like Gecko) Version/2.4.0 TV Safari/538.1',
    extra: {
      deviceMake: 'Samsung',
      deviceModel: 'UKS9800',
      userAgent: 'Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) App' +
          'leWebKit/538.1 (KHTML, like Gecko) Version/2.4.0 TV Safari/538.1',
      osName: 'Tizen',
      osVersion: '2.4.0',
    },
    includeAuth: true,
  },
  {
    name: 'ANDROID_MUSIC',
    id: 21,
    version: '8.10.52',
    ua: 'com.google.android.apps.youtube.music/8.10.52 ' +
        '(Linux; U; Android 14) gzip',
    extra: {osName: 'Android', osVersion: '14', androidSdkVersion: 34},
    includeAuth: true,
  },
];

// Only ANDROID still answers regular videos with one muxed audio+video file.
var VIDEO_CLIENT = {
  name: 'ANDROID',
  id: 3,
  version: '21.26.364',
  ua: 'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
  extra: {
    androidSdkVersion: 30,
    userAgent: 'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
    osName: 'Android',
    osVersion: '11',
  },
  includeAuth: false,
};

var visitorData = null;
var visitorSkipped = false;
var CONNECT_COOKIE = null;

// One chain at a time; the host serialises calls per plugin.
var FLOW = null;
var STREAM = null;
var VIDEO = null;
var LYRICS = null;
var FAVOURITES = null;
var LANDING = null;
var CATALOG = null;
var LIBRARY = null;
var EDITABLE = null;
var FAV_CHECK = null;

// Liked video ids, kept briefly because the heart asks on every redraw.
var LIKED = null;

// Stream URLs are short-lived; keep the last few so one queue position does
// not re-ask on every play.
var STREAM_CACHE = {};

// ---- host helpers ---------------------------------------------------------

// The host publishes the app's locale and this plugin's own translation table
// before every call; a missing key falls back to the English text here.
function T(key, fallback) {
  var table = typeof __groovybox_i18n__ === 'object' ? __groovybox_i18n__ : null;
  var value = table ? table[key] : null;
  return typeof value === 'string' && value ? value : fallback;
}

function sha1(value) {
  return sendMessage('api:groovybox:sha1', JSON.stringify({value: value}));
}

function now() {
  return Date.now();
}

function text(value) {
  return value === undefined || value === null ? '' : String(value);
}

function trim(value) {
  return text(value).replace(/^\s+|\s+$/g, '');
}

function cookieOf() {
  var auth = __groovybox_auth__ || {};
  return auth.cookie || '';
}

function authCookie() {
  return CONNECT_COOKIE !== null ? CONNECT_COOKIE : cookieOf();
}

function normalizeCookie(raw) {
  var value = trim(raw);
  if (!value) return '';
  if (value.toLowerCase().indexOf('cookie:') === 0) {
    value = trim(value.substring('cookie:'.length));
  }
  return value;
}

// SAPISID or __Secure-3PAPISID is the value SAPISIDHASH is built from.
function sapisidOf(cookie) {
  var fallback = null;
  var parts = text(cookie).split(';');
  for (var i = 0; i < parts.length; i++) {
    var eq = parts[i].indexOf('=');
    if (eq <= 0) continue;
    var name = trim(parts[i].substring(0, eq));
    var value = trim(parts[i].substring(eq + 1));
    if (name === 'SAPISID') return value;
    if (name === '__Secure-3PAPISID') fallback = value;
  }
  return fallback;
}

function signedIn() {
  return !!sapisidOf(cookieOf());
}

function apiRoot() {
  var auth = __groovybox_auth__ || {};
  var root = auth.apiRoot || API;
  root = text(root).replace(/\/+$/, '');
  return /^https?:\/\//i.test(root) ? root : API;
}

// ---- request construction -------------------------------------------------

function context(client, visitor) {
  var body = {
    clientName: client.name,
    clientVersion: client.version,
    hl: 'en',
    gl: 'US',
  };
  if (visitor) body.visitorData = visitor;
  var key;
  for (key in client.extra) body[key] = client.extra[key];
  return {client: body};
}

function headersFor(client, includeAuth, visitor) {
  var headers = {
    'Content-Type': 'application/json',
    'User-Agent': client.ua,
    'Origin': ORIGIN,
    'Referer': ORIGIN + '/',
    'X-Origin': ORIGIN,
    'X-YouTube-Client-Name': String(client.id),
    'X-YouTube-Client-Version': client.version,
  };
  if (visitor) headers['X-Goog-Visitor-Id'] = visitor;
  if (includeAuth) {
    var cookie = authCookie();
    var sapisid = sapisidOf(cookie);
    if (cookie && sapisid) {
      var ts = Math.floor(now() / 1000);
      var digest = sha1(ts + ' ' + sapisid + ' ' + ORIGIN);
      headers['Cookie'] = cookie;
      headers['Authorization'] = 'SAPISIDHASH ' + ts + '_' + digest;
      headers['X-Goog-AuthUser'] = '0';
    }
  }
  return headers;
}

function visitorRequest() {
  return {http: {
    method: 'POST',
    url: apiRoot() + '/visitor_id?prettyPrint=false',
    headers: headersFor(WEB, false, null),
    body: JSON.stringify({context: context(WEB, null)}),
  }};
}

function postRequest(spec) {
  var client = spec.client || WEB;
  var payload = {context: context(client, visitorData)};
  var key;
  for (key in spec.body) payload[key] = spec.body[key];
  return {http: {
    method: 'POST',
    url: apiRoot() + '/' + spec.endpoint + '?prettyPrint=false',
    headers: headersFor(client, spec.includeAuth === true, visitorData),
    body: JSON.stringify(payload),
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

function absorbVisitor(args) {
  var body = parse(args);
  var visitor = body && body.responseContext
    ? body.responseContext.visitorData
    : null;
  if (typeof visitor === 'string' && visitor) visitorData = visitor;
  else visitorSkipped = true;
}

// Runs one logical request with the visitor bootstrap and any continuation a
// step asks for. A step's onBody returns either the contract answer or another
// request spec ({http, onBody}) to run before answering.
function perform(args, spec) {
  if (!args.__response) {
    FLOW = {spec: spec};
    if (!spec.noVisitor && !visitorData && !visitorSkipped) {
      FLOW.stage = 'visitor';
      return visitorRequest();
    }
    FLOW.stage = 'call';
    return spec.http ? spec : postRequest(spec);
  }
  if (!FLOW) return {ok: false, error: T('error.lostRequest', 'YouTube Music lost its request.')};
  if (FLOW.stage === 'visitor') {
    absorbVisitor(args);
    FLOW.stage = 'call';
    return FLOW.spec.http ? FLOW.spec : postRequest(FLOW.spec);
  }
  var current = FLOW.spec;
  var body;
  if (current.parse === 'text') {
    body = args.__response.body || '';
  } else {
    body = parse(args);
  }
  if (current.parse !== 'text' && !body) {
    FLOW = null;
    CONNECT_COOKIE = null;
    return {ok: false, error: T('error.unreadable', 'YouTube Music returned an unreadable answer.')};
  }
  var next = current.onBody(body, args);
  if (next && (next.http || next.endpoint)) {
    FLOW.spec = next;
    FLOW.stage = 'call';
    return next.http ? next : postRequest(next);
  }
  FLOW = null;
  return next;
}

// ---- JSON walking ---------------------------------------------------------

function dig(root, path) {
  var current = root;
  for (var i = 0; i < path.length; i++) {
    if (!current || typeof current !== 'object') return null;
    current = current[path[i]];
  }
  return current === undefined ? null : current;
}

function findAllMaps(root, target) {
  var found = [];
  function walk(node) {
    if (Array.isArray(node)) {
      for (var i = 0; i < node.length; i++) walk(node[i]);
      return;
    }
    if (!node || typeof node !== 'object') return;
    if (node[target] && typeof node[target] === 'object') {
      found.push(node[target]);
    }
    for (var key in node) walk(node[key]);
  }
  walk(root);
  return found;
}

function findFirstMap(root, target) {
  if (Array.isArray(root)) {
    for (var i = 0; i < root.length; i++) {
      var nested = findFirstMap(root[i], target);
      if (nested) return nested;
    }
    return null;
  }
  if (!root || typeof root !== 'object') return null;
  if (root[target] && typeof root[target] === 'object') return root[target];
  for (var key in root) {
    var found = findFirstMap(root[key], target);
    if (found) return found;
  }
  return null;
}

function findFirstString(root, target) {
  if (Array.isArray(root)) {
    for (var i = 0; i < root.length; i++) {
      var nested = findFirstString(root[i], target);
      if (nested) return nested;
    }
    return null;
  }
  if (!root || typeof root !== 'object') return null;
  var direct = root[target];
  if (typeof direct === 'string' && direct) return direct;
  for (var key in root) {
    var found = findFirstString(root[key], target);
    if (found) return found;
  }
  return null;
}

function runsText(node) {
  if (!node || typeof node !== 'object') return null;
  if (typeof node.simpleText === 'string') return node.simpleText;
  var runs = node.runs;
  if (!Array.isArray(runs)) return null;
  var buffer = '';
  for (var i = 0; i < runs.length; i++) {
    if (runs[i] && typeof runs[i].text === 'string') buffer += runs[i].text;
  }
  buffer = trim(buffer);
  return buffer || null;
}

function runsList(node) {
  if (!node || typeof node !== 'object') return [];
  var runs = node.runs;
  if (!Array.isArray(runs)) return [];
  var out = [];
  for (var i = 0; i < runs.length; i++) {
    if (runs[i] && typeof runs[i] === 'object') out.push(runs[i]);
  }
  return out;
}

function flexText(column) {
  return runsText(dig(column, ['musicResponsiveListItemFlexColumnRenderer', 'text']));
}

function flexRuns(column) {
  return runsList(dig(column, ['musicResponsiveListItemFlexColumnRenderer', 'text']));
}

function browseIdOf(run) {
  var id = dig(run, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
  return typeof id === 'string' && id ? id : null;
}

function bestThumbnail(node) {
  if (!node) return null;
  var thumbnails =
    dig(node, ['musicThumbnailRenderer', 'thumbnail', 'thumbnails']) ||
    dig(node, ['croppedSquareThumbnailRenderer', 'thumbnail', 'thumbnails']) ||
    dig(node, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']) ||
    dig(node, ['thumbnail', 'croppedSquareThumbnailRenderer', 'thumbnail', 'thumbnails']) ||
    dig(node, ['thumbnail', 'thumbnails']) ||
    (typeof node === 'object' ? node.thumbnails : null);
  if (!Array.isArray(thumbnails) || !thumbnails.length) return null;
  var best = null;
  var bestWidth = -1;
  for (var i = 0; i < thumbnails.length; i++) {
    var entry = thumbnails[i];
    if (!entry || typeof entry.url !== 'string' || !entry.url) continue;
    var width = typeof entry.width === 'number' ? entry.width : 0;
    if (width >= bestWidth) {
      bestWidth = width;
      best = entry.url;
    }
  }
  if (!best) return null;
  // The app replaces {size}; YouTube writes its own =wNNN-hNNN token.
  return best.replace(/=w\d+[^&]*/, '=w{size}-l90-rj');
}

function isSeparator(value) {
  var value2 = trim(value);
  return value2 === '' || value2 === '•' || value2 === '·' ||
    value2 === ',' || value2 === '&';
}

function isMetadataLabel(value) {
  var lower = trim(value).toLowerCase();
  return lower === 'song' || lower === 'video' || lower === 'album' ||
    lower === 'single' || lower === 'ep' || lower === 'playlist' ||
    / (plays|views|songs)$/.test(lower);
}

function looksLikeDuration(value) {
  return /^\d{1,2}:\d{2}(:\d{2})?$/.test(trim(value));
}

function parseDuration(value) {
  if (!value) return 0;
  var parts = trim(value).split(':');
  var numbers = [];
  for (var i = 0; i < parts.length; i++) {
    var n = parseInt(parts[i], 10);
    if (isNaN(n)) return 0;
    numbers.push(n);
  }
  if (numbers.length === 2) return (numbers[0] * 60 + numbers[1]) * 1000;
  if (numbers.length === 3) {
    return (numbers[0] * 3600 + numbers[1] * 60 + numbers[2]) * 1000;
  }
  return 0;
}

function subtitleArtist(runs) {
  for (var i = 0; i < runs.length; i++) {
    var value = runs[i].text;
    if (typeof value !== 'string') continue;
    var value2 = trim(value);
    if (!value2 || isSeparator(value2)) continue;
    if (isMetadataLabel(value2)) continue;
    if (/^\d{4}$/.test(value2)) continue;
    return value2;
  }
  return null;
}

function extractYear(runs) {
  for (var i = 0; i < runs.length; i++) {
    if (typeof runs[i].text !== 'string') continue;
    var match = runs[i].text.match(/\b(19|20)\d{2}\b/);
    if (match) return parseInt(match[0], 10);
  }
  return undefined;
}

// YouTube Music tags studio tracks as MUSIC_VIDEO_TYPE_ATV; every other type
// is a regular video whose thumbnail is 16:9.
function videoAspectOf(item) {
  var type = findFirstString(item, 'musicVideoType');
  if (!type || type === 'MUSIC_VIDEO_TYPE_ATV') return undefined;
  return 16 / 9;
}

function extractVideoId(item) {
  var direct = dig(item, ['playlistItemData', 'videoId']);
  if (typeof direct === 'string' && direct) return direct;
  var overlay = dig(item, [
    'overlay', 'musicItemThumbnailOverlayRenderer', 'content',
    'musicPlayButtonRenderer', 'playNavigationEndpoint', 'watchEndpoint',
    'videoId',
  ]);
  if (typeof overlay === 'string' && overlay) return overlay;
  var flex = item.flexColumns;
  if (Array.isArray(flex) && flex.length) {
    var runs = flexRuns(flex[0]);
    for (var i = 0; i < runs.length; i++) {
      var id = dig(runs[i], ['navigationEndpoint', 'watchEndpoint', 'videoId']);
      if (typeof id === 'string' && id) return id;
    }
  }
  return null;
}

function parseResponsiveSong(item) {
  var videoId = extractVideoId(item);
  if (!videoId) return null;
  var flex = item.flexColumns;
  if (!Array.isArray(flex) || !flex.length) return null;
  var title = flexText(flex[0]);
  if (!title) return null;

  var song = {id: videoId, title: title};
  var durationMs = 0;
  for (var i = 1; i < flex.length; i++) {
    var runs = flexRuns(flex[i]);
    for (var j = 0; j < runs.length; j++) {
      var value = runs[j].text;
      if (typeof value !== 'string' || isSeparator(value)) continue;
      var browseId = browseIdOf(runs[j]);
      if (browseId && browseId.indexOf('MPREb_') === 0) {
        if (!song.album) song.album = value;
        if (!song.albumId) song.albumId = browseId;
      } else if (browseId &&
          (browseId.indexOf('UC') === 0 || browseId.indexOf('FEmusic_') === 0)) {
        if (!song.artist) song.artist = value;
        if (!song.artistId) song.artistId = browseId;
      } else if (looksLikeDuration(value)) {
        durationMs = parseDuration(value);
      } else if (!isMetadataLabel(value)) {
        if (!song.artist) song.artist = value;
      }
    }
  }

  var fixed = item.fixedColumns;
  if (!durationMs && Array.isArray(fixed)) {
    for (var k = 0; k < fixed.length; k++) {
      var fixedText = runsText(
        dig(fixed[k], ['musicResponsiveListItemFixedColumnRenderer', 'text']),
      );
      if (fixedText && looksLikeDuration(fixedText)) {
        durationMs = parseDuration(fixedText);
        break;
      }
    }
  }

  if (durationMs) song.durationMs = durationMs;
  var art = bestThumbnail(item);
  if (art) song.artId = art;
  var aspect = videoAspectOf(item);
  if (aspect) {
    song.artAspectRatio = aspect;
    song.videoAspectRatio = aspect;
  }
  return song;
}

function extractSongs(root) {
  var songs = [];
  var seen = {};
  var items = findAllMaps(root, 'musicResponsiveListItemRenderer');
  for (var i = 0; i < items.length; i++) {
    var song = parseResponsiveSong(items[i]);
    if (song && !seen[song.id]) {
      seen[song.id] = true;
      songs.push(song);
    }
  }
  return songs;
}

function extractAlbums(root) {
  var albums = [];
  var seen = {};
  var rows = findAllMaps(root, 'musicTwoRowItemRenderer');
  var i;
  for (i = 0; i < rows.length; i++) {
    var item = rows[i];
    var browseId = dig(item, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    if (typeof browseId !== 'string' || browseId.indexOf('MPREb_') !== 0) continue;
    if (seen[browseId]) continue;
    var name = runsText(item.title);
    if (!name) continue;
    seen[browseId] = true;
    var subtitle = runsList(item.subtitle);
    var album = {id: browseId, name: name};
    var artist = subtitleArtist(subtitle);
    if (artist) album.artist = artist;
    var art = bestThumbnail(item.thumbnailRenderer) || bestThumbnail(item);
    if (art) album.artId = art;
    var year = extractYear(subtitle);
    if (year) album.year = year;
    albums.push(album);
  }
  rows = findAllMaps(root, 'musicResponsiveListItemRenderer');
  for (i = 0; i < rows.length; i++) {
    var responsive = rows[i];
    var id2 = dig(responsive, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    if (typeof id2 !== 'string' || id2.indexOf('MPREb_') !== 0) continue;
    if (seen[id2]) continue;
    var flex = responsive.flexColumns;
    if (!Array.isArray(flex) || !flex.length) continue;
    var name2 = flexText(flex[0]);
    if (!name2) continue;
    seen[id2] = true;
    var runs2 = flex.length > 1 ? flexRuns(flex[1]) : [];
    var album2 = {id: id2, name: name2};
    var artist2 = subtitleArtist(runs2);
    if (artist2) album2.artist = artist2;
    var art2 = bestThumbnail(responsive);
    if (art2) album2.artId = art2;
    var year2 = extractYear(runs2);
    if (year2) album2.year = year2;
    albums.push(album2);
  }
  return albums;
}

function extractPlaylists(root) {
  var playlists = [];
  var seen = {};
  var i;
  var rows = findAllMaps(root, 'musicTwoRowItemRenderer');
  for (i = 0; i < rows.length; i++) {
    var item = rows[i];
    var browseId = dig(item, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    if (typeof browseId !== 'string' || browseId.indexOf('VL') !== 0) continue;
    var id = browseId.substring(2);
    if (!id || seen[id]) continue;
    var name = runsText(item.title);
    if (!name) continue;
    seen[id] = true;
    var playlist = {id: id, name: name};
    var owner = subtitleArtist(runsList(item.subtitle));
    if (owner) playlist.owner = owner;
    var art = bestThumbnail(item.thumbnailRenderer) || bestThumbnail(item);
    if (art) playlist.artId = art;
    playlists.push(playlist);
  }
  rows = findAllMaps(root, 'musicResponsiveListItemRenderer');
  for (i = 0; i < rows.length; i++) {
    var responsive = rows[i];
    var id2 = dig(responsive, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    if (typeof id2 !== 'string' || id2.indexOf('VL') !== 0) continue;
    var playlistId = id2.substring(2);
    if (!playlistId || seen[playlistId]) continue;
    var flex = responsive.flexColumns;
    if (!Array.isArray(flex) || !flex.length) continue;
    var name2 = flexText(flex[0]);
    if (!name2) continue;
    seen[playlistId] = true;
    var playlist2 = {id: playlistId, name: name2};
    var owner2 = subtitleArtist(flex.length > 1 ? flexRuns(flex[1]) : []);
    if (owner2) playlist2.owner = owner2;
    var art2 = bestThumbnail(responsive);
    if (art2) playlist2.artId = art2;
    playlists.push(playlist2);
  }
  return playlists;
}

function extractArtists(root) {
  var artists = [];
  var seen = {};
  var rows = findAllMaps(root, 'musicResponsiveListItemRenderer');
  for (var i = 0; i < rows.length; i++) {
    var item = rows[i];
    var browseId = dig(item, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    if (typeof browseId !== 'string') continue;
    if (browseId.indexOf('UC') !== 0 && browseId.indexOf('MPLA') !== 0) continue;
    if (seen[browseId]) continue;
    var flex = item.flexColumns;
    if (!Array.isArray(flex) || !flex.length) continue;
    var name = flexText(flex[0]);
    if (!name) continue;
    seen[browseId] = true;
    var artist = {id: browseId, name: name};
    var art = bestThumbnail(item);
    if (art) artist.artId = art;
    artists.push(artist);
  }
  return artists;
}

function findLyricsBrowseId(root) {
  var tabs = findAllMaps(root, 'tabRenderer');
  for (var i = 0; i < tabs.length; i++) {
    var id = dig(tabs[i], ['endpoint', 'browseEndpoint', 'browseId']);
    if (typeof id === 'string' && id.indexOf('MPLYt_') === 0) return id;
  }
  return null;
}

function lyricsText(root) {
  var renderer = findFirstMap(root, 'musicDescriptionShelfRenderer');
  return renderer ? runsText(renderer.description) : null;
}

function accountName(root) {
  var renderer = findFirstMap(root, 'activeAccountHeaderRenderer');
  if (!renderer) return null;
  return runsText(renderer.accountName);
}

// ---- connect --------------------------------------------------------------

function connect(args) {
  var cookie = normalizeCookie(args.cookie || '');
  if (cookie) {
    if (!sapisidOf(cookie)) {
      return {
        ok: false,
        error: T('error.cookieNoSapisid', 'The cookie does not contain SAPISID. Copy the full Cookie header from a signed-in music.youtube.com request.'),
      };
    }
    CONNECT_COOKIE = cookie;
    return perform(args, {
      endpoint: 'account/account_menu',
      body: {deviceTheme: 'DEVICE_THEME_SELECTED'},
      client: WEB,
      includeAuth: true,
      noVisitor: true,
      onBody: function (body) {
        var name = accountName(body);
        CONNECT_COOKIE = null;
        if (!name) {
          return {
            ok: false,
            error: T('error.cookieRefused', 'YouTube Music did not accept that cookie. Sign in again and copy a fresh Cookie header.'),
          };
        }
        return {ok: true, auth: {cookie: cookie}};
      },
    });
  }
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_home'},
    client: WEB,
    includeAuth: false,
    noVisitor: true,
    onBody: function () {
      return {ok: true, auth: {}};
    },
  });
}

// ---- reads ----------------------------------------------------------------

// A signed-in connection searches its own library; a guest has none, so the
// same question reaches the catalogue.
function search(args) {
  var query = trim(args.query);
  var limit = args.limit > 0 ? args.limit : 40;
  if (!query) return {ok: true, songs: []};
  var params = signedIn() ? LIBRARY_PARAMS : SONGS_PARAMS;
  return perform(args, {
    endpoint: 'search',
    body: {query: query, params: params},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, songs: extractSongs(body).slice(0, limit)};
    },
  });
}

function searchCatalogue(args) {
  var query = trim(args.query);
  var limit = args.limit > 0 ? args.limit : 40;
  if (!query) return {ok: true, songs: []};
  return perform(args, {
    endpoint: 'search',
    body: {query: query, params: SONGS_PARAMS},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, songs: extractSongs(body).slice(0, limit)};
    },
  });
}

function albums(args) {
  if (!signedIn()) return {ok: true, albums: []};
  var limit = args.limit > 0 ? args.limit : 60;
  var offset = args.offset > 0 ? args.offset : 0;
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_liked_albums'},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var all = extractAlbums(body);
      return {ok: true, albums: all.slice(offset, offset + limit)};
    },
  });
}

function recentlyAdded(args) {
  return albums(args);
}

function album(args) {
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: args.albumId},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var header = dig(body, ['header', 'musicDetailHeaderRenderer']) ||
        dig(body, ['header', 'musicResponsiveHeaderRenderer']) ||
        findFirstMap(body, 'musicResponsiveHeaderRenderer') ||
        findFirstMap(body, 'musicDetailHeaderRenderer');
      if (!header) return {ok: true, album: null};
      var name = runsText(header.title);
      if (!name) return {ok: true, album: null};
      var subtitle = runsList(header.subtitle);
      var result = {id: args.albumId, name: name};
      var artist = runsText(header.straplineTextOne) || subtitleArtist(subtitle);
      if (artist) result.artist = artist;
      var art = bestThumbnail(header.thumbnail) ||
        bestThumbnail(findFirstMap(header, 'croppedSquareThumbnailRenderer'));
      if (art) result.artId = art;
      var year = extractYear(subtitle);
      if (year) result.year = year;
      return {ok: true, album: result};
    },
  });
}

function albumSongs(args) {
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: args.albumId},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var header = dig(body, ['header', 'musicDetailHeaderRenderer']) ||
        dig(body, ['header', 'musicResponsiveHeaderRenderer']) ||
        findFirstMap(body, 'musicResponsiveHeaderRenderer') ||
        findFirstMap(body, 'musicDetailHeaderRenderer');
      var albumName = header ? runsText(header.title) : null;
      var albumArtist = header
        ? (runsText(header.straplineTextOne) ||
          subtitleArtist(runsList(header.subtitle)))
        : null;
      var albumArt = header ? bestThumbnail(header.thumbnail) : null;
      var songs = extractSongs(body);
      for (var i = 0; i < songs.length; i++) {
        var song = songs[i];
        if (!song.artist && albumArtist) song.artist = albumArtist;
        if (!song.album && albumName) song.album = albumName;
        if (!song.albumId) song.albumId = args.albumId;
        if (!song.track) song.track = i + 1;
        if (!song.artId && albumArt) song.artId = albumArt;
      }
      return {ok: true, songs: songs};
    },
  });
}

function playlists(args) {
  if (!signedIn()) return {ok: true, playlists: []};
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_liked_playlists'},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, playlists: extractPlaylists(body)};
    },
  });
}

function playlistSongs(args) {
  var id = text(args.playlistId);
  if (!id) return {ok: true, songs: []};
  var browseId = id.indexOf('VL') === 0 ? id : 'VL' + id;
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: browseId},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, songs: extractSongs(body)};
    },
  });
}

function artists(args) {
  if (!signedIn()) return {ok: true, artists: []};
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_library_corpus_track_artists'},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var found = extractArtists(body);
      if (found.length) return {ok: true, artists: found};
      return {
        endpoint: 'browse',
        body: {browseId: 'FEmusic_liked_artists'},
        client: WEB,
        includeAuth: true,
        onBody: function (fallback) {
          return {ok: true, artists: extractArtists(fallback)};
        },
      };
    },
  });
}

function artistAlbums(args) {
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: args.artistId},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, albums: extractAlbums(body)};
    },
  });
}

function randomSongs(args) {
  var size = args.size > 0 ? args.size : 40;
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_home'},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var songs = extractSongs(body);
      for (var i = songs.length - 1; i > 0; i--) {
        var j = Math.floor(Math.random() * (i + 1));
        var swap = songs[i];
        songs[i] = songs[j];
        songs[j] = swap;
      }
      return {ok: true, songs: songs.slice(0, size)};
    },
  });
}


// ---- liked videos ---------------------------------------------------------

function likedKey() {
  return text(cookieOf()).substring(0, 24);
}

function likedCached() {
  if (!LIKED) return null;
  if (LIKED.key !== likedKey()) return null;
  if (now() - LIKED.at > 30 * 1000) return null;
  return LIKED;
}

function rememberLiked(songs) {
  var ids = Object.create(null);
  for (var i = 0; i < songs.length; i++) ids[songs[i].id] = true;
  LIKED = {
    key: likedKey(),
    at: now(),
    ids: ids,
    songs: songs,
    count: songs.length,
  };
}

function clearLiked() {
  LIKED = null;
}

function likedRequest() {
  return postRequest({
    endpoint: 'browse',
    body: {browseId: 'VLLM'},
    client: WEB,
    includeAuth: true,
  });
}

function isFavourite(args) {
  var song = args.song || {};
  if (!signedIn()) return {ok: true, value: false};
  var cached = likedCached();
  if (cached) return {ok: true, value: !!cached.ids['' + song.id]};
  if (!args.__response) return likedRequest();
  var songs = extractSongs(parse(args) || {});
  rememberLiked(songs);
  return {ok: true, value: !!LIKED.ids['' + song.id]};
}

function setFavourite(args) {
  var song = args.song || {};
  if (!signedIn()) {
    return {ok: false, error: T('error.signInFavourites', 'Sign in to YouTube Music to change favourites.')};
  }
  if (!args.__response) {
    return postRequest({
      endpoint: args.value === true ? 'like/like' : 'like/removelike',
      body: {target: {videoId: song.id}},
      client: WEB,
      includeAuth: true,
    });
  }
  if (args.__response.status >= 400) {
    return {ok: false, error: T('error.refusedChange', 'YouTube Music refused the change.')};
  }
  clearLiked();
  return {ok: true};
}

function favouriteSongs(args) {
  if (!signedIn()) return {ok: true, songs: []};
  var cached = likedCached();
  if (cached) return {ok: true, songs: cached.songs};
  if (!args.__response) return likedRequest();
  var songs = extractSongs(parse(args) || {});
  rememberLiked(songs);
  return {ok: true, songs: songs};
}

// ---- similar / radio ------------------------------------------------------

function extractWatchNextSongs(root) {
  var songs = [];
  var seen = {};
  var items = findAllMaps(root, 'playlistPanelVideoRenderer');
  for (var i = 0; i < items.length; i++) {
    var item = items[i];
    var id = item.videoId;
    if (typeof id !== 'string' || !id || seen[id]) continue;
    var title = runsText(item.title);
    if (!title) continue;

    var song = {id: id, title: title};
    var runs = runsList(item.longBylineText || item.shortBylineText);
    for (var j = 0; j < runs.length; j++) {
      var value = runs[j].text;
      if (typeof value !== 'string' || isSeparator(value)) continue;
      var browseId = browseIdOf(runs[j]);
      if (browseId && browseId.indexOf('MPREb_') === 0) {
        if (!song.album) song.album = value;
        if (!song.albumId) song.albumId = browseId;
      } else if (browseId && browseId.indexOf('UC') === 0) {
        if (!song.artist) song.artist = value;
        if (!song.artistId) song.artistId = browseId;
      } else if (!song.artist) {
        song.artist = value;
      }
    }
    var duration = parseDuration(runsText(item.lengthText));
    if (duration) song.durationMs = duration;
    var art = bestThumbnail(item.thumbnail) || bestThumbnail(item);
    if (art) song.artId = art;
    var aspect = videoAspectOf(item);
    if (aspect) {
      song.artAspectRatio = aspect;
      song.videoAspectRatio = aspect;
    }
    seen[id] = true;
    songs.push(song);
  }
  return songs;
}

function similarSongs(args) {
  var song = args.song || {};
  var limit = args.limit > 0 ? args.limit : 30;
  if (!song.id) return {ok: true, songs: []};
  return perform(args, {
    endpoint: 'next',
    body: {
      videoId: song.id,
      playlistId: 'RDAMVM' + song.id,
      isAudioOnly: true,
    },
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, songs: extractWatchNextSongs(body).slice(0, limit)};
    },
  });
}

// ---- curated --------------------------------------------------------------

function extractHomeShelves(root) {
  var shelves = [];
  var items = findAllMaps(root, 'musicCarouselShelfRenderer');
  for (var i = 0; i < items.length; i++) {
    var item = items[i];
    var title = runsText(
      dig(item, ['header', 'musicCarouselShelfBasicHeaderRenderer', 'title']),
    );
    if (!title) continue;
    var songs = extractSongs(item);
    if (!songs.length) continue;
    shelves.push({title: title, songs: songs});
    if (shelves.length >= 6) break;
  }
  return shelves;
}

function landingShelves(args) {
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_home'},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      return {ok: true, shelves: extractHomeShelves(body)};
    },
  });
}

function digest(args) {
  if (!signedIn()) return {ok: true};
  var cached = likedCached();
  if (cached) {
    return cached.count ? {ok: true, tracks: cached.count} : {ok: true};
  }
  if (!args.__response) return likedRequest();
  var songs = extractSongs(parse(args) || {});
  rememberLiked(songs);
  return songs.length ? {ok: true, tracks: songs.length} : {ok: true};
}

// ---- store ----------------------------------------------------------------

function searchCatalog(args) {
  var term = trim(args.query);
  var limit = args.limit > 0 ? args.limit : 25;
  if (!term) return {ok: true, songs: [], albums: [], playlists: []};
  return perform(args, {
    endpoint: 'search',
    body: {query: term, params: SONGS_PARAMS},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var songs = extractSongs(body).slice(0, limit);
      return {
        endpoint: 'search',
        body: {query: term, params: ALBUMS_PARAMS},
        client: WEB,
        includeAuth: true,
        onBody: function (albumBody) {
          var albums = extractAlbums(albumBody).slice(0, limit);
          return {
            endpoint: 'search',
            body: {query: term, params: PLAYLISTS_PARAMS},
            client: WEB,
            includeAuth: true,
            onBody: function (playlistBody) {
              return {
                ok: true,
                songs: songs,
                albums: albums,
                playlists: extractPlaylists(playlistBody).slice(0, limit),
              };
            },
          };
        },
      };
    },
  });
}

function likePlaylist(target) {
  return postRequest({
    endpoint: 'like/like',
    body: {target: target},
    client: WEB,
    includeAuth: true,
  });
}

function libraryRequest(kind, id) {
  if (kind === 'albums') {
    return postRequest({
      endpoint: 'browse',
      body: {browseId: id},
      client: WEB,
      includeAuth: true,
    });
  }
  if (kind === 'playlists') {
    var playlistId = text(id);
    if (playlistId.indexOf('VL') === 0) playlistId = playlistId.substring(2);
    return likePlaylist({playlistId: playlistId});
  }
  return likePlaylist({videoId: id});
}

function addToLibrary(args) {
  var kind = text(args.kind);
  var ids = args.ids || [];
  if (!signedIn()) {
    return {ok: false, error: T('error.signInLibrary', 'Sign in to YouTube Music to add to the library.')};
  }
  if (!args.__response) {
    if (!ids.length) return {ok: true, added: 0};
    LIBRARY = {kind: kind, ids: ids, index: 0, added: 0, stage: 'write'};
    if (kind === 'albums') LIBRARY.stage = 'album';
    return libraryRequest(kind, ids[0]);
  }
  if (!LIBRARY) return {ok: true, added: 0};
  var status = args.__response.status;
  if (status >= 400) {
    if (LIBRARY.kind === 'songs') {
      LIBRARY = null;
      return {ok: false, error: T('error.refusedRequest', 'YouTube Music refused the request.')};
    }
  } else if (LIBRARY.stage === 'album') {
    var playlistId = findFirstString(parse(args) || {}, 'playlistId');
    if (playlistId) {
      LIBRARY.stage = 'write';
      return likePlaylist({playlistId: playlistId});
    }
  } else {
    LIBRARY.added++;
  }
  LIBRARY.index++;
  LIBRARY.stage = LIBRARY.kind === 'albums' ? 'album' : 'write';
  if (LIBRARY.index < LIBRARY.ids.length) {
    return libraryRequest(LIBRARY.kind, LIBRARY.ids[LIBRARY.index]);
  }
  var added = LIBRARY.added;
  LIBRARY = null;
  clearLiked();
  return {ok: true, added: added};
}

function addToPlaylist(args) {
  if (!signedIn()) {
    return {ok: false, error: T('error.signInPlaylists', 'Sign in to YouTube Music to edit playlists.')};
  }
  var playlist = args.playlist || {};
  var song = args.song || {};
  if (!args.__response) {
    var id = text(playlist.id);
    if (id.indexOf('VL') === 0) id = id.substring(2);
    return postRequest({
      endpoint: 'browse/edit_playlist',
      body: {
        playlistId: id,
        actions: [{action: 'ACTION_ADD_VIDEO', addedVideoId: song.id}],
      },
      client: WEB,
      includeAuth: true,
    });
  }
  if (args.__response.status >= 400) {
    return {ok: false, error: T('error.refusedPlaylist', 'YouTube Music refused to edit the playlist.')};
  }
  return {ok: true};
}

function editablePlaylists(args) {
  if (!signedIn()) return {ok: true, playlists: []};
  return perform(args, {
    endpoint: 'browse',
    body: {browseId: 'FEmusic_liked_playlists'},
    client: WEB,
    includeAuth: true,
    onBody: function (body) {
      var all = extractPlaylists(body);
      var out = [];
      for (var i = 0; i < all.length; i++) {
        if (all[i].id === 'LM' || all[i].id === 'VLLM') continue;
        out.push(all[i]);
      }
      return {ok: true, playlists: out};
    },
  });
}

// ---- playback -------------------------------------------------------------

function cacheKey(songId) {
  return text(cookieOf()).substring(0, 24) + '|' + text(songId);
}

function cachedStream(id) {
  var hit = STREAM_CACHE[cacheKey(id)];
  if (!hit) return null;
  if (hit.expires <= now()) {
    delete STREAM_CACHE[cacheKey(id)];
    return null;
  }
  return hit;
}

function expiryOf(url) {
  var match = text(url).match(/[?&]expire=(\d+)/);
  if (!match) return now() + 45 * 60 * 1000;
  var expires = parseInt(match[1], 10) * 1000 - 10 * 60 * 1000;
  if (expires <= now()) return now() + 5 * 60 * 1000;
  return expires;
}

function streamHeaders(client) {
  return {
    'User-Agent': client.ua,
    'Referer': ORIGIN + '/',
    'Accept': '*/*',
  };
}

function pickAudio(body) {
  var streaming = body && body.streamingData;
  if (!streaming) return null;
  var adaptive = streaming.adaptiveFormats;
  var best = null;
  var bestRate = -1;
  if (Array.isArray(adaptive)) {
    for (var i = 0; i < adaptive.length; i++) {
      var item = adaptive[i];
      if (!item || typeof item.mimeType !== 'string') continue;
      if (item.mimeType.indexOf('audio/') !== 0) continue;
      if (typeof item.url !== 'string' || !item.url) continue;
      var rate = typeof item.averageBitrate === 'number'
        ? item.averageBitrate
        : (typeof item.bitrate === 'number' ? item.bitrate : 0);
      if (rate >= bestRate) {
        bestRate = rate;
        best = item.url;
      }
    }
  }
  if (best) return best;
  var formats = streaming.formats;
  if (Array.isArray(formats)) {
    for (var j = 0; j < formats.length; j++) {
      if (formats[j] && typeof formats[j].url === 'string' && formats[j].url) {
        return formats[j].url;
      }
    }
  }
  if (typeof streaming.hlsManifestUrl === 'string' && streaming.hlsManifestUrl) {
    return streaming.hlsManifestUrl;
  }
  return null;
}

function pickVideo(body) {
  var streaming = body && body.streamingData;
  if (!streaming || !Array.isArray(streaming.formats)) return null;
  var best = null;
  for (var i = 0; i < streaming.formats.length; i++) {
    var item = streaming.formats[i];
    if (!item || typeof item.mimeType !== 'string') continue;
    if (item.mimeType.indexOf('video/') !== 0) continue;
    if (typeof item.url !== 'string' || !item.url) continue;
    var height = typeof item.height === 'number' ? item.height : 0;
    var rate = typeof item.averageBitrate === 'number'
      ? item.averageBitrate
      : (typeof item.bitrate === 'number' ? item.bitrate : 0);
    if (!best || height > best.height ||
        (height === best.height && rate > best.rate)) {
      best = {
        url: item.url,
        height: height,
        rate: rate,
        aspect: (typeof item.width === 'number' && typeof item.height === 'number' &&
          item.width > 0 && item.height > 0) ? item.width / item.height : undefined,
      };
    }
  }
  return best;
}

function streamUri(args) {
  var song = args.song || {};
  var id = text(song.id);
  if (!args.__response) {
    if (!id) return {ok: false, error: T('error.missingTrackId', 'YouTube Music track id is missing.')};
    var cached = cachedStream(id);
    if (cached) return {ok: true, url: cached.url, headers: cached.headers};
    STREAM = {index: 0, song: song};
    if (!visitorData && !visitorSkipped) {
      STREAM.stage = 'visitor';
      return visitorRequest();
    }
    STREAM.stage = 'player';
    return postRequest({
      endpoint: 'player',
      body: {videoId: id, contentCheckOk: true, racyCheckOk: true},
      client: PLAYER_CLIENTS[0],
      includeAuth: PLAYER_CLIENTS[0].includeAuth,
    });
  }

  if (!STREAM) return {ok: false, error: T('error.lostRequest', 'YouTube Music lost its request.')};
  if (STREAM.stage === 'visitor') {
    absorbVisitor(args);
    STREAM.stage = 'player';
    STREAM.index = 0;
    return postRequest({
      endpoint: 'player',
      body: {videoId: id, contentCheckOk: true, racyCheckOk: true},
      client: PLAYER_CLIENTS[0],
      includeAuth: PLAYER_CLIENTS[0].includeAuth,
    });
  }

  var body = parse(args);
  var client = PLAYER_CLIENTS[STREAM.index];
  var status = dig(body, ['playabilityStatus', 'status']);
  var url = pickAudio(body);
  if (status === 'OK' && url) {
    var headers = streamHeaders(client);
    var entry = {url: url, headers: headers, expires: expiryOf(url)};
    var key = cacheKey(id);
    var keys = Object.keys(STREAM_CACHE);
    if (keys.length >= 64) STREAM_CACHE = {};
    STREAM_CACHE[key] = entry;
    STREAM = null;
    return {ok: true, url: url, headers: headers};
  }
  STREAM.index++;
  if (STREAM.index < PLAYER_CLIENTS.length) {
    var next = PLAYER_CLIENTS[STREAM.index];
    return postRequest({
      endpoint: 'player',
      body: {videoId: id, contentCheckOk: true, racyCheckOk: true},
      client: next,
      includeAuth: next.includeAuth,
    });
  }
  STREAM = null;
  var reason = dig(body, ['playabilityStatus', 'reason']);
  return {
    ok: false,
    error: typeof reason === 'string' && reason
      ? reason
      : 'Could not resolve a YouTube Music stream.',
  };
}

function videoUri(args) {
  var song = args.song || {};
  var id = text(song.id);
  if (!song.videoAspectRatio) return {ok: true};
  if (!args.__response) {
    if (!id) return {ok: true};
    VIDEO = {stage: 'visitor'};
    if (!visitorData && !visitorSkipped) return visitorRequest();
    VIDEO.stage = 'player';
    return postRequest({
      endpoint: 'player',
      body: {videoId: id, contentCheckOk: true, racyCheckOk: true},
      client: VIDEO_CLIENT,
      includeAuth: false,
    });
  }
  if (!VIDEO) return {ok: true};
  if (VIDEO.stage === 'visitor') {
    absorbVisitor(args);
    VIDEO.stage = 'player';
    return postRequest({
      endpoint: 'player',
      body: {videoId: id, contentCheckOk: true, racyCheckOk: true},
      client: VIDEO_CLIENT,
      includeAuth: false,
    });
  }
  VIDEO = null;
  var body = parse(args);
  var status = dig(body, ['playabilityStatus', 'status']);
  if (status !== 'OK') return {ok: true};
  var picked = pickVideo(body);
  if (!picked) return {ok: true};
  return {
    ok: true,
    url: picked.url,
    headers: streamHeaders(VIDEO_CLIENT),
    aspectRatio: picked.aspect,
  };
}

// ---- lyrics ---------------------------------------------------------------

function captionTracks(body) {
  var renderer = dig(body, ['captions', 'playerCaptionsTracklistRenderer']);
  if (!renderer || !Array.isArray(renderer.captionTracks)) return [];
  var out = [];
  for (var i = 0; i < renderer.captionTracks.length; i++) {
    var track = renderer.captionTracks[i];
    if (track && typeof track.baseUrl === 'string' && track.baseUrl) {
      out.push(track);
    }
  }
  return out;
}

function decodeEntities(value) {
  var decoded = text(value)
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&nbsp;/g, ' ');
  return decoded.replace(/&#(\d+);/g, function (match, code) {
    var n = parseInt(code, 10);
    return isNaN(n) ? match : String.fromCharCode(n);
  });
}

function addCaptionLine(lines, atMs, raw) {
  var value = text(raw).replace(/<[^>]+>/g, '');
  value = decodeEntities(value);
  value = value.replace(/♪/g, '').replace(/\s+/g, ' ');
  value = trim(value);
  if (!value) return;
  if (/^[\s\[\](){}<>.,;:\-–—!?*]*$/.test(value)) return;
  if (lines.length && lines[lines.length - 1].text === value) return;
  lines.push({at: atMs, text: value});
}

function parseTimedText(body) {
  var lines = [];
  var trimmed = text(body).replace(/^\s+/, '');
  if (trimmed.indexOf('{') === 0) {
    try {
      var json = JSON.parse(body);
      var events = json && json.events;
      if (Array.isArray(events)) {
        for (var i = 0; i < events.length; i++) {
          var event = events[i];
          if (!event || typeof event.tStartMs !== 'number') continue;
          if (!Array.isArray(event.segs)) continue;
          var buffer = '';
          for (var j = 0; j < event.segs.length; j++) {
            if (event.segs[j] && typeof event.segs[j].utf8 === 'string') {
              buffer += event.segs[j].utf8;
            }
          }
          addCaptionLine(lines, event.tStartMs, buffer);
        }
      }
    } catch (e) {
      lines = [];
    }
  }
  if (lines.length) return lines;

  var pattern = /<p\b([^>]*)>([\s\S]*?)<\/p>/g;
  var match;
  while ((match = pattern.exec(body)) !== null) {
    var stamp = (match[1] || '').match(/\bt="(\d+)"/);
    if (!stamp) continue;
    addCaptionLine(lines, parseInt(stamp[1], 10), match[2]);
  }
  if (lines.length) return lines;

  // Older timedtext answers use <text start="1.5" dur="2">.</text>.
  var textPattern = /<text\b([^>]*)>([\s\S]*?)<\/text>/g;
  while ((match = textPattern.exec(body)) !== null) {
    var start = (match[1] || '').match(/\bstart="([\d.]+)"/);
    if (!start) continue;
    addCaptionLine(lines, Math.round(parseFloat(start[1]) * 1000), match[2]);
  }
  if (lines.length) return lines;

  var blocks = text(body).split(/\r?\n\s*\r?\n/);
  var time = /(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{3})\s*-->/;
  for (var k = 0; k < blocks.length; k++) {
    var head = blocks[k].match(time);
    if (!head) continue;
    var hours = parseInt(head[1] || '0', 10);
    var minutes = parseInt(head[2], 10);
    var seconds = parseInt(head[3], 10);
    var millis = parseInt(head[4], 10);
    addCaptionLine(
      lines,
      ((hours * 60 + minutes) * 60 + seconds) * 1000 + millis,
      blocks[k].substring(head.index + head[0].length),
    );
  }
  return lines;
}

function lrcFromLines(lines) {
  function pad(n) {
    return n < 10 ? '0' + n : '' + n;
  }
  var out = [];
  for (var i = 0; i < lines.length; i++) {
    var total = Math.max(0, lines[i].at);
    var minutes = Math.floor(total / 60000);
    var seconds = Math.floor((total % 60000) / 1000);
    var centis = Math.floor((total % 1000) / 10);
    out.push('[' + pad(minutes) + ':' + pad(seconds) + '.' + pad(centis) + ']' +
      lines[i].text);
  }
  return out.join('\n');
}

function playerRequest(songId, client, includeAuth) {
  return postRequest({
    endpoint: 'player',
    body: {videoId: songId, contentCheckOk: true, racyCheckOk: true},
    client: client,
    includeAuth: includeAuth,
  });
}

function lyricsNext(songId) {
  return postRequest({
    endpoint: 'next',
    body: {videoId: songId, isAudioOnly: true},
    client: WEB,
    includeAuth: true,
  });
}

function lyrics(args) {
  var song = args.song || {};
  var id = text(song.id);
  if (!args.__response) {
    if (!id) return {ok: true, lrc: ''};
    LYRICS = {stage: 'visitor', client: 0};
    if (!visitorData && !visitorSkipped) return visitorRequest();
    LYRICS.stage = 'player';
    return playerRequest(id, PLAYER_CLIENTS[0], false);
  }
  if (!LYRICS) return {ok: true, lrc: ''};
  if (LYRICS.stage === 'visitor') {
    absorbVisitor(args);
    LYRICS.stage = 'player';
    return playerRequest(id, PLAYER_CLIENTS[0], false);
  }
  if (LYRICS.stage === 'player') {
    var body = parse(args);
    var status = dig(body, ['playabilityStatus', 'status']);
    var tracks = captionTracks(body);
    if (tracks.length) {
      var manual = null;
      var auto = null;
      for (var i = 0; i < tracks.length; i++) {
        if (tracks[i].kind === 'asr') {
          if (!auto) auto = tracks[i];
        } else if (!manual) {
          manual = tracks[i];
        }
      }
      var chosen = manual || auto;
      if (chosen) {
        LYRICS.stage = 'captions';
        LYRICS.captions = chosen.baseUrl;
        return {http: {method: 'GET', url: chosen.baseUrl}};
      }
    }
    if (status === 'OK') {
      LYRICS.stage = 'next';
      return lyricsNext(id);
    }
    LYRICS.client++;
    if (LYRICS.client < PLAYER_CLIENTS.length) {
      return playerRequest(id, PLAYER_CLIENTS[LYRICS.client], false);
    }
    LYRICS.stage = 'next';
    return lyricsNext(id);
  }
  if (LYRICS.stage === 'captions') {
    var captions = args.__response.body || '';
    var captionLines = parseTimedText(captions);
    if (captionLines.length >= 2) {
      LYRICS = null;
      return {ok: true, lrc: lrcFromLines(captionLines)};
    }
    LYRICS.stage = 'next';
    return lyricsNext(id);
  }
  if (LYRICS.stage === 'next') {
    var next = parse(args);
    var browseId = findLyricsBrowseId(next || {});
    if (!browseId) {
      LYRICS = null;
      return {ok: true, lrc: ''};
    }
    LYRICS.stage = 'browse';
    return postRequest({
      endpoint: 'browse',
      body: {browseId: browseId},
      client: WEB,
      includeAuth: true,
    });
  }
  if (LYRICS.stage === 'browse') {
    var browse = parse(args);
    var found = lyricsText(browse || {});
    LYRICS = null;
    return {ok: true, lrc: found ? found : ''};
  }
  LYRICS = null;
  return {ok: true, lrc: ''};
}
