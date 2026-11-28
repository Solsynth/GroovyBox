package dev.solsynth.web_cookie_auth

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.MenuItem
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry

class WebCookieAuthPlugin :
    FlutterPlugin,
    MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    private lateinit var channel: MethodChannel
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingResult: Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "dev.solsynth.groovybox/web_cookie_auth")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        if (call.method != "signInAndGetCookies") {
            result.notImplemented()
            return
        }
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "No active Android activity.", null)
            return
        }
        val url = call.argument<String>("url")
        val targetHost = call.argument<String>("targetHost") ?: ""
        val requiredCookieNames =
            call.argument<List<String>>("requiredCookieNames") ?: emptyList()
        val title = call.argument<String>("title") ?: "Sign In"
        val userAgent = call.argument<String>("userAgent")
        if (url.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "Missing url", null)
            return
        }

        pendingResult?.success(null)
        pendingResult = result

        val intent = Intent(activity, WebCookieAuthActivity::class.java).apply {
            putExtra(WebCookieAuthActivity.EXTRA_URL, url)
            putExtra(WebCookieAuthActivity.EXTRA_TARGET_HOST, targetHost)
            putStringArrayListExtra(
                WebCookieAuthActivity.EXTRA_REQUIRED_COOKIES,
                ArrayList(requiredCookieNames)
            )
            putExtra(WebCookieAuthActivity.EXTRA_TITLE, title)
        }
        if (!userAgent.isNullOrBlank()) {
            intent.putExtra(WebCookieAuthActivity.EXTRA_USER_AGENT, userAgent)
        }
        activity.startActivityForResult(intent, REQUEST_CODE)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pendingResult ?: return true
        pendingResult = null
        if (resultCode == Activity.RESULT_OK) {
            result.success(data?.getStringExtra(WebCookieAuthActivity.EXTRA_RESULT_COOKIE))
        } else {
            result.success(null)
        }
        return true
    }

    companion object {
        private const val REQUEST_CODE = 9482
    }
}

class WebCookieAuthActivity : Activity() {
    private lateinit var webView: WebView
    private var targetHost: String = ""
    private var requiredCookieNames: List<String> = emptyList()
    private var userAgentOverride: String? = null
    private var finished = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val url = intent.getStringExtra(EXTRA_URL) ?: run {
            setResult(RESULT_CANCELED)
            finish()
            return
        }
        targetHost = (intent.getStringExtra(EXTRA_TARGET_HOST) ?: "").lowercase()
        requiredCookieNames =
            intent.getStringArrayListExtra(EXTRA_REQUIRED_COOKIES) ?: emptyList()
        title = intent.getStringExtra(EXTRA_TITLE) ?: "Sign In"
        userAgentOverride = intent.getStringExtra(EXTRA_USER_AGENT)
        actionBar?.setDisplayHomeAsUpEnabled(true)

        webView = WebView(this)
        setContentView(webView)

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(webView, true)
        cookieManager.removeAllCookies {
            cookieManager.flush()
            runOnUiThread {
                startWebView(url)
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun startWebView(url: String) {
        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        // Google Sign-In blocks embedded WebViews whose User-Agent contains "; wv".
        settings.userAgentString = userAgentOverride
            ?: settings.userAgentString.replace("; wv", "")

        webView.webChromeClient = WebChromeClient()
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?
            ): Boolean = false

            override fun onPageFinished(view: WebView?, pageUrl: String?) {
                super.onPageFinished(view, pageUrl)
                if (finished || pageUrl == null) return
                checkCookies(pageUrl)
            }
        }
        webView.loadUrl(url)
    }

    private fun checkCookies(pageUrl: String) {
        val host = Uri.parse(pageUrl).host?.lowercase() ?: return
        if (targetHost.isNotEmpty() && host != targetHost && !host.endsWith(".$targetHost")) {
            return
        }
        val rawCookie = CookieManager.getInstance().getCookie(pageUrl) ?: return
        if (rawCookie.isBlank()) return

        if (requiredCookieNames.isNotEmpty()) {
            val cookieNames = rawCookie.split(';')
                .mapNotNull { part ->
                    val eq = part.indexOf('=')
                    if (eq <= 0) null else part.substring(0, eq).trim()
                }
                .toSet()
            if (requiredCookieNames.none { it in cookieNames }) return
        }

        finished = true
        CookieManager.getInstance().flush()
        val data = Intent().apply {
            putExtra(EXTRA_RESULT_COOKIE, rawCookie)
        }
        setResult(RESULT_OK, data)
        finish()
    }

    override fun onOptionsItemSelected(item: MenuItem): Boolean {
        if (item.itemId == android.R.id.home) {
            setResult(RESULT_CANCELED)
            finish()
            return true
        }
        return super.onOptionsItemSelected(item)
    }

    override fun onDestroy() {
        if (::webView.isInitialized) {
            webView.destroy()
        }
        super.onDestroy()
    }

    companion object {
        const val EXTRA_URL = "url"
        const val EXTRA_TARGET_HOST = "targetHost"
        const val EXTRA_REQUIRED_COOKIES = "requiredCookieNames"
        const val EXTRA_TITLE = "title"
        const val EXTRA_USER_AGENT = "userAgent"
        const val EXTRA_RESULT_COOKIE = "cookie"
    }
}
