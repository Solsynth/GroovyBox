# GroovyBox plugins

Example library plugins. **None of these are bundled with the app.** The
binary contains no third-party resolver: `plugins/` is not listed under
`flutter.assets`, so `flutter build` never ships it. If someone adds it there,
the app would ship resolvers it cannot licence, which is the one thing this
folder exists to avoid.

A plugin is a folder with `manifest.json` and `main.js`. Install one from
**Settings → Plugins → Install from folder…**, or browse published packages in
**Settings → Plugins → Browse marketplace…**; either way the app copies it into
its own plugins directory (`{appSupport}/plugins/<plugin id>`), loads it, and
every provider it declares becomes a library you can connect like any other.

## The three examples

|Folder|Provider|What it does|
|---|---|---|
|`kugou/`|Kugou Music|Search, stream (sq → 320 → 128), lyrics|
|`kuwo/`|Kuwo Music|Search, stream, lyrics|
|`bilibili/`|Bilibili|WBI-signed video search, DASH audio stream with a `Referer` header, and a muxed stream for video mode|

Each was written against the live service in November 2026 and answers today.
A service that changes its API breaks its plugin, not the app: the row shows
the plugin's own failure and every other library keeps working.

## Writing your own

### manifest.json

```json
{
  "id": "dev.example.myprovider",
  "name": "My provider",
  "version": "1.0.0",
  "entry": "main.js",
  "permissions": ["networkInternet"],
  "providers": [
    {
      "id": "myprovider",
      "name": "My provider",
      "requiresAuth": false,
      "streaming": true,
      "functions": ["search", "streamUri", "lyrics"],
      "icon": "myprovider.svg"
    }
  ]
}
```

The first four keys are the runtime's own manifest. `providers` is GroovyBox's
addition: one entry per connectable library. `functions` names the contract
functions you implement — omit it to mean "all of them", or list a subset so
the app answers the rest with emptiness instead of calling a function you never
wrote. The ids under `dev.groovybox.*` belong to the plugins above; pick your
own reverse-domain id.

`streaming: true` says the provider reaches one catalog whose item ids are
global across accounts. Library Sync then stores the provider's links under the
plugin/provider identity, so signing in with a second account of the same
service extends the same library instead of creating a second one. Leave it
false (or omit it) for a provider backed by a user-hosted server: its item ids
only mean something on that server, so each connection must sync separately.

### Sign-in

A provider that needs an account declares how it signs in. `requiresAuth` is
still understood — it means a username/password form — but `auth` can name
any of the shapes the app knows how to draw:

```json
"auth": { "type": "credentials" },
"auth": { "type": "token", "label": "API token" },
"auth": { "type": "cookie", "label": "Session cookie" },
"auth": {
  "type": "webview",
  "url": "https://music.example.com/login",
  "requiredCookies": ["MUSIC_U"],
  "cookieName": "MUSIC_U"
},
"auth": { "type": "qr", "prepare": "qrPrepare", "poll": "qrPoll" }
```

`token` and `cookie` default to one field; name it with `key`, `label`, `hint`
and `secret`. `credentials` takes the two usual fields unless `fields` lists
others. `webview` opens the provider's own page in the platform's browser
sheet and returns the site's `Cookie` header; `targetHost` defaults to the
host of `url`, and an empty `requiredCookies` accepts any cookie. The header is
stored under `cookieName` (`cookie` by default) and also passed to `connect`
as `args[cookieName]` when the provider declares one.

A provider that talks to a user-hosted server (a NetEase API bridge, say)
declares where its address goes. The config's own `baseUrl` is the manifest id,
so the typed address is kept in the auth map:

```json
"auth": {
  "type": "qr",
  "address": {
    "key": "bridge",
    "label": "Server address",
    "hint": "https://your-bridge.example.com"
  }
}
```

The address field sits above the other inputs. It is passed to `connect` and
the QR functions as `baseUrl`, and stored as `__groovybox_auth__.bridge` (or
whatever key you chose) for every later call.

A `qr` provider implements two synchronous functions:

```js
// Returns {ok: true, image: 'data:image/png;base64,...', session: 'abc'}
function qrPrepare(args) { ... }

// Returns {ok: true, state: 801 | 802 | 803, auth: {...}, session?}
function qrPoll(args) { ... } // params.session is what qrPrepare returned
```

`801` means waiting, `802` means scanned and waiting for confirmation, `803`
means authorized (include `auth`), and `800` means the code expired. The app
polls every two seconds and stores the `auth` map from the `803` answer. The
provider's own state can live in a JS global; calls are serialised per plugin.

A provider that declares `connect` is called after a WebView or QR sign-in too,
when it wants to validate the session or exchange it for a token. A provider
without `connect` gets the typed fields stored as `__groovybox_auth__`
directly, so a service that only needs an API token needs no extra JS.

### Icons

A provider may name an SVG with `"icon": "myprovider.svg"`. The path is
relative to the plugin folder and is copied with the rest of the plugin; it
appears in the setup picker, the connected-library rows and the source filter.
A file outside the folder is ignored, and a missing or unreadable icon leaves
the library usable with the app's extension mark.

The key belongs inside a provider entry: the runtime already gives a
top-level `icon` a different meaning (a Material Symbols name).

If you would rather keep everything in `manifest.json`, use `"iconSvg"` in
the provider entry with the SVG markup itself:

```json
"providers": [
  {
    "id": "myprovider",
    "name": "My provider",
    "iconSvg": "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><circle cx=\"12\" cy=\"12\" r=\"10\" fill=\"#2eb0c7\"/></svg>"
  }
]
```

Use `currentColor` for parts that should follow the app's theme. SVG scripts
and external resources are not run; the markup is only drawn.

### Provider options

