package app.misi.music_kit

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Message
import android.util.Log
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.webkit.WebViewAssetLoader
import org.json.JSONObject

/**
 * Hosts MusicKit JS in a WebView for `authorizeViaWeb`.
 *
 * Android has a native MusicKit SDK, but only the web SDK can mint a *web*
 * Music User Token (the `media-user-token` Apple's player API expects for
 * TTML lyrics). The page is the same `musickit_player.html` the Windows and
 * Linux hosts use, served over the secure WebViewAssetLoader origin so
 * MusicKit JS accepts it.
 */
class MusicKitWebAuthActivity : Activity() {
    companion object {
        const val EXTRA_DEVELOPER_TOKEN = "developerToken"
        const val EXTRA_APP_NAME = "appName"
        const val EXTRA_APP_BUILD = "appBuild"
        const val EXTRA_MUSIC_USER_TOKEN = "musicUserToken"
        const val EXTRA_ERROR = "error"

        private const val TAG = "MusicKitWebAuth"
        private const val ASSET_URL =
            "https://appassets.androidplatform.net/assets/flutter_assets/packages/music_kit/assets/musickit_player.html"

        // Some Apple sign-in pages treat the default Android WebView user
        // agent as unsupported; present a regular Chrome mobile agent.
        private const val CHROME_UA =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
    }

    private lateinit var root: FrameLayout
    private var webView: WebView? = null
    private var popup: WebView? = null
    private var authRequested = false
    private var finishedWithResult = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.getStringExtra(EXTRA_DEVELOPER_TOKEN).isNullOrEmpty()) {
            finishWithError("Apple Music developer token is missing.")
            return
        }

        root = FrameLayout(this)
        setContentView(root)
        val view = createWebView()
        webView = view
        root.addView(view, fullScreenParams())
        view.loadUrl(ASSET_URL)
    }

    private fun fullScreenParams() = FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        ViewGroup.LayoutParams.MATCH_PARENT
    )

    @SuppressLint("SetJavaScriptEnabled")
    private fun createWebView(): WebView {
        val view = WebView(this)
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
        // The page is our own bundled asset; this interface is what lets it
        // report HOST_LOADED / READY / AUTH_CHANGED back to Kotlin.
        view.addJavascriptInterface(Bridge(), "MusicKitAndroid")

        val assetLoader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .build()
        view.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest
            ): WebResourceResponse? = assetLoader.shouldInterceptRequest(request.url)

            override fun onReceivedError(
                view: WebView,
                request: WebResourceRequest,
                error: WebResourceError
            ) {
                // Subresources fail all the time (blocked cookies, an ad
                // blocker); only a failed document is fatal to the flow.
                if (request.isForMainFrame) {
                    finishWithError("Could not load MusicKit JS: ${error.description}")
                }
            }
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
            // MusicKit JS authorize() opens Apple's sign-in in a popup.
            val popupView = createWebView()
            root.addView(popupView, fullScreenParams())
            popup = popupView
            val transport = resultMsg?.obj as? WebView.WebViewTransport ?: return false
            transport.webView = popupView
            resultMsg.sendToTarget()
            return true
        }

        override fun onCloseWindow(window: WebView?) {
            super.onCloseWindow(window)
            if (window != null && window === popup) {
                root.removeView(window)
                window.destroy()
                popup = null
            }
        }
    }

    private inner class Bridge {
        @JavascriptInterface
        fun postMessage(raw: String) {
            runOnUiThread { onBridgeMessage(raw) }
        }
    }

    private fun onBridgeMessage(raw: String) {
        val message = try {
            JSONObject(raw)
        } catch (_: Exception) {
            return
        }
        when (message.optString("kind")) {
            "event" -> {
                val data = message.optJSONObject("data")
                when (message.optString("type")) {
                    "HOST_LOADED" -> sendInit()
                    "READY" -> {
                        readAuth(data)
                        if (!finishedWithResult && !authRequested) {
                            authRequested = true
                            sendCommand("AUTHORIZE", JSONObject(), "authorize")
                        }
                    }
                    "AUTH_CHANGED" -> readAuth(data)
                    "ERROR" -> finishWithError(
                        data?.optString("message") ?: "Apple Music web sign-in failed."
                    )
                }
            }
            "response" -> {
                message.optJSONObject("error")?.let {
                    finishWithError(it.optString("message"))
                }
                message.optJSONObject("result")?.let { readAuth(it) }
            }
        }
    }

    private fun sendInit() {
        val payload = JSONObject()
            .put("developerToken", intent.getStringExtra(EXTRA_DEVELOPER_TOKEN).orEmpty())
            .put("appName", intent.getStringExtra(EXTRA_APP_NAME) ?: "GroovyBox")
            .put("appBuild", intent.getStringExtra(EXTRA_APP_BUILD) ?: "1.0.0")
        sendCommand("INIT", payload, "init")
    }

    private fun readAuth(data: JSONObject?) {
        if (data == null) return
        val token = data.optString("musicUserToken")
        if (token.isNotEmpty() && data.optBoolean("isAuthorized", true)) {
            finishWithToken(token)
        }
    }

    private fun sendCommand(type: String, payload: JSONObject, id: String? = null) {
        val envelope = JSONObject()
            .put("type", type)
            .put("payload", payload)
        if (id != null) envelope.put("id", id)
        webView?.evaluateJavascript(
            "window.__musicKitReceive(${JSONObject.quote(envelope.toString())});",
            null
        )
    }

    private fun finishWithToken(token: String) {
        if (finishedWithResult) return
        finishedWithResult = true
        CookieManager.getInstance().flush()
        setResult(RESULT_OK, Intent().putExtra(EXTRA_MUSIC_USER_TOKEN, token))
        finish()
    }

    private fun finishWithError(message: String) {
        if (finishedWithResult) return
        finishedWithResult = true
        Log.e(TAG, message)
        setResult(RESULT_CANCELED, Intent().putExtra(EXTRA_ERROR, message))
        finish()
    }

    private fun finishCancelled() {
        if (finishedWithResult) return
        finishedWithResult = true
        setResult(RESULT_CANCELED)
        finish()
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        val currentPopup = popup
        if (currentPopup != null) {
            root.removeView(currentPopup)
            currentPopup.destroy()
            popup = null
            return
        }
        finishCancelled()
    }

    override fun onDestroy() {
        webView?.destroy()
        webView = null
        popup?.destroy()
        popup = null
        super.onDestroy()
    }
}
