package com.cashewteam.goxrealm

import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.DisplayMetrics
import android.util.Log
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Surface
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.webkit.UserAgentMetadata
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import go.Seq
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONObject
import questbridge.Questbridge

class QuestBridge(godot: Godot) : GodotPlugin(godot) {
    private var running = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private var browserHost: WebViewSurfaceHost? = null

    init {
        activeInstance = this
    }

    override fun getPluginName() = "QuestBridge"

    override fun getPluginSignals(): MutableSet<SignalInfo> = mutableSetOf(
        SignalInfo("browser_event", String::class.java)
    )

    @UsedByGodot
    @Suppress("DEPRECATION")
    fun getEyePanelSize(): IntArray {
        // The Android surface can be a mirror. Use the physical stereo mode.
        val mode = activity?.windowManager?.defaultDisplay?.mode ?: return intArrayOf()
        return intArrayOf(mode.physicalWidth / 2, mode.physicalHeight)
    }

    @UsedByGodot
    @Synchronized
    fun startBridge(dataDir: String, initialName: String): String {
        return try {
            Seq.setContext(requireNotNull(activity).applicationContext)
            val key = Base64.getDecoder().decode(SERVER_LIST_KEY)
            val data = Base64.getDecoder().decode(SERVER_LIST_DATA)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, data, 0, 12))
            val servers = cipher.doFinal(data, 12, data.size - 12).decodeToString()
            val handshake = Questbridge.startWithProfile(dataDir, servers, initialName)
            running = true
            handshake
        } catch (error: Exception) {
            JSONObject().put("error", error.toString()).toString()
        } catch (error: LinkageError) {
            JSONObject().put("error", error.toString()).toString()
        }
    }

    @UsedByGodot
    @Synchronized
    fun stopBridge() {
        if (running) {
            Questbridge.stop()
            running = false
        }
    }

    // --- Shared Spatial Browser (Android WebView on OpenXR Surface) ---
    // Note: GodotPlugin (@UsedByGodot) cannot marshal java.lang.Object / android.view.Surface
    // directly from GDScript JavaObject. GDScript calls QuestBridge.attachBrowserSurface(...)
    // via JavaClassWrapper, which unwraps JavaObject to native android.view.Surface.

    internal fun createBrowserHost(surface: Surface, width: Int, height: Int): Boolean {
        val act = activity
        if (act == null) {
            Log.e(TAG, "createBrowserHost: activity is null")
            return false
        }
        if (!surface.isValid) {
            Log.e(TAG, "createBrowserHost: surface is not valid")
            return false
        }
        val safeW = width.coerceIn(256, 2560)
        val safeH = height.coerceIn(256, 1440)
        Log.i(TAG, "createBrowserHost: scheduling WebViewSurfaceHost ${safeW}x${safeH} surface=$surface")
        mainHandler.post {
            try {
                browserHost?.destroy()
                browserHost = null
                val host = WebViewSurfaceHost(act, surface, safeW, safeH) { payload ->
                    emitSignal("browser_event", payload)
                }
                browserHost = host
                if (!host.isReady()) {
                    val err = host.initError ?: "VirtualDisplay or Presentation failed"
                    Log.e(TAG, "WebViewSurfaceHost not ready: $err")
                    emitSignal(
                        "browser_event",
                        JSONObject().put("type", "surface_error").put("message", err).toString()
                    )
                } else {
                    Log.i(TAG, "WebViewSurfaceHost ready (${safeW}x${safeH})")
                }
            } catch (t: Throwable) {
                Log.e(TAG, "createBrowserHost failed on UI thread", t)
                browserHost = null
                emitSignal(
                    "browser_event",
                    JSONObject()
                        .put("type", "surface_error")
                        .put("message", t.message ?: t.javaClass.simpleName)
                        .toString()
                )
            }
        }
        return true
    }

    @UsedByGodot
    fun browserLoadUrl(url: String) {
        val sanitized = url.trim()
        if (!isAllowedHttpUrl(sanitized)) return
        mainHandler.post {
            browserHost?.loadUrl(sanitized)
        }
    }

    @UsedByGodot
    fun browserGoBack() {
        mainHandler.post { browserHost?.goBack() }
    }

    @UsedByGodot
    fun browserGoForward() {
        mainHandler.post { browserHost?.goForward() }
    }

    @UsedByGodot
    fun browserReload() {
        mainHandler.post { browserHost?.reload() }
    }

    @UsedByGodot
    fun browserEvalJs(script: String) {
        if (script.isEmpty()) return
        mainHandler.post { browserHost?.evalJs(script) }
    }

    @UsedByGodot
    fun browserInjectPointer(kind: Int, x: Float, y: Float, button: Int, wheelY: Float) {
        mainHandler.post {
            browserHost?.injectPointer(kind, x, y, button, wheelY)
        }
    }

    @UsedByGodot
    fun browserFlingScroll(velocityY: Float) {
        mainHandler.post { browserHost?.flingScroll(velocityY) }
    }

    @UsedByGodot
    fun browserInjectKey(keycode: Int, unicode: Int, pressed: Boolean) {
        mainHandler.post {
            browserHost?.injectKey(keycode, unicode, pressed)
        }
    }

    @UsedByGodot
    fun browserDestroy() {
        mainHandler.post {
            browserHost?.destroy()
            browserHost = null
        }
    }

    override fun onGodotTerminating() {
        browserDestroy()
        stopBridge()
        if (activeInstance === this) {
            activeInstance = null
        }
        super.onGodotTerminating()
    }

    companion object {
        private const val TAG = "QuestBridge"

        @Volatile
        private var activeInstance: QuestBridge? = null

        @JvmStatic
        fun attachBrowserSurface(surface: Surface?, width: Int, height: Int): Boolean {
            val inst = activeInstance
            if (inst == null) {
                Log.e(TAG, "attachBrowserSurface: QuestBridge instance not initialized")
                return false
            }
            if (surface == null) {
                Log.e(TAG, "attachBrowserSurface: surface is null")
                return false
            }
            return inst.createBrowserHost(surface, width, height)
        }
        private const val DESKTOP_USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36"

        private val DESKTOP_CLIENT_HINT_HEADERS: Map<String, String> = mapOf(
            "Sec-CH-UA" to "\"Chromium\";v=\"138\", \"Google Chrome\";v=\"138\", \"Not)A;Brand\";v=\"99\"",
            "Sec-CH-UA-Mobile" to "?0",
            "Sec-CH-UA-Platform" to "\"Windows\""
        )

        private const val WINDOWS_DESKTOP_SPOOF_JS =
            "(function(){" +
                "try{if(/Android|Mobile/i.test(navigator.userAgent||'')){Object.defineProperty(Navigator.prototype,'userAgent',{get:function(){return '$DESKTOP_USER_AGENT';},configurable:true});}}catch(_){}" +
                "try{Object.defineProperty(Navigator.prototype,'platform',{get:function(){return 'Win32';},configurable:true});}catch(_){}" +
                "try{Object.defineProperty(Navigator.prototype,'maxTouchPoints',{get:function(){return 0;},configurable:true});}catch(_){}" +
                "try{" +
                    "var b=[{brand:'Chromium',version:'138'},{brand:'Google Chrome',version:'138'},{brand:'Not)A;Brand',version:'99'}];" +
                    "var d={brands:b,mobile:false,platform:'Windows'," +
                        "getHighEntropyValues:function(){return Promise.resolve({brands:b,mobile:false,platform:'Windows',platformVersion:'15.0.0',architecture:'x86',bitness:'64',model:'',uaFullVersion:'138.0.0.0',fullVersionList:b});}," +
                        "toJSON:function(){return {brands:b,mobile:false,platform:'Windows'};}};" +
                    "Object.defineProperty(Navigator.prototype,'userAgentData',{get:function(){return d;},configurable:true});" +
                "}catch(_){}" +
            "})();"

        private const val POINTER_MOVE = 0
        private const val POINTER_DOWN = 1
        private const val POINTER_UP = 2
        private const val POINTER_WHEEL = 3
        private const val POINTER_CANCEL = 4

        // Godot Key enum constants for common control keys
        private const val GODOT_KEY_BACKSPACE = 4194308
        private const val GODOT_KEY_TAB = 4194306
        private const val GODOT_KEY_ENTER = 4194309
        private const val GODOT_KEY_KP_ENTER = 4194310
        private const val GODOT_KEY_ESCAPE = 4194305
        private const val GODOT_KEY_LEFT = 4194319
        private const val GODOT_KEY_UP = 4194320
        private const val GODOT_KEY_RIGHT = 4194321
        private const val GODOT_KEY_DOWN = 4194322
        private const val GODOT_KEY_SPACE = 32

        internal fun isAllowedHttpUrl(raw: String): Boolean {
            val low = raw.trim().lowercase()
            return low.startsWith("http://") || low.startsWith("https://")
        }

        internal fun rewriteMobileBilibiliUrl(raw: String): String {
            return try {
                val uri = Uri.parse(raw)
                val host = uri.host?.lowercase() ?: return raw
                if (host == "m.bilibili.com") {
                    uri.buildUpon().authority("www.bilibili.com").build().toString()
                } else {
                    raw
                }
            } catch (_: Exception) {
                raw
            }
        }
    }

    private inner class WebViewSurfaceHost(
        private val act: Activity,
        surface: Surface,
        private val width: Int,
        private val height: Int,
        private val onEvent: (String) -> Unit
    ) {
        private var virtualDisplay: VirtualDisplay? = null
        private var presentation: Presentation? = null
        private var webView: WebView? = null
        private var destroyed = false
        private var pointerDown = false
        private var pointerDownTime = 0L
        private var lastReportedUrl = ""
        private var lastRewriteTarget = ""
        private var lastRewriteAtMs = 0L
        private var nativeUaMetadataApplied = false
        var initError: String? = null
            private set

        fun isReady(): Boolean = !destroyed && webView != null && presentation != null && virtualDisplay != null

        private fun resolveSafeMobileRewrite(target: String, isRedirect: Boolean): String? {
            if (isRedirect) return null
            val desktopUrl = rewriteMobileBilibiliUrl(target)
            if (desktopUrl == target) return null
            val now = SystemClock.elapsedRealtime()
            if (desktopUrl == lastRewriteTarget && (now - lastRewriteAtMs) < 15_000L) {
                return null
            }
            lastRewriteTarget = desktopUrl
            lastRewriteAtMs = now
            return desktopUrl
        }

        init {
            try {
                val dm = act.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
                val displayFlags = DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION or
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY
                virtualDisplay = dm.createVirtualDisplay(
                    "GoXRealmBrowser",
                    width,
                    height,
                    DisplayMetrics.DENSITY_MEDIUM,
                    surface,
                    displayFlags
                )
                val display = virtualDisplay?.display
                if (display == null) {
                    initError = "createVirtualDisplay returned null display"
                    Log.e(TAG, initError!!)
                } else {
                    Log.i(TAG, "VirtualDisplay created id=${display.displayId} ${width}x${height} flags=$displayFlags")
                    val pres = object : Presentation(act, display) {
                        override fun onCreate(savedInstanceState: Bundle?) {
                            super.onCreate(savedInstanceState)
                            window?.apply {
                                addFlags(
                                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                                        WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED
                                )
                                setBackgroundDrawable(ColorDrawable(Color.rgb(13, 15, 20)))
                                setLayout(width, height)
                            }
                        }
                    }
                    val container = FrameLayout(pres.context).apply {
                        setBackgroundColor(Color.rgb(13, 15, 20))
                        layoutParams = ViewGroup.LayoutParams(width, height)
                    }
                    val wv = WebView(pres.context).apply {
                        layoutParams = FrameLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            ViewGroup.LayoutParams.MATCH_PARENT
                        )
                        setBackgroundColor(Color.rgb(13, 15, 20))
                        isFocusable = true
                        isFocusableInTouchMode = true

                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        settings.mediaPlaybackRequiresUserGesture = false
                        settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                        settings.useWideViewPort = true
                        settings.loadWithOverviewMode = true
                        settings.setSupportMultipleWindows(false)
                        settings.userAgentString = DESKTOP_USER_AGENT

                        configureDesktopWebKitFeatures(this)

                        addJavascriptInterface(JsBridge(), "GoXBrowserBridge")

                        webViewClient = object : WebViewClient() {
                            override fun shouldOverrideUrlLoading(
                                view: WebView?,
                                request: WebResourceRequest?
                            ): Boolean {
                                val target = request?.url?.toString() ?: return true
                                if (!isAllowedHttpUrl(target)) return true
                                if (request.isForMainFrame) {
                                    val desktopUrl = resolveSafeMobileRewrite(target, request.isRedirect)
                                    if (desktopUrl != null) {
                                        loadWithDesktopHeaders(view, desktopUrl)
                                        return true
                                    }
                                }
                                return false
                            }

                            @Suppress("DEPRECATION")
                            override fun shouldOverrideUrlLoading(view: WebView?, url: String?): Boolean {
                                val target = url ?: return true
                                if (!isAllowedHttpUrl(target)) return true
                                val desktopUrl = resolveSafeMobileRewrite(target, false)
                                if (desktopUrl != null) {
                                    loadWithDesktopHeaders(view, desktopUrl)
                                    return true
                                }
                                return false
                            }

                            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                                super.onPageStarted(view, url, favicon)
                                Log.i(TAG, "onPageStarted: $url")
                                view?.evaluateJavascript(WINDOWS_DESKTOP_SPOOF_JS, null)
                                val u = url ?: ""
                                if (u.isNotEmpty() && u != lastReportedUrl) {
                                    lastReportedUrl = u
                                    emitJson(JSONObject().put("type", "url_changed").put("url", u))
                                }
                                emitNavState(view, true)
                            }

                            override fun onPageCommitVisible(view: WebView?, url: String?) {
                                super.onPageCommitVisible(view, url)
                                // Showing the Presentation alone only displays the empty WebView background.
                                emitJson(JSONObject().put("type", "surface_ready"))
                            }

                            override fun onPageFinished(view: WebView?, url: String?) {
                                super.onPageFinished(view, url)
                                Log.i(TAG, "onPageFinished: $url")
                                view?.evaluateJavascript(WINDOWS_DESKTOP_SPOOF_JS, null)
                                val u = url ?: view?.url ?: ""
                                if (u.isNotEmpty()) {
                                    lastReportedUrl = u
                                }
                                emitPageFinished(view, u)
                            }

                            override fun onReceivedError(
                                view: WebView?,
                                request: WebResourceRequest?,
                                error: WebResourceError?
                            ) {
                                super.onReceivedError(view, request, error)
                                if (request?.isForMainFrame == true) {
                                    Log.w(TAG, "onReceivedError mainFrame url=${request.url} code=${error?.errorCode} desc=${error?.description}")
                                    emitJson(
                                        JSONObject()
                                            .put("type", "surface_error")
                                            .put("message", error?.description?.toString() ?: "网页加载失败，请刷新重试")
                                    )
                                }
                            }

                            override fun onRenderProcessGone(
                                view: WebView?,
                                detail: RenderProcessGoneDetail?
                            ): Boolean {
                                Log.e(TAG, "WebView render process gone crashed=${detail?.didCrash()}")
                                emitJson(
                                    JSONObject()
                                        .put("type", "surface_error")
                                        .put("message", "WebView 渲染进程意外退出")
                                )
                                return true
                            }

                            override fun doUpdateVisitedHistory(view: WebView?, url: String?, isReload: Boolean) {
                                super.doUpdateVisitedHistory(view, url, isReload)
                                view?.evaluateJavascript(WINDOWS_DESKTOP_SPOOF_JS, null)
                                val u = url ?: ""
                                if (u.isNotEmpty() && isAllowedHttpUrl(u) && u != lastReportedUrl) {
                                    lastReportedUrl = u
                                    emitPageFinished(view, u)
                                }
                            }
                        }

                        webChromeClient = object : WebChromeClient() {
                            override fun onReceivedTitle(view: WebView?, title: String?) {
                                super.onReceivedTitle(view, title)
                                if (!title.isNullOrEmpty()) {
                                    emitJson(JSONObject().put("type", "title_changed").put("title", title))
                                }
                            }
                        }
                    }
                    container.addView(wv)
                    pres.setContentView(container)
                    pres.show()
                    wv.onResume()
                    wv.resumeTimers()
                    presentation = pres
                    webView = wv
                    Log.i(TAG, "Presentation shown with WebView (${width}x${height})")
                }
            } catch (t: Throwable) {
                initError = t.message ?: t.javaClass.simpleName
                Log.e(TAG, "WebViewSurfaceHost init failed", t)
                destroy()
            }
        }

        private inner class JsBridge {
            @JavascriptInterface
            fun postMessage(json: String?) {
                if (!destroyed && !json.isNullOrEmpty()) {
                    onEvent(json)
                }
            }
        }

        private fun emitJson(obj: JSONObject) {
            if (!destroyed) {
                onEvent(obj.toString())
            }
        }

        private fun emitNavState(view: WebView?, loading: Boolean) {
            emitJson(
                JSONObject()
                    .put("type", "nav_state")
                    .put("canBack", view?.canGoBack() ?: false)
                    .put("canForward", view?.canGoForward() ?: false)
                    .put("loading", loading)
            )
        }

        private fun emitPageFinished(view: WebView?, url: String) {
            emitJson(
                JSONObject()
                    .put("type", "page_finished")
                    .put("url", url)
                    .put("title", view?.title ?: "")
                    .put("canBack", view?.canGoBack() ?: false)
                    .put("canForward", view?.canGoForward() ?: false)
            )
        }

        private fun configureDesktopWebKitFeatures(wv: WebView) {
            try {
                if (WebViewFeature.isFeatureSupported(WebViewFeature.USER_AGENT_METADATA)) {
                    val brands = listOf(
                        UserAgentMetadata.BrandVersion.Builder()
                            .setBrand("Chromium")
                            .setMajorVersion("138")
                            .setFullVersion("138.0.0.0")
                            .build(),
                        UserAgentMetadata.BrandVersion.Builder()
                            .setBrand("Google Chrome")
                            .setMajorVersion("138")
                            .setFullVersion("138.0.0.0")
                            .build(),
                        UserAgentMetadata.BrandVersion.Builder()
                            .setBrand("Not)A;Brand")
                            .setMajorVersion("99")
                            .setFullVersion("99.0.0.0")
                            .build()
                    )
                    val metadata = UserAgentMetadata.Builder()
                        .setBrandVersionList(brands)
                        .setFullVersion("138.0.0.0")
                        .setPlatform("Windows")
                        .setPlatformVersion("15.0.0")
                        .setArchitecture("x86")
                        .setBitness(64)
                        .setMobile(false)
                        .setModel("")
                        .setWow64(false)
                        .build()
                    WebSettingsCompat.setUserAgentMetadata(wv.settings, metadata)
                    nativeUaMetadataApplied = true
                }
            } catch (_: Exception) {
            }
            try {
                if (WebViewFeature.isFeatureSupported(WebViewFeature.REQUESTED_WITH_HEADER_ALLOW_LIST)) {
                    WebSettingsCompat.setRequestedWithHeaderOriginAllowList(wv.settings, emptySet())
                }
            } catch (_: Exception) {
            }
            try {
                if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
                    WebViewCompat.addDocumentStartJavaScript(wv, WINDOWS_DESKTOP_SPOOF_JS, setOf("*"))
                }
            } catch (_: Exception) {
            }
        }

        private fun loadWithDesktopHeaders(wv: WebView?, url: String) {
            if (wv == null) return
            if (nativeUaMetadataApplied) {
                wv.loadUrl(url)
            } else {
                wv.loadUrl(url, DESKTOP_CLIENT_HINT_HEADERS)
            }
        }

        fun loadUrl(url: String) {
            if (destroyed) return
            val desktopUrl = rewriteMobileBilibiliUrl(url)
            val uri = Uri.parse(desktopUrl)
            val scheme = uri.scheme?.lowercase() ?: ""
            if (scheme != "http" && scheme != "https") return
            Log.i(TAG, "loadUrl: $desktopUrl (wv=${webView != null})")
            loadWithDesktopHeaders(webView, desktopUrl)
        }

        fun goBack() {
            if (!destroyed && webView?.canGoBack() == true) {
                webView?.goBack()
            }
        }

        fun goForward() {
            if (!destroyed && webView?.canGoForward() == true) {
                webView?.goForward()
            }
        }

        fun reload() {
            if (!destroyed) {
                webView?.reload()
            }
        }

        fun evalJs(script: String) {
            if (!destroyed) {
                webView?.evaluateJavascript(script, null)
            }
        }

        fun injectPointer(kind: Int, rawX: Float, rawY: Float, button: Int, wheelY: Float) {
            val wv = webView ?: return
            if (destroyed) return
            val x = rawX.coerceIn(0f, width.toFloat())
            val y = rawY.coerceIn(0f, height.toFloat())
            val now = SystemClock.uptimeMillis()

            when (kind) {
                POINTER_DOWN -> {
                    // A programmatic WebView fling can outlive ACTION_DOWN on Quest.
                    wv.flingScroll(0, 0)
                    pointerDown = true
                    pointerDownTime = now
                    val ev = MotionEvent.obtain(pointerDownTime, now, MotionEvent.ACTION_DOWN, x, y, 0)
                    ev.source = InputDevice.SOURCE_TOUCHSCREEN
                    wv.dispatchTouchEvent(ev)
                    ev.recycle()
                }
                POINTER_MOVE -> {
                    if (pointerDown) {
                        val ev = MotionEvent.obtain(pointerDownTime, now, MotionEvent.ACTION_MOVE, x, y, 0)
                        ev.source = InputDevice.SOURCE_TOUCHSCREEN
                        wv.dispatchTouchEvent(ev)
                        ev.recycle()
                    } else {
                        val props = arrayOf(MotionEvent.PointerProperties().apply {
                            id = 0
                            toolType = MotionEvent.TOOL_TYPE_MOUSE
                        })
                        val coords = arrayOf(MotionEvent.PointerCoords().apply {
                            this.x = x
                            this.y = y
                        })
                        val ev = MotionEvent.obtain(
                            now, now, MotionEvent.ACTION_HOVER_MOVE,
                            1, props, coords, 0, 0, 1f, 1f, 0, 0,
                            InputDevice.SOURCE_MOUSE, 0
                        )
                        wv.dispatchGenericMotionEvent(ev)
                        ev.recycle()
                    }
                }
                POINTER_UP, POINTER_CANCEL -> {
                    if (!pointerDown) return
                    pointerDown = false
                    // Pinch scrolls supply their own filtered release speed after ACTION_CANCEL.
                    val action = if (kind == POINTER_CANCEL) MotionEvent.ACTION_CANCEL else MotionEvent.ACTION_UP
                    val ev = MotionEvent.obtain(pointerDownTime, now, action, x, y, 0)
                    ev.source = InputDevice.SOURCE_TOUCHSCREEN
                    wv.dispatchTouchEvent(ev)
                    ev.recycle()
                }
                POINTER_WHEEL -> {
                    val props = arrayOf(MotionEvent.PointerProperties().apply {
                        id = 0
                        toolType = MotionEvent.TOOL_TYPE_MOUSE
                    })
                    val coords = arrayOf(MotionEvent.PointerCoords().apply {
                        this.x = x
                        this.y = y
                        setAxisValue(MotionEvent.AXIS_VSCROLL, wheelY)
                    })
                    val ev = MotionEvent.obtain(
                        now, now, MotionEvent.ACTION_SCROLL,
                        1, props, coords, 0, 0, 1f, 1f, 0, 0,
                        InputDevice.SOURCE_MOUSE, 0
                    )
                    wv.dispatchGenericMotionEvent(ev)
                    ev.recycle()
                }
            }
        }

        fun flingScroll(velocityY: Float) {
            if (destroyed || pointerDown) return
            // Keep fast flicks under one screen of travel at Quest's 720p resolution.
            val maxSpeed = height * 2.5f
            webView?.flingScroll(0, velocityY.coerceIn(-maxSpeed, maxSpeed).toInt())
        }

        fun injectKey(keycode: Int, unicode: Int, pressed: Boolean) {
            val wv = webView ?: return
            if (destroyed) return
            val action = if (pressed) KeyEvent.ACTION_DOWN else KeyEvent.ACTION_UP
            val androidCode = when (keycode) {
                GODOT_KEY_BACKSPACE -> KeyEvent.KEYCODE_DEL
                GODOT_KEY_TAB -> KeyEvent.KEYCODE_TAB
                GODOT_KEY_ENTER, GODOT_KEY_KP_ENTER -> KeyEvent.KEYCODE_ENTER
                GODOT_KEY_ESCAPE -> KeyEvent.KEYCODE_ESCAPE
                GODOT_KEY_LEFT -> KeyEvent.KEYCODE_DPAD_LEFT
                GODOT_KEY_UP -> KeyEvent.KEYCODE_DPAD_UP
                GODOT_KEY_RIGHT -> KeyEvent.KEYCODE_DPAD_RIGHT
                GODOT_KEY_DOWN -> KeyEvent.KEYCODE_DPAD_DOWN
                GODOT_KEY_SPACE -> KeyEvent.KEYCODE_SPACE
                else -> KeyEvent.KEYCODE_UNKNOWN
            }
            if (androidCode != KeyEvent.KEYCODE_UNKNOWN) {
                wv.dispatchKeyEvent(KeyEvent(action, androidCode))
            } else if (pressed && unicode >= 32) {
                val ch = unicode.toChar().toString()
                val ev = KeyEvent(SystemClock.uptimeMillis(), ch, 0, 0)
                wv.dispatchKeyEvent(ev)
            }
        }

        fun destroy() {
            if (destroyed) return
            destroyed = true
            try {
                webView?.onPause()
                webView?.stopLoading()
                webView?.removeJavascriptInterface("GoXBrowserBridge")
                webView?.loadUrl("about:blank")
                webView?.destroy()
            } catch (_: Exception) {
            }
            webView = null
            try {
                presentation?.dismiss()
            } catch (_: Exception) {
            }
            presentation = null
            try {
                virtualDisplay?.release()
            } catch (_: Exception) {
            }
            virtualDisplay = null
        }
    }
}
