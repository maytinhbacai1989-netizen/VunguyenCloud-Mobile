package vn.vustudio.vunguyencloud

import android.Manifest
import android.annotation.SuppressLint
import android.app.DownloadManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

class MainActivity : AppCompatActivity() {

    private lateinit var webView: WebView
    private var filePathCallback: ValueCallback<Array<Uri>>? = null

    private val filePickerLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val uris = mutableListOf<Uri>()
        if (result.resultCode == RESULT_OK) {
            val data = result.data
            if (data?.clipData != null) {
                for (i in 0 until data.clipData!!.itemCount) {
                    uris.add(data.clipData!!.getItemAt(i).uri)
                }
            } else if (data?.data != null) {
                uris.add(data.data!!)
            }
        }
        filePathCallback?.onReceiveValue(if (uris.isEmpty()) null else uris.toTypedArray())
        filePathCallback = null
    }

    private val notifPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) {}

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }

        webView = WebView(this)
        setContentView(webView)

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            allowFileAccess = true
            mediaPlaybackRequiresUserGesture = false
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            userAgentString = "$userAgentString VunguyenCloudAndroid/4.2"
        }

        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)

        webView.addJavascriptInterface(AndroidBridge(), "VunguyenAndroid")

        webView.webViewClient = object : WebViewClient() {}
        webView.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                webView: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>?,
                fileChooserParams: FileChooserParams?
            ): Boolean {
                this@MainActivity.filePathCallback?.onReceiveValue(null)
                this@MainActivity.filePathCallback = filePathCallback
                val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
                filePickerLauncher.launch(Intent.createChooser(intent, "Chọn tệp tải lên VunguyenCloud"))
                return true
            }
        }

        webView.setDownloadListener { url, _, contentDisposition, mimetype, _ ->
            try {
                val req = DownloadManager.Request(Uri.parse(url)).apply {
                    setMimeType(mimetype)
                    val fname = URLUtil.guessFileName(url, contentDisposition, mimetype)
                    setTitle(fname)
                    setDescription("Đang tải từ VunguyenCloud")
                    setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                    setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, fname)
                }
                getSystemService(DownloadManager::class.java)?.enqueue(req)
                Toast.makeText(this, "⬇ Đang tải tệp vào thư mục Downloads...", Toast.LENGTH_SHORT).show()
            } catch (_: Exception) {}
        }

        AudioPlaybackService.onStateCallback = { playing, cur, dur ->
            runOnUiThread {
                webView.evaluateJavascript(
                    "window.__vunguyenNativeAudioState && window.__vunguyenNativeAudioState({playing:$playing,currentTime:$cur,duration:$dur});",
                    null
                )
            }
        }
        AudioPlaybackService.onCommandCallback = { cmd ->
            runOnUiThread {
                webView.evaluateJavascript(
                    "window.__vunguyenNativeCmd && window.__vunguyenNativeCmd('$cmd');",
                    null
                )
            }
        }

        // Auto-discover Gigabit LAN first, then fall back to fixed HTTPS domain
        thread {
            val target = if (probeLan("http://192.168.1.14:8080/api/health")) {
                "http://192.168.1.14:8080"
            } else {
                "https://nas.vustudio.ap.vn"
            }
            runOnUiThread { webView.loadUrl(target) }
        }
    }

    private fun probeLan(urlStr: String): Boolean {
        return try {
            val conn = URL(urlStr).openConnection() as HttpURLConnection
            conn.connectTimeout = 700
            conn.readTimeout = 700
            conn.requestMethod = "GET"
            val ok = conn.responseCode in 200..299
            conn.disconnect()
            ok
        } catch (_: Exception) {
            false
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (webView.canGoBack()) webView.goBack()
        else super.onBackPressed()
    }

    inner class AndroidBridge {
        @JavascriptInterface
        fun postMessage(jsonStr: String) {
            try {
                val obj = JSONObject(jsonStr)
                when (obj.optString("action")) {
                    "audio_play" -> {
                        val i = Intent(this@MainActivity, AudioPlaybackService::class.java).apply {
                            action = AudioPlaybackService.ACT_PLAY
                            putExtra("url", obj.optString("url"))
                            putExtra("title", obj.optString("title", "VunguyenCloud Music"))
                            putExtra("artist", obj.optString("artist", "VunguyenCloud"))
                            putExtra("seekSec", obj.optDouble("seekSec", 0.0))
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                    }
                    "audio_pause" -> startService(Intent(this@MainActivity, AudioPlaybackService::class.java).setAction(AudioPlaybackService.ACT_PAUSE))
                    "audio_resume" -> startService(Intent(this@MainActivity, AudioPlaybackService::class.java).setAction(AudioPlaybackService.ACT_RESUME))
                    "audio_seek" -> startService(Intent(this@MainActivity, AudioPlaybackService::class.java).setAction(AudioPlaybackService.ACT_SEEK).putExtra("sec", obj.optDouble("sec", 0.0)))
                    "audio_stop", "logout" -> startService(Intent(this@MainActivity, AudioPlaybackService::class.java).setAction(AudioPlaybackService.ACT_STOP))
                }
            } catch (_: Exception) {}
        }
    }
}