A provider can expose per-connection settings. The host renders them in the
setup form and in the library's settings sheet; the chosen values are stored
with the connection and published to every plugin call as
`__groovybox_config__.options`.

```json
"options": [
  {
    "key": "quality",
    "label": "Stream quality",
    "description": "Higher quality uses more bandwidth.",
    "type": "choice",
    "default": "320",
    "choices": [
      { "value": "128", "label": "128 kbps" },
      { "value": "320", "label": "320 kbps" }
    ]
  },
  { "key": "preferLossless", "label": "Prefer lossless", "type": "toggle", "default": "true" }
]
```

`type` is `choice`, `toggle` or `text`; `key` and `label` are required, and
`label`/`description` may be translation keys or literal text. Read the value
synchronously:

```js
function streamUri(args) {
  var quality = __groovybox_config__.options.quality || '320';
  // ...
}
```

### main.js

JS runs in a sandbox and is **synchronous**: no `await`, no `fetch`, no
`XMLHttpRequest`. To reach the network, a function returns a request; the host
performs it and calls the same function again with the answer attached:

```js
function search(args) {
  if (!args.__response) {
    return {http: {
      method: 'GET',
      url: 'https://api.example.com/search?q=' + encodeURIComponent(args.query),
    }};
  }
  var body = JSON.parse(args.__response.body);
  return {ok: true, songs: body.results.map(function (row) {
    return {
      id: String(row.id),
      title: row.title,
      artist: row.artist,
      durationMs: row.duration * 1000,
      artId: row.cover,           // a full URL; `{size}` is replaced by the app
    };
  })};
}
```

`args.__response` is `{status, headers, body}`; the body is always plain text,
because not every service answers JSON (Kuwo answers a JavaScript object
literal, Bilibili strips punctuation from signed queries). A call may make up
to 8 requests; keep a multi-step chain in a module-level variable or in your
own field on `args` (`args.__step = 2`), which the host re-sends on every round
trip.

Answers are `{ok: true, ...}` or `{ok: false, error: 'human text'}`. Never
throw: the app shows the error string under the library row.

### Contract

|Function|Argument|Answer|
|---|---|---|
|`search`|`{query, limit}`|`{ok, songs}`|
|`albumSongs`|`{albumId}`|`{ok, songs}`|
|`albums`|`{limit, offset}`|`{ok, albums}`|
|`album`|`{albumId}`|`{ok, album}`|
|`playlists`|`{}`|`{ok, playlists}`|
|`playlistSongs`|`{playlistId}`|`{ok, songs}`|
|`artists`|`{}`|`{ok, artists}`|
|`artistAlbums`|`{artistId}`|`{ok, albums}`|
|`recentlyAdded`|`{limit}`|`{ok, albums}`|
|`randomSongs`|`{size}`|`{ok, songs}`|
|`streamUri`|`{song}`|`{ok, url, headers?}` or `{ok, previewUrl}`|
|`videoUri`|`{song}`|`{ok, url, headers?, aspectRatio?}` (muxed audio+video)|
|`lyrics`|`{song}`|`{ok, lrc}` (`''` = none)|
|`connect`|`{baseUrl, ...declaredFields, authType}`|`{ok, auth}`|
|`qrPrepare`|`{baseUrl}`|`{ok, image, session?}`|
|`qrPoll`|`{baseUrl, session?}`|`{ok, state, auth?}`|
|`digest`|`{}`|`{ok, tracks?}`|

Shapes: `song` is `{id, title, artist, artistId?, album?, albumId?, artId?,
artAspectRatio?, videoAspectRatio?, durationMs?, track?, discNumber?, year?}`;
`album` is `{id, name, artist?, artistId?, artId?, songCount?, durationMs?,
year?}`; `artist` is `{id, name, artId?, albumCount?}`; `playlist` is `{id,
name, owner?, songCount?, durationMs?, artId?}`.

`artAspectRatio` is the cover's own width/height (`1` for a sleeve, `16/9`
for a video thumbnail); omit it for square covers. `videoAspectRatio` marks a
song that can be watched and tells the player's video control what shape to
expect. A provider that declares `videoUri` is asked for a muxed audio+video
URL when the user opens video mode; answer `aspectRatio` when you know the
real frame shape.

`streamUri` answering `previewUrl` instead of `url` is how a provider says "the
track is behind a paywall": the app plays that excerpt only when no other
connected library has the full recording, which is the same path a NetEase
paywall takes.

`artId` is a full cover URL, with an optional literal `{size}` that the app
replaces with the pixel size it needs. Bilibili serves a single size, so its
urls carry no token.

### Host calls

Two synchronous functions are available besides your own JS:

```js
sendMessage('api:groovybox:md5', JSON.stringify({value: text})); // hex md5
sendMessage('api:groovybox:log', JSON.stringify({level: 'info', message: text}));
```

`md5` exists because a signature (Kugou's, Bilibili's WBI) has to be computed
before the call returns, and the sandbox has no crypto. Kugou uses it for
`md5(hash + 'kgcloudv2')`; Bilibili for its `w_rid`.

Two globals are set before every call: `__groovybox_auth__` (the auth map the
app persisted — from `connect`, a WebView cookie, a QR authorization or the
typed fields themselves) and `__groovybox_config__` (`{baseUrl, options}`). A
plugin that needs a cookie or a token keeps it there:

```js
function connect(args) {
  return {ok: true, auth: {cookie: 'the cookie you signed in with'}};
}
function search(args) {
  var me = __groovybox_auth__ || {};
  ...
}
```

## What a plugin can reach

Only its own sandbox and the two host calls above. It cannot read the user's
other libraries, the filesystem, or the app's database. Its network requests
are made by the app with a 12 s connect / 25 s receive timeout, and each call
is serialised per plugin so two providers cannot interleave their state.
