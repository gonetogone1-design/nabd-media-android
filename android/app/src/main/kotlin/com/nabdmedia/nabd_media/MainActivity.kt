package com.nabdmedia.nabd_media

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLException
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.URI
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.regex.Pattern

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.nabdmedia/engine"
        private const val EVENT_CHANNEL = "com.nabdmedia/events"
        private const val REQ_PICK_COOKIES = 4109
        private const val PUBLIC_SUBDIR = "NabdMedia"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newCachedThreadPool()
    private val cancelledTasks = ConcurrentHashMap<String, Boolean>()
    private val initLock = Any()

    @Volatile
    private var ytDlpReady = false

    @Volatile
    private var ffmpegReady = false

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private var pendingSharedUrl: String? = null
    private var pendingCookiesResult: MethodChannel.Result? = null

    private val stateFile: File
        get() = File(filesDir, "nabd_state.json")

    private val cookiesFile: File
        get() = File(filesDir, "cookies.txt")

    private val workRootDir: File
        get() = File(getExternalFilesDir(null) ?: filesDir, "nabd_work")

    private val legacyDownloadsDir: File
        get() = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            PUBLIC_SUBDIR,
        )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractSharedUrl(intent)
        // Warm up embedded yt-dlp + FFmpeg engines in the background on startup.
        ioExecutor.execute {
            runCatching { ensureInitialized() }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val url = extractSharedUrl(intent)
        if (!url.isNullOrBlank()) {
            emitEvent(mapOf("type" to "shared_url", "url" to url))
        }
    }

    private fun extractSharedUrl(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND) return null
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
        val matcher = Pattern.compile("https?://\\S+").matcher(text)
        if (matcher.find()) {
            val found = matcher.group(0)?.trim()?.trimEnd('.', ',', ';', ')', ']')
            if (!found.isNullOrBlank()) {
                pendingSharedUrl = found
                return found
            }
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getInitialSharedUrl" -> {
                val url = pendingSharedUrl
                pendingSharedUrl = null
                result.success(url)
            }

            "loadState" -> {
                ioExecutor.execute {
                    val content = try {
                        if (stateFile.exists()) stateFile.readText(Charsets.UTF_8) else "{}"
                    } catch (_: Exception) {
                        "{}"
                    }
                    replySuccess(result, content)
                }
            }

            "saveState" -> {
                val json = call.argument<String>("json") ?: "{}"
                ioExecutor.execute {
                    try {
                        val tmp = File(filesDir, "nabd_state.tmp")
                        tmp.writeText(json, Charsets.UTF_8)
                        tmp.renameTo(stateFile)
                        replySuccess(result, true)
                    } catch (e: Exception) {
                        replyError(result, "SAVE_FAILED", e.message ?: "تعذّر حفظ البيانات")
                    }
                }
            }

            "getStatus" -> {
                ioExecutor.execute {
                    try {
                        ensureInitialized()
                        val version = try {
                            YoutubeDL.getInstance().versionName(applicationContext)
                                ?: YoutubeDL.getInstance().version(applicationContext)
                                ?: "0.18.1"
                        } catch (_: Exception) {
                            "0.18.1"
                        }
                        val (fileCount, diskBytes) = calculateDownloadsStats()
                        replySuccess(
                            result,
                            mapOf(
                                "ytDlpReady" to ytDlpReady,
                                "ytDlpVersion" to version,
                                "ffmpegReady" to ffmpegReady,
                                "cookiesExists" to (cookiesFile.exists() && cookiesFile.length() > 0),
                                "downloadsPath" to "Downloads/$PUBLIC_SUBDIR",
                                "downloadsCount" to fileCount,
                                "downloadsSize" to diskBytes,
                            ),
                        )
                    } catch (e: Exception) {
                        replySuccess(
                            result,
                            mapOf(
                                "ytDlpReady" to false,
                                "ytDlpVersion" to "—",
                                "ffmpegReady" to false,
                                "cookiesExists" to (cookiesFile.exists() && cookiesFile.length() > 0),
                                "downloadsPath" to "Downloads/$PUBLIC_SUBDIR",
                                "downloadsCount" to 0,
                                "downloadsSize" to 0L,
                                "error" to (e.message ?: ""),
                            ),
                        )
                    }
                }
            }

            "updateYtDlp" -> {
                ioExecutor.execute {
                    try {
                        ensureInitialized()
                        val status = YoutubeDL.getInstance()
                            .updateYoutubeDL(applicationContext, YoutubeDL.UpdateChannel.STABLE)
                        val version = YoutubeDL.getInstance().versionName(applicationContext)
                            ?: YoutubeDL.getInstance().version(applicationContext)
                            ?: "—"
                        val msg = when (status) {
                            YoutubeDL.UpdateStatus.DONE -> "تم تحديث yt-dlp إلى الإصدار $version بنجاح"
                            YoutubeDL.UpdateStatus.ALREADY_UP_TO_DATE -> "محرك yt-dlp محدّث بالفعل ($version)"
                            else -> "تم التحقق من التحديث ($version)"
                        }
                        replySuccess(result, mapOf("ok" to true, "message" to msg, "version" to version))
                    } catch (e: Exception) {
                        replySuccess(
                            result,
                            mapOf("ok" to false, "message" to "تعذّر التحديث: ${cleanError(e.message)}"),
                        )
                    }
                }
            }

            "analyzeUrl" -> {
                val url = call.argument<String>("url")?.trim() ?: ""
                val proxy = call.argument<String>("proxy")?.trim() ?: ""
                ioExecutor.execute {
                    try {
                        val validUrl = validateUrl(url)
                        ensureInitialized()
                        val infoJson = fetchInfoJson(validUrl, proxy)
                        replySuccess(result, infoJson)
                    } catch (e: Exception) {
                        replyError(result, "ANALYZE_ERROR", cleanError(e.message))
                    }
                }
            }

            "startDownload" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.error("BAD_ARGS", "بيانات التنزيل غير صالحة", null)
                    return
                }
                val taskId = (args["id"] as? String)?.takeIf { it.isNotBlank() }
                    ?: UUID.randomUUID().toString().replace("-", "").take(12)
                cancelledTasks[taskId] = false
                result.success(taskId)
                ioExecutor.execute {
                    executeDownload(taskId, args)
                }
            }

            "cancelDownload" -> {
                val taskId = call.argument<String>("id") ?: ""
                cancelledTasks[taskId] = true
                ioExecutor.execute {
                    try {
                        YoutubeDL.getInstance().destroyProcessById(taskId)
                    } catch (_: Exception) {
                    }
                }
                result.success(true)
            }

            "openFile" -> {
                val uriStr = call.argument<String>("uri") ?: ""
                val mime = call.argument<String>("mime") ?: "*/*"
                try {
                    openMediaUri(uriStr, mime)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_ERROR", "تعذّر فتح الملف: ${e.message}", null)
                }
            }

            "shareFile" -> {
                val uriStr = call.argument<String>("uri") ?: ""
                val mime = call.argument<String>("mime") ?: "*/*"
                try {
                    shareMediaUri(uriStr, mime)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SHARE_ERROR", "تعذّرت مشاركة الملف: ${e.message}", null)
                }
            }

            "deleteFile" -> {
                val uriStr = call.argument<String>("uri") ?: ""
                ioExecutor.execute {
                    val deleted = deleteMediaUri(uriStr)
                    replySuccess(result, deleted)
                }
            }

            "pickCookiesFile" -> {
                if (pendingCookiesResult != null) {
                    result.error("BUSY", "منتقي الملفات مفتوح بالفعل", null)
                    return
                }
                pendingCookiesResult = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("text/plain", "text/*", "application/octet-stream"))
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_PICK_COOKIES)
                } catch (e: Exception) {
                    pendingCookiesResult = null
                    result.error("PICK_ERROR", e.message, null)
                }
            }

            "deleteCookiesFile" -> {
                if (cookiesFile.exists()) cookiesFile.delete()
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_COOKIES) {
            val res = pendingCookiesResult
            pendingCookiesResult = null
            if (res == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                res.success(false)
                return
            }
            val uri = data.data!!
            ioExecutor.execute {
                try {
                    contentResolver.openInputStream(uri)?.use { input ->
                        val bytes = input.readBytes()
                        if (bytes.size > 2 * 1024 * 1024) {
                            replyError(res, "TOO_LARGE", "حجم الملف أكبر من 2 ميجابايت")
                            return@execute
                        }
                        if (bytes.isEmpty()) {
                            replyError(res, "EMPTY", "الملف فارغ")
                            return@execute
                        }
                        cookiesFile.writeBytes(bytes)
                        replySuccess(res, true)
                    } ?: replyError(res, "READ_FAIL", "تعذّرت قراءة الملف")
                } catch (e: Exception) {
                    replyError(res, "READ_FAIL", e.message ?: "تعذّرت قراءة الملف")
                }
            }
        }
    }

    private fun ensureInitialized() {
        if (ytDlpReady) return
        synchronized(initLock) {
            if (!ytDlpReady) {
                YoutubeDL.getInstance().init(applicationContext)
                ytDlpReady = true
            }
            if (!ffmpegReady) {
                try {
                    FFmpeg.getInstance().init(applicationContext)
                    ffmpegReady = true
                } catch (_: YoutubeDLException) {
                    ffmpegReady = false
                } catch (_: Exception) {
                    ffmpegReady = false
                }
            }
        }
    }

    private fun validateUrl(raw: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("يرجى إدخال رابط صحيح")
        val uri = URI(trimmed)
        val scheme = uri.scheme?.lowercase() ?: ""
        if (scheme != "http" && scheme != "https" || uri.host.isNullOrBlank()) {
            throw IllegalArgumentException("الرابط غير صالح. يجب أن يبدأ بـ http:// أو https://")
        }
        return trimmed
    }

    private fun applyCommonOptions(request: YoutubeDLRequest, proxy: String) {
        request.addOption("--no-warnings")
        request.addOption("--socket-timeout", "25")
        request.addOption("--retries", "3")
        request.addOption("--fragment-retries", "3")
        if (cookiesFile.exists() && cookiesFile.length() > 0) {
            request.addOption("--cookies", cookiesFile.absolutePath)
        }
        if (proxy.isNotBlank()) {
            request.addOption("--proxy", proxy)
        }
    }

    private fun fetchInfoJson(url: String, proxy: String): String {
        val request = YoutubeDLRequest(url)
        applyCommonOptions(request, proxy)
        request.addOption("--dump-single-json")
        request.addOption("--flat-playlist")
        request.addOption("--playlist-end", "25")
        request.addOption("--no-check-certificates")

        val response = YoutubeDL.getInstance().execute(request)
        val out = response.out?.trim() ?: ""
        if (out.isEmpty()) {
            throw IllegalStateException("لم يتم العثور على وسائط في هذا الرابط")
        }
        val json = JSONObject(out)
        val isPlaylist = json.optString("_type") == "playlist" && json.has("entries")

        val normalized = JSONObject()
        normalized.put("url", url)
        normalized.put("platform", detectPlatformName(url))
        normalized.put("isPlaylist", isPlaylist)
        normalized.put("title", json.optString("title").ifBlank { if (isPlaylist) "قائمة تشغيل" else "بدون عنوان" })
        normalized.put(
            "uploader",
            json.optString("uploader")
                .ifBlank { json.optString("channel") }
                .ifBlank { json.optString("creator") }
                .ifBlank { detectPlatformName(url) },
        )
        normalized.put("thumbnail", pickThumbnail(json))
        val durationSec = json.optInt("duration", 0)
        normalized.put("duration", durationSec)
        normalized.put("viewCount", json.optLong("view_count", 0L))
        normalized.put("hasFfmpeg", ffmpegReady)

        if (isPlaylist) {
            val rawEntries = json.optJSONArray("entries") ?: JSONArray()
            val entries = JSONArray()
            for (i in 0 until minOf(rawEntries.length(), 25)) {
                val e = rawEntries.optJSONObject(i) ?: continue
                entries.put(
                    JSONObject().apply {
                        put("title", e.optString("title").ifBlank { "مقطع #${i + 1}" })
                        put("duration", e.optInt("duration", 0))
                    },
                )
            }
            normalized.put("playlistCount", json.optInt("playlist_count", rawEntries.length()))
            normalized.put("entries", entries)
            if (normalized.optString("thumbnail").isBlank() && rawEntries.length() > 0) {
                rawEntries.optJSONObject(0)?.let {
                    normalized.put("thumbnail", pickThumbnail(it))
                }
            }
            normalized.put("qualities", defaultQualitiesArray())
        } else {
            normalized.put("playlistCount", 1)
            normalized.put("entries", JSONArray())
            normalized.put("qualities", extractQualities(json))
        }

        return normalized.toString()
    }

    private fun defaultQualitiesArray(): JSONArray {
        val arr = JSONArray()
        for (h in listOf(2160, 1440, 1080, 720, 480, 360)) {
            val label = when (h) {
                2160 -> "4K"
                1440 -> "2K"
                else -> "${h}p"
            }
            arr.put(JSONObject().apply {
                put("height", h)
                put("label", label)
                put("filesize", 0L)
            })
        }
        return arr
    }

    private fun extractQualities(json: JSONObject): JSONArray {
        val formats = json.optJSONArray("formats") ?: return defaultQualitiesArray()
        var bestAudioSize = 0L
        val heightSizes = HashMap<Int, Long>()
        for (i in 0 until formats.length()) {
            val f = formats.optJSONObject(i) ?: continue
            val vcodec = f.optString("vcodec", "none")
            val acodec = f.optString("acodec", "none")
            val size = f.optLong("filesize", 0L).let {
                if (it > 0L) it else f.optLong("filesize_approx", 0L)
            }
            if (vcodec == "none" && acodec != "none" && size > bestAudioSize) {
                bestAudioSize = size
            }
            val height = f.optInt("height", 0)
            if (height >= 144 && vcodec != "none") {
                val est = if (size > 0L) size + (if (acodec == "none") bestAudioSize else 0L) else 0L
                val prev = heightSizes[height] ?: 0L
                if (est > prev || height !in heightSizes) {
                    heightSizes[height] = est
                }
            }
        }
        val tiers = listOf(2160, 1440, 1080, 720, 480, 360, 240)
        val out = JSONArray()
        val seen = HashSet<Int>()
        for (tier in tiers) {
            val match = heightSizes.keys.filter { kotlin.math.abs(it - tier) <= 80 || it == tier }
                .maxByOrNull { if (it == tier) 1_000_000 + it else it }
            if (match != null && seen.add(match)) {
                val label = when (tier) {
                    2160 -> "4K"
                    1440 -> "2K"
                    else -> "${tier}p"
                }
                out.put(JSONObject().apply {
                    put("height", tier)
                    put("label", label)
                    put("filesize", heightSizes[match] ?: 0L)
                })
            }
        }
        return if (out.length() > 0) out else defaultQualitiesArray()
    }

    private fun pickThumbnail(json: JSONObject): String {
        val direct = json.optString("thumbnail")
        if (direct.isNotBlank()) return direct
        val thumbs = json.optJSONArray("thumbnails") ?: return ""
        for (i in thumbs.length() - 1 downTo 0) {
            val u = thumbs.optJSONObject(i)?.optString("url") ?: ""
            if (u.isNotBlank()) return u
        }
        return ""
    }

    private fun executeDownload(taskId: String, args: Map<*, *>) {
        val url = (args["url"] as? String)?.trim() ?: ""
        val title = (args["title"] as? String)?.ifBlank { "بدون عنوان" } ?: "بدون عنوان"
        val uploader = (args["uploader"] as? String) ?: ""
        val thumbnail = (args["thumbnail"] as? String) ?: ""
        val platform = (args["platform"] as? String) ?: detectPlatformName(url)
        val duration = (args["duration"] as? Number)?.toInt() ?: 0
        val mode = (args["mode"] as? String) ?: "video"
        val quality = (args["quality"] as? String) ?: "1080"
        val container = ((args["container"] as? String) ?: if (mode == "audio") "mp3" else "mp4").lowercase()
        val audioBitrate = (args["audioBitrate"] as? String) ?: "320"
        val embedMetadata = (args["embedMetadata"] as? Boolean) ?: true
        val embedThumbnail = (args["embedThumbnail"] as? Boolean) ?: true
        val embedSubtitles = (args["embedSubtitles"] as? Boolean) ?: false
        val subtitleLangs = (args["subtitleLangs"] as? String)?.ifBlank { "ar,en" } ?: "ar,en"
        val isPlaylist = (args["isPlaylist"] as? Boolean) ?: false
        val proxy = (args["proxy"] as? String) ?: ""
        val filenameTemplate = (args["filenameTemplate"] as? String)
            ?.ifBlank { "%(title).100B [%(id)s].%(ext)s" }
            ?: "%(title).100B [%(id)s].%(ext)s"

        val taskDir = File(workRootDir, taskId)
        try {
            ensureInitialized()
            taskDir.mkdirs()

            emitTaskUpdate(taskId, "downloading", 0.5, -1, "جاري الاتصال بالمصدر...")

            val request = YoutubeDLRequest(url)
            applyCommonOptions(request, proxy)
            request.addOption("--no-check-certificates")
            request.addOption("-o", "${taskDir.absolutePath}/$filenameTemplate")
            if (!isPlaylist) {
                request.addOption("--no-playlist")
            }

            if (mode == "audio") {
                request.addOption("-f", "bestaudio/best")
                if (ffmpegReady) {
                    request.addOption("-x")
                    request.addOption("--audio-format", container)
                    request.addOption("--audio-quality", "${audioBitrate}K")
                }
            } else {
                val selector = buildVideoFormatSelector(quality, container, ffmpegReady)
                request.addOption("-f", selector)
                if (ffmpegReady) {
                    request.addOption("--merge-output-format", container)
                }
            }

            if (ffmpegReady) {
                if (embedMetadata) {
                    request.addOption("--embed-metadata")
                }
                if (embedThumbnail && container in setOf("mp4", "mkv", "mp3", "m4a", "opus")) {
                    request.addOption("--embed-thumbnail")
                }
                if (embedSubtitles && mode == "video") {
                    request.addOption("--write-subs")
                    request.addOption("--write-auto-subs")
                    request.addOption("--sub-langs", subtitleLangs)
                    request.addOption("--embed-subs")
                }
            }

            var lastEmit = 0L
            YoutubeDL.getInstance().execute(request, taskId) { progress, etaInSeconds, line ->
                if (cancelledTasks[taskId] == true) return@execute
                val now = System.currentTimeMillis()
                if (now - lastEmit < 220 && progress < 99.5f) return@execute
                lastEmit = now
                val pct = progress.toDouble().coerceIn(0.0, 99.5)
                val cleanLine = cleanProgressLine(line)
                val status = if (line.contains("[Merger]", true) ||
                    line.contains("[ExtractAudio]", true) ||
                    line.contains("[EmbedThumbnail]", true) ||
                    line.contains("Merging formats", true)
                ) {
                    "processing"
                } else {
                    "downloading"
                }
                emitTaskUpdate(taskId, status, pct, etaInSeconds, cleanLine)
            }

            if (cancelledTasks[taskId] == true) {
                emitTaskUpdate(taskId, "cancelled", 0.0, -1, "تم إلغاء التنزيل")
                return
            }

            emitTaskUpdate(taskId, "processing", 99.0, 0, "جاري حفظ الملف في التنزيلات...")

            val mediaFiles = collectMediaFiles(taskDir)
            if (mediaFiles.isEmpty()) {
                throw IllegalStateException("اكتملت العملية لكن لم يتم العثور على ملف وسائط ناتج.")
            }

            var firstUri = ""
            var totalBytes = 0L
            val nowMs = System.currentTimeMillis()
            for (file in mediaFiles) {
                val published = publishToDownloads(file, mode)
                totalBytes += file.length()
                if (firstUri.isEmpty()) firstUri = published.uri
                val historyItem = mapOf(
                    "id" to UUID.randomUUID().toString().replace("-", "").take(12),
                    "url" to url,
                    "title" to if (mediaFiles.size == 1) title else file.nameWithoutExtension,
                    "uploader" to uploader,
                    "thumbnail" to thumbnail,
                    "platform" to platform,
                    "duration" to duration,
                    "mode" to mode,
                    "quality" to quality,
                    "container" to file.extension.lowercase().ifBlank { container },
                    "filename" to published.displayName,
                    "uri" to published.uri,
                    "mime" to published.mime,
                    "filesize" to file.length(),
                    "completedAt" to nowMs,
                )
                emitEvent(mapOf("type" to "history_added", "item" to historyItem))
            }

            emitEvent(
                mapOf(
                    "type" to "task_update",
                    "id" to taskId,
                    "status" to "completed",
                    "progress" to 100.0,
                    "eta" to 0,
                    "line" to "تم الحفظ في Downloads/$PUBLIC_SUBDIR",
                    "uri" to firstUri,
                    "totalBytes" to totalBytes,
                    "filename" to mediaFiles.first().name,
                ),
            )
        } catch (e: Exception) {
            if (cancelledTasks[taskId] == true) {
                emitTaskUpdate(taskId, "cancelled", 0.0, -1, "تم إلغاء التنزيل")
            } else {
                emitTaskUpdate(taskId, "error", 0.0, -1, cleanError(e.message))
            }
        } finally {
            cancelledTasks.remove(taskId)
            runCatching { taskDir.deleteRecursively() }
        }
    }

    private fun buildVideoFormatSelector(quality: String, container: String, hasFfmpeg: Boolean): String {
        if (!hasFfmpeg) {
            return if (quality == "best") "best[ext=mp4]/best" else "best[height<=$quality][ext=mp4]/best[height<=$quality]/best"
        }
        return if (quality == "best") {
            when (container) {
                "mp4" -> "bestvideo[ext=mp4]+bestaudio[ext=m4a]/bestvideo+bestaudio/best"
                "webm" -> "bestvideo[ext=webm]+bestaudio[ext=webm]/bestvideo+bestaudio/best"
                else -> "bestvideo+bestaudio/best"
            }
        } else {
            when (container) {
                "mp4" -> "bestvideo[height<=$quality][ext=mp4]+bestaudio[ext=m4a]/bestvideo[height<=$quality]+bestaudio/best[height<=$quality][ext=mp4]/best[height<=$quality]/best"
                "webm" -> "bestvideo[height<=$quality][ext=webm]+bestaudio[ext=webm]/bestvideo[height<=$quality]+bestaudio/best[height<=$quality]/best"
                else -> "bestvideo[height<=$quality]+bestaudio/best[height<=$quality]/best"
            }
        }
    }

    private fun collectMediaFiles(dir: File): List<File> {
        val validExts = setOf("mp4", "mkv", "webm", "mov", "mp3", "m4a", "opus", "ogg", "wav", "flac")
        return dir.walkTopDown()
            .filter { it.isFile && it.length() > 0L && it.extension.lowercase() in validExts }
            .sortedByDescending { it.lastModified() }
            .toList()
    }

    private data class PublishedFile(val uri: String, val displayName: String, val mime: String)

    private fun publishToDownloads(file: File, mode: String): PublishedFile {
        val ext = file.extension.lowercase()
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: if (mode == "audio") "audio/*" else "video/mp4"
        val displayName = file.name

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, displayName)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$PUBLIC_SUBDIR")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val itemUri = contentResolver.insert(collection, values)
                ?: throw IllegalStateException("تعذّر إنشاء الملف في مجلد التنزيلات")
            try {
                contentResolver.openOutputStream(itemUri)?.use { out ->
                    file.inputStream().use { input -> input.copyTo(out) }
                } ?: throw IllegalStateException("تعذّرت الكتابة إلى التنزيلات")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                contentResolver.update(itemUri, values, null, null)
                return PublishedFile(itemUri.toString(), displayName, mime)
            } catch (e: Exception) {
                contentResolver.delete(itemUri, null, null)
                throw e
            }
        } else {
            val outDir = legacyDownloadsDir
            outDir.mkdirs()
            var target = File(outDir, displayName)
            var counter = 1
            while (target.exists()) {
                target = File(outDir, "${file.nameWithoutExtension} ($counter).$ext")
                counter++
            }
            file.copyTo(target, overwrite = false)
            return PublishedFile(Uri.fromFile(target).toString(), target.name, mime)
        }
    }

    private fun calculateDownloadsStats(): Pair<Int, Long> {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val projection = arrayOf(MediaStore.Downloads.SIZE)
                val selection = "${MediaStore.Downloads.RELATIVE_PATH} LIKE ?"
                val args = arrayOf("%$PUBLIC_SUBDIR%")
                var count = 0
                var total = 0L
                contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    args,
                    null,
                )?.use { cursor ->
                    val sizeCol = cursor.getColumnIndex(MediaStore.Downloads.SIZE)
                    while (cursor.moveToNext()) {
                        count++
                        if (sizeCol >= 0) total += cursor.getLong(sizeCol)
                    }
                }
                Pair(count, total)
            } else {
                val files = legacyDownloadsDir.listFiles()?.filter { it.isFile } ?: emptyList()
                Pair(files.size, files.sumOf { it.length() })
            }
        } catch (_: Exception) {
            Pair(0, 0L)
        }
    }

    private fun resolveUriForIntent(uriStr: String): Uri {
        val parsed = Uri.parse(uriStr)
        return if (parsed.scheme == "file" && parsed.path != null) {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", File(parsed.path!!))
        } else {
            parsed
        }
    }

    private fun openMediaUri(uriStr: String, mime: String) {
        val contentUri = resolveUriForIntent(uriStr)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(contentUri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    private fun shareMediaUri(uriStr: String, mime: String) {
        val contentUri = resolveUriForIntent(uriStr)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, contentUri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "مشاركة الملف"))
    }

    private fun deleteMediaUri(uriStr: String): Boolean {
        return try {
            val uri = Uri.parse(uriStr)
            if (uri.scheme == "content") {
                contentResolver.delete(uri, null, null) > 0
            } else if (uri.scheme == "file" && uri.path != null) {
                File(uri.path!!).delete()
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun detectPlatformName(url: String): String {
        val host = try {
            URI(url).host?.lowercase()?.removePrefix("www.") ?: ""
        } catch (_: Exception) {
            ""
        }
        val map = listOf(
            "YouTube" to listOf("youtube.com", "youtu.be", "music.youtube.com"),
            "TikTok" to listOf("tiktok.com", "vm.tiktok.com", "vt.tiktok.com"),
            "Instagram" to listOf("instagram.com", "instagr.am"),
            "X (Twitter)" to listOf("twitter.com", "x.com", "fxtwitter.com", "vxtwitter.com"),
            "Facebook" to listOf("facebook.com", "fb.watch", "fb.com"),
            "Reddit" to listOf("reddit.com", "redd.it", "v.redd.it"),
            "Twitch" to listOf("twitch.tv", "clips.twitch.tv"),
            "Vimeo" to listOf("vimeo.com"),
            "SoundCloud" to listOf("soundcloud.com", "on.soundcloud.com"),
            "Pinterest" to listOf("pinterest.com", "pin.it"),
            "Telegram" to listOf("t.me", "telegram.me"),
            "Dailymotion" to listOf("dailymotion.com", "dai.ly"),
            "Threads" to listOf("threads.net", "threads.com"),
        )
        for ((name, domains) in map) {
            if (domains.any { host == it || host.endsWith(".$it") }) return name
        }
        return host.ifBlank { "موقع ويب" }
    }

    private fun cleanProgressLine(line: String): String {
        val clean = line.replace(Regex("\u001B\\[[;\\d]*m"), "").trim()
        return clean.take(120)
    }

    private fun cleanError(message: String?): String {
        if (message.isNullOrBlank()) return "حدث خطأ غير متوقع"
        return message.replace(Regex("\u001B\\[[;\\d]*m"), "").trim().take(420)
    }

    private fun emitTaskUpdate(taskId: String, status: String, progress: Double, eta: Long, line: String) {
        emitEvent(
            mapOf(
                "type" to "task_update",
                "id" to taskId,
                "status" to status,
                "progress" to progress,
                "eta" to eta,
                "line" to line,
            ),
        )
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun replySuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun replyError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }
}
