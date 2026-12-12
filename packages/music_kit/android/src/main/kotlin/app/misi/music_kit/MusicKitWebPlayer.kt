package app.misi.music_kit

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.webkit.WebViewAssetLoader
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Experimental MusicKit JS playback backend for Android.
 *
 * The native `MediaPlayback` SDK is the production path; this exists so a
 * `web_js` source can be played by the same MusicKit JS page the Web,
 * Windows and Linux hosts use, which is useful for testing that flow on a
 * device. It is a foreground WebView: background playback and media-session
 * integration are not provided here.
 */
class MusicKitWebPlayer(
    private val activity: Activity,
    private val onState: (Map<String, Any?>) -> Unit,
    private val onQueue: (Map<String, Any?>) -> Unit,
    private val onError: (String, String) -> Unit,
) {
    companion object {
        private const val TAG = "MusicKitWebPlayer"
        private const val ASSET_URL =
            "https://appassets.androidplatform.net/assets/flutter_assets/packages/music_kit/assets/musickit_player.html"
        private const val CHROME_UA =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
    }

    private data class PendingCommand(
        val type: String,
        val payload: JSONObject,
        val result: MethodChannel.Result? = null,
        val onResponse: ((JSONObject?, JSONObject?) -> Unit)? = null,
    )

    private var webView: WebView? = null
    private var popup: WebView? = null
    private var hostLoaded = false
    private var ready = false
    private var developerToken = ""
    private var musicUserToken = ""
    private var appName = "GroovyBox"
    private var appBuild = "1.0.0"
    private var storefrontId = ""

    /** Whether MusicKit JS itself accepted the token, not just whether one exists. */
    private var jsAuthorized = false
    private var authWarningSent = false

    private var pendingAuth: ((String?, String?) -> Unit)? = null
    private var authorizing = false

    private val queuedCommands = mutableListOf<PendingCommand>()
    private val pendingResponses = mutableMapOf<String, (JSONObject?, JSONObject?) -> Unit>()
    private var nextCommandId = 1
    private val mainHandler = Handler(Looper.getMainLooper())

    private var currentTime = 0.0
    private var duration = 0.0
    private var lastState: Map<String, Any?> = defaultState()

    val isReady: Boolean get() = ready
    val playbackTime: Double get() = currentTime
    val durationSeconds: Double get() = duration
    val state: Map<String, Any?> get() = lastState

    fun attach() {
        if (webView != null) return
        val view = createWebView()
        webView = view
        val decor = activity.window.decorView as? ViewGroup ?: run {
            view.destroy()
            webView = null
            return
        }
        // One pixel, transparent: Chromium keeps media running for an attached
        // view, and the Flutter UI underneath stays interactive.
        decor.addView(
            view,
            FrameLayout.LayoutParams(1, 1).apply { gravity = android.view.Gravity.TOP or android.view.Gravity.START }
        )
        view.alpha = 0f
        view.isClickable = false
        view.isFocusable = false
        view.loadUrl(ASSET_URL)
    }

    fun configure(
        developerToken: String,
        musicUserToken: String,
        appName: String?,
        appBuild: String?,
        storefrontId: String? = null,
    ) {
        this.developerToken = developerToken
        this.musicUserToken = musicUserToken
        this.appName = appName ?: "GroovyBox"
        this.appBuild = appBuild ?: "1.0.0"
        if (!storefrontId.isNullOrEmpty()) this.storefrontId = storefrontId
        authWarningSent = false
        if (hostLoaded) sendInit()
    }

    /**
     * Runs MusicKit JS `authorize()` in the player WebView itself.
     *
     * Authorizing in a separate WebView and copying the token does not work:
     * MusicKit JS's `musicUserToken` is effectively read-only, so the player
     * stayed unauthorized and served previews. This keeps one instance for
     * both the sign-in and the playback.
     */
    fun authorize(
        developerToken: String,
        appName: String?,
        appBuild: String?,
        callback: (String?, String?) -> Unit,
    ) {
        this.developerToken = developerToken
        this.appName = appName ?: "GroovyBox"
        this.appBuild = appBuild ?: "1.0.0"
        pendingAuth = callback
        when {
            ready -> requestAuthorize()
            hostLoaded -> sendInit()
        }
    }

    fun dispose() {
        queuedCommands.clear()
        pendingResponses.clear()
        pendingAuth = null
        authorizing = false
        webView?.let { view ->
            (view.parent as? ViewGroup)?.removeView(view)
            view.destroy()
        }
        webView = null
        popup?.let { view ->
            (view.parent as? ViewGroup)?.removeView(view)
            view.destroy()
        }
        popup = null
        hostLoaded = false
        ready = false
        jsAuthorized = false
        authWarningSent = false
    }

    // ── Playback commands ────────────────────────────────────────────────

    fun setQueue(
        itemType: String,
        items: List<Map<String, Any?>>,
        startingAt: Int,
        result: MethodChannel.Result,
    ) {
        val payload = JSONObject()
            .put("itemType", itemType)
            .put("items", JSONArray(items))
            .put("startingAt", startingAt)
        sendCommand("SET_QUEUE", payload, result)
    }

    fun play() = sendCommand("PLAY", JSONObject())
    fun pause() = sendCommand("PAUSE", JSONObject())
    fun stop() = sendCommand("STOP", JSONObject())
    fun restart() = sendCommand("RESTART", JSONObject())
    fun next() = sendCommand("NEXT", JSONObject())
    fun previous() = sendCommand("PREV", JSONObject())
    fun clearQueue() = sendCommand("CLEAR_QUEUE", JSONObject())

    fun seek(seconds: Double) =
        sendCommand("SEEK", JSONObject().put("seconds", seconds))

    fun setVolume(volume: Double) =
        sendCommand("SET_VOLUME", JSONObject().put("volume", volume))

    fun setRepeatMode(mode: Int) =
        sendCommand("SET_REPEAT_MODE", JSONObject().put("mode", mode))

    fun setShuffleMode(mode: Int) =
        sendCommand("SET_SHUFFLE_MODE", JSONObject().put("mode", mode))

    fun fetchLyrics(songId: String, storefront: String?, result: MethodChannel.Result) {
        val payload = JSONObject().put("songId", songId)
        if (!storefront.isNullOrEmpty()) payload.put("storefront", storefront)
        sendCommand("GET_LYRICS", payload, result)
    }

    // ── WebView plumbing ─────────────────────────────────────────────────

    @SuppressLint("SetJavaScriptEnabled")
    private fun createWebView(): WebView {
        val view = WebView(activity)
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            javaScriptCanOpenWindowsAutomatically = true
            setSupportMultipleWindows(true)
            mediaPlaybackRequiresUserGesture = false
            userAgentString = CHROME_UA
        }
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(view, true)
        }
        view.addJavascriptInterface(Bridge(), "MusicKitAndroid")
        val assetLoader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(activity))
            .build()
        view.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest
            ): WebResourceResponse? = assetLoader.shouldInterceptRequest(request.url)
        }
        view.webChromeClient = AuthChromeClient()
        return view
    }

    private inner class AuthChromeClient : WebChromeClient() {
        override fun onCreateWindow(
            view: WebView?,
            isDialog: Boolean,
            isUserGesture: Boolean,
            resultMsg: Message?
        ): Boolean {
            val popupView = createWebView()
            val parent = activity.window.decorView as? ViewGroup ?: return false
            parent.addView(
                popupView,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
            popup = popupView
            val transport = resultMsg?.obj as? WebView.WebViewTransport ?: return false
            transport.webView = popupView
            resultMsg.sendToTarget()
            return true
        }

        override fun onCloseWindow(window: WebView?) {
            super.onCloseWindow(window)
            if (window != null && window === popup) {
                (window.parent as? ViewGroup)?.removeView(window)
                window.destroy()
                popup = null
            }
        }
    }

    private inner class Bridge {
        @JavascriptInterface
        fun postMessage(raw: String) {
            activity.runOnUiThread { onBridgeMessage(raw) }
        }
    }

    private fun onBridgeMessage(raw: String) {
        val message = try {
            JSONObject(raw)
        } catch (_: Exception) {
            return
        }
        when (message.optString("kind")) {
            "event" -> onEvent(message)
            "response" -> onResponse(message)
        }
    }

    private fun onEvent(message: JSONObject) {
        val data = message.optJSONObject("data")
        when (message.optString("type")) {
            "HOST_LOADED" -> {
                hostLoaded = true
                sendInit()
            }
            "READY" -> {
                ready = true
                readAuth(data)
                noteAuthState(data)
                Log.i(
                    TAG,
                    "READY: isAuthorized=${data?.optBoolean("isAuthorized")} " +
                        "tokenLength=${musicUserToken.length} " +
                        "storefront=${data?.optString("storefrontId").orEmpty()} " +
                        "subscribed=${data?.opt("hasMusicSubscription")} " +
                        "drm=${data?.optJSONObject("drm")}"
                )
                if (pendingAuth != null) {
                    if (musicUserToken.isNotEmpty() &&
                        data?.optBoolean("isAuthorized") == true
                    ) {
                        completeAuth()
                    } else {
                        requestAuthorize()
                    }
                } else {
                    flushQueue()
                }
            }
            "AUTH_CHANGED" -> {
                readAuth(data)
                noteAuthState(data)
                Log.i(
                    TAG,
                    "AUTH_CHANGED: isAuthorized=${data?.optBoolean("isAuthorized")} " +
                        "tokenLength=${musicUserToken.length} " +
                        "storefront=${data?.optString("storefrontId").orEmpty()} " +
                        "subscribed=${data?.opt("hasMusicSubscription")} " +
                        "drm=${data?.optJSONObject("drm")}"
                )
                completeAuth()
            }
            "STATE_CHANGED" -> {
                lastState = toMap(data)
                onState(lastState)
            }
            "TIME_UPDATED" -> {
                currentTime = data?.optDouble("currentPlaybackTime", currentTime) ?: currentTime
                duration = data?.optDouble("currentPlaybackDuration", duration) ?: duration
            }
            "QUEUE_CHANGED" -> onQueue(toMap(data))
            "ERROR" -> {
                val code = data?.optString("code").orEmpty().ifEmpty { "ERR_BRIDGE" }
                val message = data?.optString("message").orEmpty().ifEmpty { "Apple Music WebView error" }
                failAuth(message)
                onError(code, message)
            }
        }
    }

    private fun onResponse(message: JSONObject) {
        val id = message.optString("id")
        val callback = pendingResponses.remove(id) ?: return
        callback(message.optJSONObject("result"), message.optJSONObject("error"))
    }

    private fun readAuth(data: JSONObject?) {
        if (data == null) return
        val token = data.optString("musicUserToken")
        if (token.isNotEmpty()) musicUserToken = token
    }

    /**
     * Trusts the MusicKit JS instance over the stored token.
     *
     * A token string only proves one was handed over: MusicKit validates it by
     * shape, and a session it does not accept plays every track as a 30-second
     * preview. Saying that out loud is better than a silent downgrade, and the
     * app can only offer the web sign-in when it knows the instance refused.
     */
    private fun noteAuthState(data: JSONObject?) {
        if (data == null) return
        jsAuthorized = data.optBoolean("isAuthorized")
        if (jsAuthorized) {
            authWarningSent = false
            return
        }
        if (musicUserToken.isEmpty() || pendingAuth != null || authWarningSent) return
        authWarningSent = true
        onError(
            "ERR_AUTH_REQUIRED",
            "The Apple Music web player is not signed in on this device, so it " +
                "can only stream previews. Reconnect Apple Music with the web sign-in."
        )
    }

    private fun requestAuthorize() {
        if (authorizing) return
        authorizing = true
        sendCommand(
            "AUTHORIZE",
            JSONObject(),
            onResponse = { response, error ->
                if (error != null) {
                    failAuth(
                        error.optString("message").ifEmpty { "Apple Music sign-in failed." }
                    )
                } else {
                    readAuth(response)
                    completeAuth()
                }
            }
        )
    }

    private fun completeAuth() {
        val callback = pendingAuth ?: return
        if (musicUserToken.isEmpty()) return
        pendingAuth = null
        authorizing = false
        callback(musicUserToken, null)
    }

    private fun failAuth(message: String) {
        val callback = pendingAuth ?: return
        pendingAuth = null
        authorizing = false
        callback(null, message)
    }

    private fun sendInit() {
        val payload = JSONObject()
            .put("developerToken", developerToken)
            .put("musicUserToken", musicUserToken)
            .put("storefrontId", storefrontId)
            .put("appName", appName)
            .put("appBuild", appBuild)
        sendCommand("INIT", payload)
    }

    private fun sendCommand(
        type: String,
        payload: JSONObject,
        result: MethodChannel.Result? = null,
        onResponse: ((JSONObject?, JSONObject?) -> Unit)? = null,
    ) {
        if (!ready && type != "INIT") {
            queuedCommands.add(PendingCommand(type, payload, result, onResponse))
            return
        }
        val id = (nextCommandId++).toString()
        if (result != null || onResponse != null) {
            val timeout = Runnable {
                if (pendingResponses.remove(id) != null) {
                    val message = "Apple Music WebView did not answer. Check the MusicKit log."
                    result?.error("ERR_PLAYER", message, null)
                    onResponse?.invoke(
                        null,
                        JSONObject().put("code", "ERR_PLAYER").put("message", message)
                    )
                }
            }
            mainHandler.postDelayed(timeout, 15_000)
            pendingResponses[id] = { response, error ->
                mainHandler.removeCallbacks(timeout)
                if (result != null) {
                    if (error != null) {
                        result.error(
                            error.optString("code").ifEmpty { "ERR_BRIDGE" },
                            error.optString("message").ifEmpty { "Apple Music WebView command failed" },
                            null
                        )
                    } else {
                        result.success(
                            if (type == "GET_LYRICS") response?.optString("ttml") else null
                        )
                    }
                }
                onResponse?.invoke(response, error)
            }
        }
        val envelope = JSONObject()
            .put("type", type)
            .put("payload", payload)
            .put("id", id)
            .toString()
        webView?.evaluateJavascript(
            "window.__musicKitReceive(${JSONObject.quote(envelope)});",
            null
        )
    }

    private fun flushQueue() {
        val queued = queuedCommands.toList()
        queuedCommands.clear()
        for (command in queued) {
            sendCommand(command.type, command.payload, command.result, command.onResponse)
        }
    }

    private fun toMap(json: JSONObject?): Map<String, Any?> {
        if (json == null) return emptyMap()
        val out = mutableMapOf<String, Any?>()
        for (key in json.keys()) out[key] = toValue(json.opt(key))
        return out
    }

    private fun toValue(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> toMap(value)
        is JSONArray -> (0 until value.length()).map { toValue(value.opt(it)) }
        is Int, is Long, is Double, is Boolean, is String -> value
        else -> value.toString()
    }

    private fun defaultState(): Map<String, Any?> = mapOf(
        "playbackRate" to 1.0,
        "playbackStatus" to 0,
        "repeatMode" to 0,
        "shuffleMode" to 0,
    )
}
