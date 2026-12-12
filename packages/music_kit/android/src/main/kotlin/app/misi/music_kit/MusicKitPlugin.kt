package app.misi.music_kit

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.lang.reflect.InvocationHandler
import java.lang.reflect.Method
import java.lang.reflect.Proxy

/**
 * Native Android MusicKit plugin backed by Apple's official MusicKit for Android
 * AARs (`musickitauth` + `mediaplayback`) placed in `packages/music_kit/android/libs/`.
 *
 * Skips the WebView/MusicKit JS flow on Android completely.
 *
 * Developer Token lookup order:
 *   1. Passed via `configure(developerToken: ...)` or `requestUserToken(developerToken)`
 *   2. `<meta-data android:name="com.apple.android.music.DEVELOPER_TOKEN" .../>` in AndroidManifest.xml
 */
class MusicKitPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    private companion object {
        const val TAG = "MusicKitPlugin"
        const val METHOD_CHANNEL = "plugins.misi.app/music_kit"
        const val PLAYER_STATE_CHANNEL = "plugins.misi.app/music_kit/player_state"
        const val PLAYER_QUEUE_CHANNEL = "plugins.misi.app/music_kit/player_queue"
        const val SUBSCRIPTION_CHANNEL = "plugins.misi.app/music_kit/music_subscription"
        const val ERROR_CHANNEL = "plugins.misi.app/music_kit/error"

        const val PREFS_NAME = "app.misi.music_kit.prefs"
        const val KEY_USER_TOKEN = "music_user_token"
        const val KEY_DEV_TOKEN = "developer_token"
        const val KEY_STOREFRONT = "music_storefront"
        const val MANIFEST_DEV_TOKEN_KEY = "com.apple.android.music.DEVELOPER_TOKEN"

        const val REQUEST_CODE_APPLE_MUSIC_AUTH = 0x414D // "AM"
        const val REQUEST_CODE_APPLE_MUSIC_WEB_AUTH = 0x4157 // "AW"

        const val AUTH_FACTORY_CLASS = "com.apple.android.sdk.authentication.AuthenticationFactory"
        const val TOKEN_PROVIDER_CLASS = "com.apple.android.sdk.authentication.TokenProvider"
        const val PLAYER_FACTORY_CLASS = "com.apple.android.music.playback.controller.MediaPlayerControllerFactory"
        const val PLAYER_LISTENER_CLASS = "com.apple.android.music.playback.controller.MediaPlayerController\$Listener"
        const val CATALOG_PROVIDER_BUILDER_CLASS =
            "com.apple.android.music.playback.queue.CatalogPlaybackQueueItemProvider\$Builder"
        const val LIBRARY_PROVIDER_BUILDER_CLASS =
            "com.apple.android.music.playback.queue.LibraryPlaybackQueueItemProvider\$Builder"
        const val STATION_PROVIDER_BUILDER_CLASS =
            "com.apple.android.music.playback.queue.StationPlaybackQueueItemProvider\$Builder"
        const val PLAYBACK_QUEUE_PROVIDER_CLASS =
            "com.apple.android.music.playback.queue.PlaybackQueueItemProvider"
        const val MEDIA_ITEM_TYPE_CLASS = "com.apple.android.music.playback.model.MediaItemType"
        const val MEDIA_CONTAINER_TYPE_CLASS = "com.apple.android.music.playback.model.MediaContainerType"
        const val PLAYBACK_STATE_CLASS = "com.apple.android.music.playback.model.PlaybackState"
        const val REPEAT_MODE_CLASS = "com.apple.android.music.playback.model.PlaybackRepeatMode"
        const val SHUFFLE_MODE_CLASS = "com.apple.android.music.playback.model.PlaybackShuffleMode"

