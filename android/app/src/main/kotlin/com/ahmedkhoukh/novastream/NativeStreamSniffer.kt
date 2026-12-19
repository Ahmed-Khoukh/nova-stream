package com.ahmedkhoukh.novastream

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class NativeStreamSniffer(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "com.ahmedkhoukh.novastream/stream_sniffer")
    private val mainHandler = Handler(Looper.getMainLooper())
    private var webView: WebView? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startSniff" -> {
                val url = call.argument<String>("url")
                @Suppress("UNCHECKED_CAST")
                val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing target url", null)
                    return
                }
                startSniff(url, headers)
                result.success(null)
            }
            "stopSniff" -> {
                stopSniff()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun startSniff(targetUrl: String, headers: Map<String, String>) {
        stopSniff()
        val view = WebView(context).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
            settings.cacheMode = WebSettings.LOAD_NO_CACHE
            settings.userAgentString = CHROME_USER_AGENT
            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): android.webkit.WebResourceResponse? {
                    val uri = request?.url ?: return null
                    val urlStr = uri.toString()
                    if (!isCandidateUrl(urlStr, uri.path)) return null
                    val reqHeaders = request.requestHeaders?.let { HashMap(it) } ?: hashMapOf()
                    if (reqHeaders.keys.none { it.equals("Cookie", ignoreCase = true) }) {
                        val cookie = try {
                            CookieManager.getInstance().getCookie(urlStr)
                        } catch (_: Throwable) {
                            null
                        }
                        if (!cookie.isNullOrBlank()) {
                            reqHeaders["Cookie"] = cookie
                        }
                    }
                    mainHandler.post {
                        if (webView === view) {
                            channel.invokeMethod(
                                "onCandidate",
                                mapOf("url" to urlStr, "headers" to reqHeaders),
                            )
                        }
                    }
                    return null
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    if (request?.isForMainFrame == true) {
                        val host = request.url?.host?.lowercase(Locale.ROOT) ?: ""
                        if (ALLOWED_NAV_HOSTS.none { host == it || host.endsWith(".$it") }) {
                            return true
                        }
                    }
                    return false
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    view?.evaluateJavascript(AUTO_PLAY_JS, null)
                    if (view != null) {
                        mainHandler.postDelayed(
                            { if (webView === view) view.evaluateJavascript(AUTO_PLAY_JS, null) },
                            700L,
                        )
                    }
                }
            }
        }
        webView = view
        view.layout(0, 0, 1280, 720)
        view.onResume()
        view.loadUrl(targetUrl, headers)
    }

    private fun stopSniff() {
        val existing = webView ?: return
        webView = null
        try {
            existing.onPause()
            existing.stopLoading()
            existing.loadUrl("about:blank")
            existing.clearHistory()
            existing.clearCache(true)
            existing.destroy()
        } catch (_: Throwable) {
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        mainHandler.post { stopSniff() }
    }

    private fun isCandidateUrl(rawUrl: String, rawPath: String?): Boolean {
        val lower = rawUrl.lowercase(Locale.ROOT)
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) return false
        if (BLOCKED_HOSTS.any { lower.contains(it) }) return false
        val path = (rawPath ?: "").lowercase(Locale.ROOT)
        if (IGNORED_EXTENSIONS.any { path.endsWith(it) }) return false
        return STREAM_HINTS.any { lower.contains(it) }
    }

    companion object {
        private const val CHROME_USER_AGENT =
            "Mozilla/5.0 (Linux; Android 13; Android TV) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

        private const val AUTO_PLAY_JS =
            "(function(){var f=document.getElementById('welcome-play-form');if(f){var b=document.querySelector('.play-button')||document.getElementById('play')||document.querySelector('.form-button-click');if(b){try{b.click();}catch(e){}}}})();"

        private val BLOCKED_HOSTS = listOf(
            "doubleclick",
            "googlesyndication",
            "google-analytics",
            "adsco.re",
            "popads",
            "vastlyra",
            "clarity.ms",
            "histats",
            "adtrafficquality",
        )

        private val IGNORED_EXTENSIONS = listOf(
            ".js", ".css", ".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg",
            ".woff", ".woff2", ".ico", ".vtt", ".srt", ".ts", ".m4s", ".mp3",
        )

        private val STREAM_HINTS = listOf(
            "m3u8", ".mp4", ".mkv", "/master", "/playlist", "/manifest", "/hls/", "/proxy", "/stream",
        )

        private val ALLOWED_NAV_HOSTS = listOf(
            "multiembed.mov",
            "multiembed.stream",
            "streamingnow.mov",
            "vidlink.pro",
            "anyembed.xyz",
            "embed.su",
            "autoembed.cc",
            "superembed.stream",
            "2vcdn.skin",
        )
    }
}