        const val ERR_ANDROID_SDK_MISSING = "ERR_ANDROID_SDK_MISSING"
        const val ERR_NO_ACTIVITY = "ERR_NO_ACTIVITY"
        const val ERR_NO_DEVELOPER_TOKEN = "ERR_NO_DEVELOPER_TOKEN"
        const val ERR_AUTH_FAILED = "ERR_AUTH_FAILED"
        const val ERR_PLAYER = "ERR_PLAYER"
    }

    private lateinit var applicationContext: Context
    private lateinit var prefs: SharedPreferences
    private lateinit var methodChannel: MethodChannel
    private lateinit var playerStateChannel: EventChannel
    private lateinit var playerQueueChannel: EventChannel
    private lateinit var subscriptionChannel: EventChannel
    private lateinit var errorChannel: EventChannel

    private val mainHandler = Handler(Looper.getMainLooper())

    private var activityBinding: ActivityPluginBinding? = null
    private var activity: Activity? = null

    private var playerStateSink: EventChannel.EventSink? = null
    private var playerQueueSink: EventChannel.EventSink? = null
    private var subscriptionSink: EventChannel.EventSink? = null
    private var errorSink: EventChannel.EventSink? = null

    private var developerToken: String = ""
    private var musicUserToken: String = ""
    private var storefrontId: String = ""

    private var authManager: Any? = null
    private var mediaPlayerController: Any? = null

    private var pendingAuthResult: MethodChannel.Result? = null
    private var pendingAuthReturnsTokenOnly: Boolean = false
    private var pendingWebAuthResult: MethodChannel.Result? = null

    /** MusicKit JS playback backend, used when a source signed in via web. */
    private var webPlayer: MusicKitWebPlayer? = null
    private var useWebPlayer = false
    private var webDeveloperToken = ""
    private var webMusicUserToken = ""
    private var webAppName = "GroovyBox"
    private var webAppBuild = "1.0.0"

    private var lastQueueEntries: List<Map<String, Any?>> = emptyList()
    private var lastCurrentIndex: Int = -1

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        musicUserToken = prefs.getString(KEY_USER_TOKEN, "") ?: ""
        storefrontId = prefs.getString(KEY_STOREFRONT, "") ?: ""
        developerToken = readManifestDeveloperToken()
            .ifEmpty { prefs.getString(KEY_DEV_TOKEN, "") ?: "" }

        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL)
        methodChannel.setMethodCallHandler(this)

        playerStateChannel = EventChannel(binding.binaryMessenger, PLAYER_STATE_CHANNEL)
        playerStateChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                playerStateSink = events
            }
            override fun onCancel(arguments: Any?) {
                playerStateSink = null
            }
        })

        playerQueueChannel = EventChannel(binding.binaryMessenger, PLAYER_QUEUE_CHANNEL)
        playerQueueChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                playerQueueSink = events
            }
            override fun onCancel(arguments: Any?) {
                playerQueueSink = null
            }
        })

        subscriptionChannel = EventChannel(binding.binaryMessenger, SUBSCRIPTION_CHANNEL)
        subscriptionChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                subscriptionSink = events
            }
            override fun onCancel(arguments: Any?) {
                subscriptionSink = null
            }
        })

        errorChannel = EventChannel(binding.binaryMessenger, ERROR_CHANNEL)
        errorChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                errorSink = events
            }
            override fun onCancel(arguments: Any?) {
                errorSink = null
            }
        })
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        playerStateChannel.setStreamHandler(null)
        playerQueueChannel.setStreamHandler(null)
        subscriptionChannel.setStreamHandler(null)
        errorChannel.setStreamHandler(null)
        releasePlayer()
        releaseWebPlayer()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        activity = binding.activity
        binding.addActivityResultListener(this)
        if (useWebPlayer) {
            ensureWebPlayer()?.configure(
                webDeveloperToken,
                webMusicUserToken,
                webAppName,
                webAppBuild
            )
        }
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
        releaseWebPlayer()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
        releaseWebPlayer()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // A `web_js` source is played by the WebView MusicKit JS backend; all
        // other sources keep using the native MediaPlayback SDK.
        if (call.method != "configure" && useWebPlayer &&
            handleWebPlayerCall(call.method, call, result)
        ) {
            return
        }
        when (call.method) {
            "configure" -> handleConfigure(call, result)
            "unauthorize" -> handleUnauthorize(result)
            "authorizationStatus" -> handleAuthorizationStatus(result)
            "requestAuthorizationStatus" -> handleRequestAuthorizationStatus(call, result)
            "requestDeveloperToken" -> result.success(developerToken)
            "requestUserToken" -> handleRequestUserToken(call, result)
            "authorizeViaWeb" -> handleAuthorizeViaWeb(call, result)
            "currentCountryCode" -> result.success(applicationContext.resources.configuration.locales[0]?.country?.lowercase() ?: "us")
            "isPreparedToPlay" -> result.success(mediaPlayerController != null)
            "playbackTime" -> handlePlaybackTime(result)
            "duration" -> handleDuration(result)
            "seekToPosition" -> handleSeek(call, result)
            "setVolume" -> result.success(null) // Android uses system media stream volume
            "musicPlayerState" -> result.success(currentPlayerStateMap())
            "play" -> handlePlayerAction("play", result)
            "pause" -> handlePlayerAction("pause", result)
            "stop" -> handlePlayerAction("stop", result)
            "prepareToPlay" -> result.success(null)
            "restartCurrentEntry" -> handleRestart(result)
            "skipToNextEntry" -> handlePlayerAction("skipToNextItem", result)
            "skipToPreviousEntry" -> handlePlayerAction("skipToPreviousItem", result)
            "clearQueue" -> handleClearQueue(result)
            "setQueue" -> handleSetQueue(call, result)
            "setQueueWithItems" -> handleSetQueueWithItems(call, result)
            "repeatMode" -> result.success(currentRepeatMode())
            "setRepeatMode" -> handleSetRepeatMode(call, result)
            "toggleRepeatMode" -> handleToggleRepeatMode(result)
            "shuffleMode" -> result.success(currentShuffleMode())
            "setShuffleMode" -> handleSetShuffleMode(call, result)
            "toggleShuffleMode" -> handleToggleShuffleMode(result)
            else -> result.notImplemented()
        }
    }

    private fun readManifestDeveloperToken(): String {
        return try {
            val appInfo = applicationContext.packageManager.getApplicationInfo(
                applicationContext.packageName,
                PackageManager.GET_META_DATA
            )
            appInfo.metaData?.getString(MANIFEST_DEV_TOKEN_KEY)?.trim() ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun isAuthSdkAvailable(): Boolean = try {
        Class.forName(AUTH_FACTORY_CLASS)
        true
    } catch (_: ClassNotFoundException) {
        false
    }

    private fun isPlaybackSdkAvailable(): Boolean = try {
        Class.forName(PLAYER_FACTORY_CLASS)
        true
    } catch (_: ClassNotFoundException) {
        false
    }

    private fun handleConfigure(call: MethodCall, result: MethodChannel.Result) {
        val devToken = call.argument<String>("developerToken")?.trim()
        val userToken = call.argument<String>("musicUserToken")?.trim()
        val authMode = call.argument<String>("authMode")
        if (!devToken.isNullOrEmpty()) {
            developerToken = devToken
            prefs.edit().putString(KEY_DEV_TOKEN, devToken).apply()
        }
        if (!userToken.isNullOrEmpty()) {
            musicUserToken = userToken
            prefs.edit().putString(KEY_USER_TOKEN, userToken).apply()
        }
        useWebPlayer = authMode == "web_js"
        webDeveloperToken = developerToken
        webMusicUserToken = musicUserToken
        webAppName = call.argument<String>("appName") ?: "GroovyBox"
        webAppBuild = call.argument<String>("appBuild") ?: "1.0.0"
        val storefrontId = call.argument<String>("storefrontId")?.trim().orEmpty()
        if (useWebPlayer) {
            // One backend owns the output: switching to the WebView must
            // silence the native controller, and vice versa.
            releasePlayer()
            ensureWebPlayer()?.configure(
                webDeveloperToken,
                webMusicUserToken,
                webAppName,
                webAppBuild,
                storefrontId
            )
        } else {
            releaseWebPlayer()
        }
        result.success(null)
    }

    private fun releaseWebPlayer() {
        webPlayer?.dispose()
        webPlayer = null
    }

    private fun ensureWebPlayer(): MusicKitWebPlayer? {
        webPlayer?.let { return it }
        val currentActivity = activity ?: return null
        val player = MusicKitWebPlayer(
            currentActivity,
            onState = { state -> mainHandler.post { playerStateSink?.success(state) } },
            onQueue = { queue -> mainHandler.post { playerQueueSink?.success(queue) } },
            onError = { code, message -> emitError(code, message) },
        )
        player.attach()
        webPlayer = player
        return player
    }

    /**
     * Playback calls for a `web_js` source, answered by MusicKit JS instead of
     * the native MediaPlayback SDK. Returns false for methods that belong to
     * the native/auth path.
     */
    private fun handleWebPlayerCall(
        method: String,
        call: MethodCall,
        result: MethodChannel.Result
    ): Boolean {
        val player = webPlayer
        when (method) {
            "isPreparedToPlay" -> result.success(player?.isReady == true)
            "playbackTime" -> result.success(player?.playbackTime ?: 0.0)
            "duration" -> result.success(player?.durationSeconds ?: 0.0)
            "musicPlayerState" -> result.success(player?.state ?: defaultWebState())
            "prepareToPlay" -> result.success(null)
            "play" -> { player?.play(); result.success(null) }
            "pause" -> { player?.pause(); result.success(null) }
            "stop" -> { player?.stop(); result.success(null) }
            "restartCurrentEntry" -> { player?.restart(); result.success(null) }
            "skipToNextEntry" -> { player?.next(); result.success(null) }
            "skipToPreviousEntry" -> { player?.previous(); result.success(null) }
            "clearQueue" -> { player?.clearQueue(); result.success(null) }
            "seekToPosition" -> {
                player?.seek((call.arguments as? Number)?.toDouble() ?: 0.0)
                result.success(null)
            }
            "setVolume" -> {
                player?.setVolume(
                    ((call.arguments as? Number)?.toDouble() ?: 1.0).coerceIn(0.0, 1.0)
                )
                result.success(null)
            }
            "repeatMode" -> result.success(
                (player?.state?.get("repeatMode") as? Number)?.toInt() ?: 0
            )
            "setRepeatMode" -> {
                player?.setRepeatMode((call.arguments as? Number)?.toInt() ?: 0)
                result.success(null)
            }
            "toggleRepeatMode" -> {
                val current = (player?.state?.get("repeatMode") as? Number)?.toInt() ?: 0
                val next = (current + 1) % 3
                player?.setRepeatMode(next)
                result.success(next)
            }
            "shuffleMode" -> result.success(
                (player?.state?.get("shuffleMode") as? Number)?.toInt() ?: 0
            )
            "setShuffleMode" -> {
                player?.setShuffleMode((call.arguments as? Number)?.toInt() ?: 0)
                result.success(null)
            }
            "toggleShuffleMode" -> {
                val current = (player?.state?.get("shuffleMode") as? Number)?.toInt() ?: 0
                val next = if (current == 0) 1 else 0
                player?.setShuffleMode(next)
                result.success(next)
            }
            "setQueue" -> {
                val item = call.argument<Map<String, Any?>>("item")
                val type = call.argument<String>("type") ?: "songs"
                if (player == null || item == null) {
                    result.error(ERR_PLAYER, "Apple Music web player is not ready.", null)
                } else {
                    player.setQueue(type, listOf(item), 0, result)
                }
            }
            "setQueueWithItems" -> {
                val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                val type = call.argument<String>("type") ?: "songs"
                val startingAt = call.argument<Int>("startingAt") ?: 0
                if (player == null) {
                    result.error(ERR_PLAYER, "Apple Music web player is not ready.", null)
                } else {
                    player.setQueue(type, items, startingAt, result)
                }
            }
            "fetchLyrics" -> {
                val songId = call.argument<String>("songId") ?: ""
                val storefront = call.argument<String>("storefront")
                if (player == null || songId.isEmpty()) {
                    result.success(null)
                } else {
                    player.fetchLyrics(songId, storefront, result)
                }
            }
            else -> return false
        }
        return true
    }

    private fun defaultWebState(): Map<String, Any?> = mapOf(
        "playbackRate" to 1.0,
        "playbackStatus" to 0,
        "repeatMode" to 0,
        "shuffleMode" to 0,
    )

    private fun handleUnauthorize(result: MethodChannel.Result) {
        musicUserToken = ""
        storefrontId = ""
        prefs.edit().remove(KEY_USER_TOKEN).remove(KEY_STOREFRONT).apply()
        releasePlayer()
        result.success(null)
    }

    private fun handleAuthorizationStatus(result: MethodChannel.Result) {
        val status = if (musicUserToken.isNotEmpty()) 0 else 2 // 0 = authorized, 2 = notDetermined
        result.success(
            mapOf(
                "status" to status,
                "musicUserToken" to musicUserToken.ifEmpty { null }
            )
        )
    }

    private fun handleRequestAuthorizationStatus(call: MethodCall, result: MethodChannel.Result) {
        if (musicUserToken.isNotEmpty()) {
            result.success(mapOf("status" to 0, "musicUserToken" to musicUserToken))
            return
        }
        val startScreenMessage = call.argument<String>("startScreenMessage")
        launchNativeAuth(developerToken, startScreenMessage, returnsTokenOnly = false, result = result)
    }

    private fun handleRequestUserToken(call: MethodCall, result: MethodChannel.Result) {
        val passedToken = call.argument<String>("developerToken")?.trim()
        if (!passedToken.isNullOrEmpty()) {
            developerToken = passedToken
            prefs.edit().putString(KEY_DEV_TOKEN, passedToken).apply()
        }
        if (musicUserToken.isNotEmpty()) {
            result.success(musicUserToken)
            return
        }
        val startScreenMessage = call.argument<String>("startScreenMessage")
        launchNativeAuth(developerToken, startScreenMessage, returnsTokenOnly = true, result = result)
    }

    /**
     * Opens MusicKit JS in a WebView and returns the web Music User Token.
     *
     * Separate from [launchNativeAuth]: the native SDK signs the account in
     * for playback, while this path mints the `media-user-token` that Apple's
     * web player API wants for TTML lyrics.
     */
    private fun handleAuthorizeViaWeb(call: MethodCall, result: MethodChannel.Result) {
        val passedToken = call.argument<String>("developerToken")?.trim()
        if (!passedToken.isNullOrEmpty()) {
            developerToken = passedToken
            prefs.edit().putString(KEY_DEV_TOKEN, passedToken).apply()
        }
        if (developerToken.isEmpty()) {
            val msg = "Apple Music developer token is missing. Sign in with SolarPass or configure APPLE_MUSIC_DEVELOPER_TOKEN."
            emitError(ERR_NO_DEVELOPER_TOKEN, msg)
            result.error(ERR_NO_DEVELOPER_TOKEN, msg, null)
            return
        }
        val player = ensureWebPlayer()
        if (player == null) {
            result.error(ERR_NO_ACTIVITY, "No active Android Activity for Apple Music web sign-in.", null)
            return
        }
        if (pendingWebAuthResult != null) {
            result.error(ERR_AUTH_FAILED, "An Apple Music web sign-in is already in progress.", null)
            return
        }
        pendingWebAuthResult = result
        Log.i(TAG, "Starting MusicKit JS web sign-in in the player WebView")
        // Authorize in the same MusicKit JS instance that will play. Copying
        // the token into a second WebView leaves that instance unauthorized,
        // which is why it served previews.
        player.authorize(
            developerToken,
            call.argument<String>("appName") ?: "GroovyBox",
            call.argument<String>("appBuild") ?: "1.0.0",
        ) { token, error ->
            val pending = pendingWebAuthResult
            pendingWebAuthResult = null
            when {
                !token.isNullOrEmpty() -> {
                    musicUserToken = token
                    prefs.edit().putString(KEY_USER_TOKEN, token).apply()
                    Log.i(TAG, "Apple Music web authorized: tokenLength=${token.length}")
                    pending?.success(token)
                }
                !error.isNullOrEmpty() -> {
                    Log.e(TAG, "Apple Music web sign-in failed: $error")
                    pending?.error(ERR_AUTH_FAILED, error, null)
                }
                else -> pending?.success(null)
            }
        }
    }

    private fun launchNativeAuth(
        devToken: String,
        startScreenMessage: String?,
        returnsTokenOnly: Boolean,
        result: MethodChannel.Result
    ) {
        if (!isAuthSdkAvailable()) {
            val msg = "Apple MusicKit Android SDK (musickitauth AAR) is not bundled in packages/music_kit/android/libs/."
            emitError(ERR_ANDROID_SDK_MISSING, msg)
            result.error(ERR_ANDROID_SDK_MISSING, msg, null)
            return
        }
        if (devToken.isEmpty()) {
            val msg = "Apple Music developer token is missing. Configure APPLE_MUSIC_DEVELOPER_TOKEN or AndroidManifest meta-data."
            emitError(ERR_NO_DEVELOPER_TOKEN, msg)
            result.error(ERR_NO_DEVELOPER_TOKEN, msg, null)
            return
        }
        val currentActivity = activity
        if (currentActivity == null) {
            result.error(ERR_NO_ACTIVITY, "No active Android Activity for Apple Music sign-in.", null)
            return
        }

        try {
            val factoryClass = Class.forName(AUTH_FACTORY_CLASS)
            val createMethod = factoryClass.getMethod("createAuthenticationManager", Context::class.java)
            val manager = createMethod.invoke(null, applicationContext)
            authManager = manager

            val createBuilderMethod = manager.javaClass.getMethod("createIntentBuilder", String::class.java)
            val builder = createBuilderMethod.invoke(manager, devToken)

            if (!startScreenMessage.isNullOrEmpty()) {
                try {
                    val setMsg = builder.javaClass.getMethod("setStartScreenMessage", String::class.java)
                    setMsg.invoke(builder, startScreenMessage)
                } catch (_: Exception) {
                    // Optional in older SDK versions
                }
            }

            val buildMethod = builder.javaClass.getMethod("build")
            val intent = buildMethod.invoke(builder) as Intent

            pendingAuthResult = result
            pendingAuthReturnsTokenOnly = returnsTokenOnly
            Log.i(TAG, "launchNativeAuth: tokenOnly=$returnsTokenOnly component=${intent.component}")
            currentActivity.startActivityForResult(intent, REQUEST_CODE_APPLE_MUSIC_AUTH)
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to launch Apple Music sign-in", t)
            val msg = "Failed to launch Apple Music sign-in: ${t.message ?: t.javaClass.name}"
            emitError(ERR_AUTH_FAILED, msg)
            result.error(ERR_AUTH_FAILED, msg, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_CODE_APPLE_MUSIC_WEB_AUTH) {
            val pending = pendingWebAuthResult ?: return true
            pendingWebAuthResult = null
            if (resultCode == Activity.RESULT_OK) {
                val token = data
                    ?.getStringExtra(MusicKitWebAuthActivity.EXTRA_MUSIC_USER_TOKEN)
                    .orEmpty()
                if (token.isNotEmpty()) {
                    musicUserToken = token
                    prefs.edit().putString(KEY_USER_TOKEN, token).apply()
                    Log.i(TAG, "Apple Music web authorized: tokenLength=${token.length}")
                    pending.success(token)
                } else {
                    pending.success(null)
                }
            } else {
                val error = data?.getStringExtra(MusicKitWebAuthActivity.EXTRA_ERROR)
                if (error.isNullOrEmpty()) {
                    pending.success(null) // cancelled, not a failure
                } else {
                    Log.e(TAG, "Apple Music web sign-in failed: $error")
                    pending.error(ERR_AUTH_FAILED, error, null)
                }
            }
            return true
        }
        if (requestCode != REQUEST_CODE_APPLE_MUSIC_AUTH) return false
        val pending = pendingAuthResult ?: return false
        pendingAuthResult = null
        val tokenOnly = pendingAuthReturnsTokenOnly
        Log.i(TAG, "onActivityResult: resultCode=$resultCode tokenOnly=$tokenOnly data=${data?.dataString}")

        val manager = authManager
        if (manager == null || data == null) {
            if (tokenOnly) {
                pending.error(ERR_AUTH_FAILED, "Apple Music authorization was cancelled.", null)
            } else {
                pending.success(mapOf("status" to 1, "musicUserToken" to null)) // denied
            }
            return true
        }

        try {
            val handleMethod = manager.javaClass.getMethod("handleTokenResult", Intent::class.java)
            val tokenResult = handleMethod.invoke(manager, data)
            val isError = tokenResult.javaClass.getMethod("isError").invoke(tokenResult) as Boolean
            if (!isError) {
                val token = tokenResult.javaClass.getMethod("getMusicUserToken").invoke(tokenResult) as? String ?: ""
                if (token.isNotEmpty()) {
                    musicUserToken = token
                    prefs.edit().putString(KEY_USER_TOKEN, token).apply()
                    // The playback SDK asks its TokenProvider for the storefront
                    // the account belongs to; the auth result is the only place
                    // that states it.
                    val storefront = try {
                        tokenResult.javaClass.getMethod("getAppleMusicStorefrontId")
                            .invoke(tokenResult) as? String
                    } catch (_: Exception) {
                        try {
                            tokenResult.javaClass.getMethod("getStorefrontId")
                                .invoke(tokenResult) as? String
                        } catch (_: Exception) {
                            null
                        }
                    }
                    if (!storefront.isNullOrEmpty()) {
                        storefrontId = storefront
                        prefs.edit().putString(KEY_STOREFRONT, storefront).apply()
                    }
                    Log.i(
                        TAG,
                        "Apple Music authorized: tokenLength=${token.length} storefront=${storefront ?: ""}"
                    )
                    if (tokenOnly) {
                        pending.success(token)
                    } else {
                        pending.success(mapOf("status" to 0, "musicUserToken" to token))
                    }
                    return true
                }
            }
            val errorObj = tokenResult.javaClass.getMethod("getError").invoke(tokenResult)
            val errorName = errorObj?.toString() ?: "UNKNOWN"
            if (errorName == "USER_CANCELLED") {
                // Cancelling is an answer, not a failure: the connect screen
                // already words "access was refused" for it.
                if (tokenOnly) {
                    pending.error(ERR_AUTH_FAILED, "Apple Music authorization was cancelled.", null)
                } else {
                    pending.success(mapOf("status" to 1, "musicUserToken" to null))
                }
            } else {
                // NO_SUBSCRIPTION / SUBSCRIPTION_EXPIRED / TOKEN_FETCH_ERROR
                // say something the user (or developer) can act on, so do not
                // flatten them into the generic denied status.
                val msg = "Apple Music authorization failed: $errorName"
                emitError(ERR_AUTH_FAILED, msg)
                pending.error(ERR_AUTH_FAILED, msg, null)
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Apple Music auth result handling failed", t)
            val msg = "Error handling Apple Music auth result: ${t.message ?: t.javaClass.name}"
            emitError(ERR_AUTH_FAILED, msg)
            try {
                pending.error(ERR_AUTH_FAILED, msg, null)
            } catch (_: Throwable) {
                // The channel may already have been completed by the SDK.
            }
        }
        return true
    }

    private fun ensurePlayerController(): Any? {
        if (mediaPlayerController != null) return mediaPlayerController
        if (!isPlaybackSdkAvailable()) return null
        if (developerToken.isEmpty() || musicUserToken.isEmpty()) return null

        return try {
            // Load Apple native playback libraries if present
            try {
                System.loadLibrary("c++_shared")
                System.loadLibrary("appleMusicSDK")
            } catch (_: UnsatisfiedLinkError) {
                // SDK may load these internally depending on version
            }

            val tokenProviderClass = Class.forName(TOKEN_PROVIDER_CLASS)
            val tokenProvider = Proxy.newProxyInstance(
                tokenProviderClass.classLoader,
                arrayOf(tokenProviderClass)
            ) { _, method, _ ->
                when (method.name) {
                    "getDeveloperToken" -> developerToken
                    "getUserToken" -> musicUserToken
                    "getAppleMusicStoreFrontId" -> storefrontId.ifEmpty { null }
                    else -> null
                }
            }

            val factoryClass = Class.forName(PLAYER_FACTORY_CLASS)
            val createMethod = factoryClass.getMethod(
                "createLocalController",
                Context::class.java,
                tokenProviderClass
            )
            val controller = createMethod.invoke(null, applicationContext, tokenProvider)

            val listenerClass = Class.forName(PLAYER_LISTENER_CLASS)
            val listener = Proxy.newProxyInstance(
                listenerClass.classLoader,
                arrayOf(listenerClass),
                PlayerListenerHandler()
            )
            controller.javaClass.getMethod("addListener", listenerClass).invoke(controller, listener)

            mediaPlayerController = controller
            controller
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to initialize Android MusicKit player", t)
            emitError(ERR_PLAYER, "Failed to initialize Android MusicKit player: ${t.message ?: t.javaClass.name}")
            null
        }
    }

    private fun releasePlayer() {
        val controller = mediaPlayerController ?: return
        mediaPlayerController = null
        try {
            controller.javaClass.getMethod("stop").invoke(controller)
            controller.javaClass.getMethod("release").invoke(controller)
        } catch (_: Exception) {
        }
    }

    private fun handlePlayerAction(methodName: String, result: MethodChannel.Result) {
        val controller = ensurePlayerController()
        if (controller == null) {
            val msg = if (!isPlaybackSdkAvailable()) {
                "Apple MusicKit Android playback SDK (mediaplayback AAR) is not bundled in packages/music_kit/android/libs/."
            } else {
                "Apple Music player is not initialized (missing developer or user token)."
            }
            val code = if (!isPlaybackSdkAvailable()) ERR_ANDROID_SDK_MISSING else ERR_PLAYER
            emitError(code, msg)
            result.error(code, msg, null)
            return
        }
        try {
            controller.javaClass.getMethod(methodName).invoke(controller)
            result.success(null)
        } catch (e: Exception) {
            val msg = "Player action $methodName failed: ${e.cause?.message ?: e.message}"
            emitError(ERR_PLAYER, msg)
            result.error(ERR_PLAYER, msg, null)
        }
    }

    private fun handleRestart(result: MethodChannel.Result) {
        val controller = ensurePlayerController()
        if (controller == null) {
            result.success(null)
            return
        }
        try {
            controller.javaClass.getMethod("seekToPosition", Long::class.javaPrimitiveType)
                .invoke(controller, 0L)
            result.success(null)
        } catch (e: Exception) {
            result.error(ERR_PLAYER, "Restart failed: ${e.message}", null)
        }
    }

    private fun handleSeek(call: MethodCall, result: MethodChannel.Result) {
        val seconds = (call.arguments as? Number)?.toDouble() ?: 0.0
        val controller = ensurePlayerController()
        if (controller == null) {
            result.success(null)
            return
        }
        try {
            val millis = (seconds.coerceAtLeast(0.0) * 1000.0).toLong()
            controller.javaClass.getMethod("seekToPosition", Long::class.javaPrimitiveType)
                .invoke(controller, millis)
            result.success(null)
        } catch (e: Exception) {
            result.error(ERR_PLAYER, "Seek failed: ${e.message}", null)
        }
    }

    private fun handlePlaybackTime(result: MethodChannel.Result) {
        val controller = mediaPlayerController
        if (controller == null) {
            result.success(0.0)
            return
        }
        try {
            val millis = controller.javaClass.getMethod("getCurrentPosition").invoke(controller) as? Long ?: 0L
            result.success(millis.coerceAtLeast(0L) / 1000.0)
        } catch (_: Exception) {
            result.success(0.0)
        }
    }

    private fun handleDuration(result: MethodChannel.Result) {
        val controller = mediaPlayerController
        if (controller == null) {
            result.success(0.0)
            return
        }
        try {
            val millis = controller.javaClass.getMethod("getDuration").invoke(controller) as? Long ?: 0L
            result.success(millis.coerceAtLeast(0L) / 1000.0)
        } catch (_: Exception) {
            result.success(0.0)
        }
    }

    private fun handleClearQueue(result: MethodChannel.Result) {
        lastQueueEntries = emptyList()
        lastCurrentIndex = -1
        try {
            mediaPlayerController?.let {
                it.javaClass.getMethod("stop").invoke(it)
            }
        } catch (_: Exception) {
        }
        emitQueue()
        result.success(null)
    }

    @Suppress("UNCHECKED_CAST")
    private fun handleSetQueue(call: MethodCall, result: MethodChannel.Result) {
        val type = call.argument<String>("type") ?: "songs"
        val item = call.argument<Map<String, Any?>>("item")
        if (item == null) {
            result.error(ERR_PLAYER, "Missing queue item.", null)
            return
        }
        prepareQueue(type, listOf(item), 0, result)
    }

    @Suppress("UNCHECKED_CAST")
    private fun handleSetQueueWithItems(call: MethodCall, result: MethodChannel.Result) {
        val type = call.argument<String>("type") ?: "songs"
        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
        val startingAt = call.argument<Int>("startingAt") ?: 0
        prepareQueue(type, items, startingAt, result)
    }

    private fun prepareQueue(
        itemType: String,
        items: List<Map<String, Any?>>,
        startingAt: Int,
        result: MethodChannel.Result
    ) {
        val controller = ensurePlayerController()
        if (controller == null) {
            val code = if (!isPlaybackSdkAvailable()) ERR_ANDROID_SDK_MISSING else ERR_PLAYER
            val msg = if (!isPlaybackSdkAvailable()) {
                "Apple MusicKit Android playback SDK (mediaplayback AAR) is not bundled in packages/music_kit/android/libs/."
            } else {
                "Apple Music player is not initialized."
            }
            emitError(code, msg)
            result.error(code, msg, null)
            return
        }

        val ids = items.mapNotNull { it["id"]?.toString() }.filter { it.isNotEmpty() }
        if (ids.isEmpty()) {
            handleClearQueue(result)
            return
        }

        try {
            val queueProvider = when (itemType.lowercase()) {
                "stations" -> buildStationProvider(ids)
                else -> buildSongProvider(items, ids, startingAt)
            }
            val providerInterface = Class.forName(PLAYBACK_QUEUE_PROVIDER_CLASS)
            controller.javaClass.getMethod("prepare", providerInterface, Boolean::class.javaPrimitiveType)
                .invoke(controller, queueProvider, false)

            lastQueueEntries = items.mapIndexed { idx, raw -> serializeInputEntry(raw, idx) }
            lastCurrentIndex = startingAt.coerceIn(0, (lastQueueEntries.size - 1).coerceAtLeast(0))
            emitQueue()
            result.success(null)
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to prepare Apple Music queue", t)
            val msg = "Failed to prepare Apple Music queue: ${t.cause?.message ?: t.message ?: t.javaClass.name}"
            emitError(ERR_PLAYER, msg)
            result.error(ERR_PLAYER, msg, null)
        }
    }

    /**
     * Builds a queue for songs with the provider the resource belongs to.
     *
     * SDK 1.1.x splits catalog and library content into two builders, and
     * `items()` is what takes song ids. `MediaItemType` only names SONG and
     * UPLOADED_AUDIO; albums, playlists and stations are container types.
     * The old code passed song ids to `containers()` with a non-existent
     * `MediaItemType.STATION`/`ALBUM`, so only the plain song path resolved.
     */
    private fun buildSongProvider(
        items: List<Map<String, Any?>>,
        ids: List<String>,
        startingAt: Int
    ): Any {
        val isLibrary = items.firstOrNull().let { item ->
            val attributes = item?.get("attributes") as? Map<*, *>
            val playParams = attributes?.get("playParams") as? Map<*, *>
            playParams?.get("isLibrary") == true
        }
        val builderClass = Class.forName(
            if (isLibrary) LIBRARY_PROVIDER_BUILDER_CLASS else CATALOG_PROVIDER_BUILDER_CLASS
        )
        val builder = builderClass.getDeclaredConstructor().newInstance()
        val songType = Class.forName(MEDIA_ITEM_TYPE_CLASS).getField("SONG").getInt(null)

        builderClass.getMethod("items", Int::class.javaPrimitiveType, Array<String>::class.java)
            .invoke(builder, songType, ids.toTypedArray())

        if (startingAt > 0 && startingAt < ids.size) {
            builderClass.getMethod("startItemIndex", Int::class.javaPrimitiveType)
                .invoke(builder, startingAt)
        }
        return builderClass.getMethod("build").invoke(builder)
    }

    /**
     * Builds a station queue. A station is a container, not a song, and the
     * SDK has a dedicated provider whose `containers` takes one station id.
     */
    private fun buildStationProvider(ids: List<String>): Any {
        val builderClass = Class.forName(STATION_PROVIDER_BUILDER_CLASS)
        val builder = builderClass.getDeclaredConstructor().newInstance()
        val stationType = Class.forName(MEDIA_CONTAINER_TYPE_CLASS)
            .getField("RADIO_STATION").getInt(null)
        builderClass.getMethod("containers", Int::class.javaPrimitiveType, String::class.java)
            .invoke(builder, stationType, ids.first())
        return builderClass.getMethod("build").invoke(builder)
    }

    private fun currentPlaybackStatus(): Int {
        val controller = mediaPlayerController ?: return 0
        return try {
            val state = controller.javaClass.getMethod("getPlaybackState").invoke(controller) as? Int ?: 0
            val stateClass = Class.forName(PLAYBACK_STATE_CLASS)
            val playing = stateClass.getField("PLAYING").getInt(null)
            val paused = stateClass.getField("PAUSED").getInt(null)
            when (state) {
                playing -> 1
                paused -> 2
                else -> 0
            }
        } catch (_: Exception) {
            0
        }
    }

    private fun currentRepeatMode(): Int {
        val controller = mediaPlayerController ?: return 0
        return try {
            val mode = controller.javaClass.getMethod("getRepeatMode").invoke(controller) as? Int ?: 0
            mode.coerceIn(0, 2)
        } catch (_: Exception) {
            0
        }
    }

    private fun handleSetRepeatMode(call: MethodCall, result: MethodChannel.Result) {
        val mode = (call.arguments as? Number)?.toInt() ?: 0
        try {
            mediaPlayerController?.javaClass
                ?.getMethod("setRepeatMode", Int::class.javaPrimitiveType)
                ?.invoke(mediaPlayerController, mode.coerceIn(0, 2))
        } catch (_: Exception) {
        }
        result.success(null)
    }

    private fun handleToggleRepeatMode(result: MethodChannel.Result) {
        val next = (currentRepeatMode() + 1) % 3
        try {
            mediaPlayerController?.javaClass
                ?.getMethod("setRepeatMode", Int::class.javaPrimitiveType)
                ?.invoke(mediaPlayerController, next)
        } catch (_: Exception) {
        }
        result.success(next)
    }

    private fun currentShuffleMode(): Int {
        val controller = mediaPlayerController ?: return 0
        return try {
            val mode = controller.javaClass.getMethod("getShuffleMode").invoke(controller) as? Int ?: 0
            if (mode == 0) 0 else 1
        } catch (_: Exception) {
            0
        }
    }

    private fun handleSetShuffleMode(call: MethodCall, result: MethodChannel.Result) {
        val mode = (call.arguments as? Number)?.toInt() ?: 0
        try {
            mediaPlayerController?.javaClass
                ?.getMethod("setShuffleMode", Int::class.javaPrimitiveType)
                ?.invoke(mediaPlayerController, if (mode == 0) 0 else 1)
        } catch (_: Exception) {
        }
        result.success(null)
    }

    private fun handleToggleShuffleMode(result: MethodChannel.Result) {
        val next = if (currentShuffleMode() == 0) 1 else 0
        try {
            mediaPlayerController?.javaClass
                ?.getMethod("setShuffleMode", Int::class.javaPrimitiveType)
                ?.invoke(mediaPlayerController, next)
        } catch (_: Exception) {
        }
        result.success(next)
    }

    private fun currentPlayerStateMap(): Map<String, Any> = mapOf(
        "playbackRate" to 1.0,
        "playbackStatus" to currentPlaybackStatus(),
        "repeatMode" to currentRepeatMode(),
        "shuffleMode" to currentShuffleMode()
    )

    @Suppress("UNCHECKED_CAST")
    private fun serializeInputEntry(raw: Map<String, Any?>, index: Int): Map<String, Any?> {
        val attrs = raw["attributes"] as? Map<String, Any?> ?: emptyMap()
        val id = raw["id"]?.toString() ?: "entry-$index"
        return mapOf(
            "id" to id,
            "title" to (attrs["name"]?.toString() ?: ""),
            "subtitle" to attrs["artistName"]?.toString(),
            "artwork" to attrs["artwork"],
            "item" to raw
        )
    }

    private fun emitState() {
        val state = currentPlayerStateMap()
        mainHandler.post { playerStateSink?.success(state) }
    }

    private fun emitQueue() {
        val current = if (lastCurrentIndex in lastQueueEntries.indices) {
            lastQueueEntries[lastCurrentIndex]
        } else {
            null
        }
        val payload = mapOf(
            "entries" to lastQueueEntries,
            "currentEntry" to current
        )
        mainHandler.post { playerQueueSink?.success(payload) }
    }

    private fun emitError(code: String, message: String) {
        val payload = mapOf("code" to code, "message" to message)
        mainHandler.post { errorSink?.success(payload) }
    }

    private inner class PlayerListenerHandler : InvocationHandler {
        override fun invoke(proxy: Any?, method: Method?, args: Array<out Any>?): Any? {
            when (method?.name) {
                "onPlaybackStateChanged", "onPlaybackStateUpdated" -> emitState()
                "onItemEnded", "onCurrentItemChanged", "onPlaybackQueueChanged" -> {
                    val controller = mediaPlayerController
                    if (controller != null) {
                        try {
                            val idx = controller.javaClass.getMethod("getPlaybackQueueIndex")
                                .invoke(controller) as? Int
                            if (idx != null && idx >= 0) {
                                lastCurrentIndex = idx
                            }
                        } catch (_: Exception) {
                        }
                    }
                    emitQueue()
                }
                "onPlaybackError" -> {
                    val err = args?.getOrNull(1)
                    emitError(ERR_PLAYER, err?.toString() ?: "Apple Music playback error")
                }
            }
            return null
        }
    }
}
