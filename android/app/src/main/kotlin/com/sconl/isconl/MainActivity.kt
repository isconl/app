package com.sconl.isconl

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.provider.Telephony
import androidx.core.app.ActivityCompat
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.app.PictureInPictureParams
import android.content.res.Configuration
import android.util.Rational
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FlutterFragmentActivity (not FlutterActivity) so local_auth's biometric
// prompt, which requires a FragmentActivity host, works.
// BI26100323: AudioServiceFragmentActivity is a FlutterFragmentActivity that also lets the media service (notification
// and lock-screen controls) reuse the app's engine; the biometric prompt still gets its FragmentActivity.
class MainActivity : AudioServiceFragmentActivity() {
    private val channelName = "isconl/platform"
    // 5 Dec 2026: picture in picture for the Hub player's video. Flutter says when a video is playing (autoPip); leaving
    // the app then shrinks it to a floating window, like YouTube, and Flutter hears the change to draw only the video.
    private var pipChannel: MethodChannel? = null
    private var autoPip = false
    private var pipAspect = Rational(16, 9)

    private fun pipParams(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val b = PictureInPictureParams.Builder().setAspectRatio(pipAspect)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) b.setAutoEnterEnabled(autoPip).setSeamlessResizeEnabled(true)
        return b.build()
    }

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false
        return try { enterPictureInPictureMode(pipParams()!!) } catch (e: Exception) { false }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12+ enters on its own with setAutoEnterEnabled; older versions need the call here.
        if (autoPip && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }
    private var pendingSharedText: String? = null
    // BI26100159: files shared into the app, already copied into the cache folder.
    private var pendingSharedFiles: List<Map<String, Any?>>? = null
    // BI26100138: "capture", "voice" or "today", from the widget or a shortcut.
    private var pendingWidgetAction: String? = null

    private fun widgetActionOf(intent: Intent?): String? = when (intent?.action) {
        "com.sconl.isconl.CAPTURE" -> "capture"
        "com.sconl.isconl.VOICE" -> "voice"
        "com.sconl.isconl.TODAY" -> "today"
        "com.sconl.isconl.STOP_RECORDING" -> "stop-recording"
        else -> null
    }
    private var pickResult: MethodChannel.Result? = null
    private val pickRequestCode = 7301
    private val smsRequestCode = 7302
    private var smsResult: MethodChannel.Result? = null
    // An update waiting for "Install unknown apps" to be allowed: installed
    // automatically in onResume once Sconl comes back from that settings page.
    private var pendingInstall: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingSharedText = extractSharedText(intent)
        pendingSharedFiles = extractSharedFiles(intent)
        pendingWidgetAction = widgetActionOf(intent)
        // BI26101528: the clock. `drain` hands over the taps the tile and widget queued; `publish` gives them the
        // journal head and the app-lock flag.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "isconl/clock").setMethodCallHandler { call, result ->
            when (call.method) {
                "drain" -> result.success(ClockStore.drain(applicationContext))
                "publish" -> {
                    val json = call.argument<String>("json")
                    if (json == null) {
                        result.error("ARG", "json required", null)
                    } else {
                        try {
                            ClockStore.publish(applicationContext, json)
                            ClockWidgetProvider.refresh(applicationContext)
                            ClockTap.refreshTile(applicationContext)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("CLOCK", e.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "isconl/pip").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAuto" -> {
                        autoPip = call.argument<Boolean>("on") == true
                        val w = call.argument<Int>("w") ?: 16
                        val h = call.argument<Int>("h") ?: 9
                        // Android allows 1:2.39 to 2.39:1; anything outside falls back to 16:9.
                        val r = if (w > 0 && h > 0 && w.toDouble() / h in 0.42..2.39) Rational(w, h) else Rational(16, 9)
                        pipAspect = r
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) try { setPictureInPictureParams(pipParams()!!) } catch (_: Exception) {}
                        result.success(true)
                    }
                    "enter" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                // BI26122540: a private note is on screen.
                "hideScreen" -> {
                    val secure = android.view.WindowManager.LayoutParams.FLAG_SECURE
                    if (call.argument<Boolean>("on") == true) window.addFlags(secure) else window.clearFlags(secure)
                    result.success(true)
                }
                // BI26112929: the player's state for the quick-settings media tile.
                "mediaState" -> {
                    MediaTileState.save(
                        applicationContext,
                        call.argument<Boolean>("playing") == true,
                        call.argument<String>("title") ?: "",
                        call.argument<Boolean>("loaded") == true,
                    )
                    result.success(true)
                }
                "getSharedText" -> {
                    result.success(pendingSharedText)
                    pendingSharedText = null
                }
                // BI26100138: the widget and the icon shortcuts ask the app to open something.
                // BI26100323: a foreground service of type microphone for the length of a take.
                "startRecordingService" -> {
                    try {
                        RecordingService.start(applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "stopRecordingService" -> {
                    RecordingService.stop(applicationContext)
                    result.success(true)
                }
                "getWidgetAction" -> {
                    result.success(pendingWidgetAction)
                    pendingWidgetAction = null
                }
                "updateWidget" -> {
                    val json = call.argument<String>("json")
                    if (json == null) {
                        result.error("ARG", "json required", null)
                    } else {
                        IsconlWidgetProvider.save(applicationContext, json)
                        result.success(true)
                    }
                }
                "getSharedFiles" -> {
                    result.success(pendingSharedFiles)
                    pendingSharedFiles = null
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else {
                        try {
                            // "installing" or "needs_permission" (Settings opened; the
                            // install resumes by itself in onResume once allowed).
                            result.success(installApk(File(path)))
                        } catch (e: Exception) {
                            result.error("INSTALL", e.message, null)
                        }
                    }
                }
                // BI26121007: xHold PDF preview. Draws up to `pages` pages of a downloaded PDF as PNGs, `width` pixels
                // wide, with Android's own PdfRenderer (no library), off the main thread.
                "renderPdf" -> {
                    val path = call.argument<String>("path")
                    val width = (call.argument<Int>("width") ?: 1080).coerceIn(200, 2000)
                    val pages = (call.argument<Int>("pages") ?: 6).coerceIn(1, 20)
                    // BI26122541: deck reads a long document a few pages at a time.
                    val first = (call.argument<Int>("first") ?: 0).coerceAtLeast(0)
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else {
                        Thread {
                            try {
                                val out = ArrayList<ByteArray>()
                                var total = 0
                                val fd = android.os.ParcelFileDescriptor.open(File(path), android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                                val r = android.graphics.pdf.PdfRenderer(fd)
                                try {
                                        total = r.pageCount
                                        for (i in first until minOf(first + pages, r.pageCount)) {
                                            val pg = r.openPage(i)
                                            try {
                                                val h = (width.toLong() * pg.height / maxOf(1, pg.width)).toInt().coerceAtLeast(1)
                                                val bmp = android.graphics.Bitmap.createBitmap(width, h, android.graphics.Bitmap.Config.ARGB_8888)
                                                bmp.eraseColor(android.graphics.Color.WHITE)
                                                pg.render(bmp, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                                val bos = java.io.ByteArrayOutputStream()
                                                bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, bos)
                                                bmp.recycle()
                                                out.add(bos.toByteArray())
                                            } finally {
                                                pg.close()
                                            }
                                        }
                                } finally {
                                    r.close()
                                    fd.close()
                                }
                                runOnUiThread { result.success(mapOf("total" to total, "pages" to out)) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("PDF", e.message, null) }
                            }
                        }.start()
                    }
                }
                // BI26122661: the part of a page he has zoomed to, at the screen's own detail.
                "renderPdfPart" -> {
                    val path = call.argument<String>("path")
                    val page = call.argument<Int>("page") ?: 0
                    val left = call.argument<Double>("left") ?: 0.0
                    val top = call.argument<Double>("top") ?: 0.0
                    val across = (call.argument<Double>("across") ?: 1.0).coerceIn(0.01, 1.0)
                    val width = (call.argument<Int>("width") ?: 1080).coerceIn(8, 2400)
                    val height = (call.argument<Int>("height") ?: 1080).coerceIn(8, 2400)
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else {
                        Thread {
                            try {
                                var png: ByteArray? = null
                                val fd = android.os.ParcelFileDescriptor.open(File(path), android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                                val r = android.graphics.pdf.PdfRenderer(fd)
                                try {
                                    if (page in 0 until r.pageCount) {
                                        val pg = r.openPage(page)
                                        try {
                                            val scale = (width / (across * maxOf(1, pg.width))).toFloat()
                                            val m = android.graphics.Matrix()
                                            m.postScale(scale, scale)
                                            m.postTranslate((-left * pg.width * scale).toFloat(), (-top * pg.height * scale).toFloat())
                                            val bmp = android.graphics.Bitmap.createBitmap(width, height, android.graphics.Bitmap.Config.ARGB_8888)
                                            bmp.eraseColor(android.graphics.Color.WHITE)
                                            pg.render(bmp, null, m, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                            val bos = java.io.ByteArrayOutputStream()
                                            bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, bos)
                                            bmp.recycle()
                                            png = bos.toByteArray()
                                        } finally {
                                            pg.close()
                                        }
                                    }
                                } finally {
                                    r.close()
                                    fd.close()
                                }
                                runOnUiThread { result.success(png) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("PDF", e.message, null) }
                            }
                        }.start()
                    }
                }
                // BI26122541: the share sheet, with the PDF itself.
                "shareFile" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else {
                        try {
                            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path))
                            val title = call.argument<String>("title") ?: ""
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = call.argument<String>("mime") ?: "application/pdf"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                if (title.isNotEmpty()) {
                                    putExtra(Intent.EXTRA_SUBJECT, title)
                                    putExtra(Intent.EXTRA_TITLE, title)
                                }
                                clipData = android.content.ClipData.newRawUri(title, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(send, title.ifEmpty { null }))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE", e.message, null)
                        }
                    }
                }
                // BI26122541: Android's own print screen (a printer, or Save as PDF) for a PDF on the phone.
                "printPdf" -> {
                    val path = call.argument<String>("path")
                    val manager = getSystemService(android.content.Context.PRINT_SERVICE) as? android.print.PrintManager
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else if (manager == null) {
                        result.success(false)
                    } else {
                        try {
                            val name = call.argument<String>("name") ?: "document.pdf"
                            manager.print(name, PdfFilePrinter(File(path), name), android.print.PrintAttributes.Builder()
                                .setMediaSize(android.print.PrintAttributes.MediaSize.ISO_A4).build())
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("PRINT", e.message, null)
                        }
                    }
                }
                "openFile" -> {
                    val path = call.argument<String>("path")
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else {
                        try {
                            // false, not an error: "no app can open this" is an
                            // answer the caller can show him, not a crash.
                            result.success(openFile(File(path), mime))
                        } catch (e: Exception) {
                            result.error("OPEN", e.message, null)
                        }
                    }
                }
                // xHold Gallery (5 Dec 2026): put a downloaded file where the phone's own apps find it: photos in
                // Pictures/iSconl, videos in Movies/iSconl, anything else in Download/iSconl (MediaStore, Android 10+).
                "saveToPhone" -> {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    if (path == null || name == null) {
                        result.error("ARG", "path and name required", null)
                    } else {
                        Thread {
                            val saved = try { saveToPhone(File(path), name, mime) } catch (e: Exception) { null }
                            runOnUiThread { result.success(saved) }
                        }.start()
                    }
                }
                // BI26122411: a tile's picture as a JPEG, by Android's own encoder.
                "toJpeg" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("ARG", "path required", null)
                    } else {
                        Thread {
                            val out = try {
                                val to = File(path.removeSuffix(".png") + ".jpg")
                                val bmp = android.graphics.BitmapFactory.decodeFile(path)
                                val ok = bmp != null && to.outputStream().use { bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 92, it) }
                                bmp?.recycle()
                                if (ok) to.path else null
                            } catch (e: Exception) { null }
                            runOnUiThread { result.success(out) }
                        }.start()
                    }
                }
                "pickImage" -> {
                    if (pickResult != null) {
                        result.error("BUSY", "picker already open", null)
                    } else {
                        pickResult = result
                        val pick = Intent(Intent.ACTION_GET_CONTENT).apply {
                            type = "image/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                        }
                        try {
                            startActivityForResult(Intent.createChooser(pick, "Choose image"), pickRequestCode)
                        } catch (e: Exception) {
                            pickResult = null
                            result.error("PICK", e.message, null)
                        }
                    }
                }

                // ── SMS ────────────────────────────────────────────────────
                // Three calls, deliberately small: is it granted, ask for it,
                // and read the inbox since a timestamp. Parsing happens in Dart
                // where it can be tested; this side only fetches bytes.
                "smsGranted" -> result.success(smsGranted())

                // BI26121221: the app's own settings page, where "Allow restricted settings" and the SMS permission live
                // for an app installed outside the Play Store.
                "openAppDetails" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }

                "requestSms" -> {
                    // BI26121105: answer when Sconl has answered the sheet, not straight away. Answering at once always
                    // said "not granted" (the sheet was still open), so "Allow and import" granted the permission but
                    // imported nothing until a second tap. A second request while one is open answers the first.
                    if (smsGranted()) {
                        result.success(true)
                    } else {
                        smsResult?.success(false)
                        smsResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS),
                            smsRequestCode
                        )
                    }
                }

                "readSms" -> {
                    if (!smsGranted()) {
                        // Not an error: it is a state the UI must be able to show.
                        result.success(mapOf("granted" to false, "messages" to emptyList<Any>()))
                    } else {
                        // BI26121105: the inbox query ran on the main thread, so a 90-day read froze the screen.
                        val since = (call.argument<Number>("since")?.toLong()) ?: 0L
                        val limit = (call.argument<Number>("limit")?.toInt()) ?: 500
                        // BI26121238: the money senders (M-Pesa, banks) as LIKE patterns from Dart; M-Pesa alone when absent.
                        val senders = (call.argument<List<String>>("senders") ?: listOf("MPESA", "M-PESA"))
                            .filter { it.isNotBlank() && it.length <= 32 }.take(12)
                        Thread {
                            try {
                                val rows = readSms(since, limit, senders)
                                runOnUiThread { result.success(mapOf("granted" to true, "messages" to rows)) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("SMS", e.message, null) }
                            }
                        }.start()
                    }
                }

                // BI26121604 (Sconl, 16 Dec 2026): texts with people, in and out, for his correspondence in Inbox and
                // social. Only person-to-person numbers are returned (an address with letters is a business sender, and
                // short codes are skipped); Dart then keeps only the numbers that belong to someone in his circle.
                "readSmsThreads" -> {
                    if (!smsGranted()) {
                        result.success(mapOf("granted" to false, "messages" to emptyList<Any>()))
                    } else {
                        val since = (call.argument<Number>("since")?.toLong()) ?: 0L
                        val limit = (call.argument<Number>("limit")?.toInt()) ?: 500
                        Thread {
                            try {
                                val rows = readSmsThreads(since, limit)
                                runOnUiThread { result.success(mapOf("granted" to true, "messages" to rows)) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("SMS", e.message, null) }
                            }
                        }.start()
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun smsGranted(): Boolean =
        checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    /**
     * The inbox since a timestamp, newest first.
     *
     * Only the four columns Dart needs are selected. Reading the whole row would
     * pull the thread id, read state, subject and service centre for no purpose,
     * and the less of his message store crosses the channel the better.
     *
     * Filtered to the money senders (M-Pesa and his banks, BI26121238) at the query level so ordinary conversations are never
     * even loaded into memory, let alone forwarded. The Dart side checks the
     * sender again - two gates, because this one is an optimisation and that one
     * is the guarantee.
     */
    /** BI26121604: person-to-person texts since a timestamp, oldest first, received (type 1) and sent (type 2). */
    private fun readSmsThreads(since: Long, limit: Int): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val cols = arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE)
        val where = "${Telephony.Sms.DATE} > ? AND ${Telephony.Sms.TYPE} IN (1, 2)"
        contentResolver.query(
            Telephony.Sms.CONTENT_URI, cols, where, arrayOf(since.toString()),
            "${Telephony.Sms.DATE} ASC LIMIT ${limit.coerceIn(1, 2000)}"
        )?.use { c ->
            val iId = c.getColumnIndex(Telephony.Sms._ID)
            val iAddr = c.getColumnIndex(Telephony.Sms.ADDRESS)
            val iBody = c.getColumnIndex(Telephony.Sms.BODY)
            val iDate = c.getColumnIndex(Telephony.Sms.DATE)
            val iType = c.getColumnIndex(Telephony.Sms.TYPE)
            while (c.moveToNext()) {
                val addr = if (iAddr >= 0) c.getString(iAddr) ?: "" else ""
                val digits = addr.filter { it.isDigit() }
                if (addr.any { it.isLetter() } || digits.length < 9) continue
                out.add(mapOf(
                    "id" to (if (iId >= 0) c.getString(iId) else null),
                    "address" to addr,
                    "body" to (if (iBody >= 0) c.getString(iBody) else null),
                    "date" to (if (iDate >= 0) c.getLong(iDate) else 0L),
                    "type" to (if (iType >= 0) c.getInt(iType) else 1)
                ))
            }
        }
        return out
    }

    private fun readSms(since: Long, limit: Int, senders: List<String> = listOf("MPESA", "M-PESA")): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val cols = arrayOf(
            Telephony.Sms._ID,
            Telephony.Sms.ADDRESS,
            Telephony.Sms.BODY,
            Telephony.Sms.DATE,
            // BI26121238: which SIM it came in on, so two M-Pesa lines are told apart.
            Telephony.Sms.SUBSCRIPTION_ID
        )
        val list = if (senders.isEmpty()) listOf("MPESA", "M-PESA") else senders
        val where = "${Telephony.Sms.DATE} > ? AND (" + list.joinToString(" OR ") { "${Telephony.Sms.ADDRESS} LIKE ?" } + ")"
        val args = (listOf(since.toString()) + list).toTypedArray()
        contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI, cols, where, args,
            // BI26121002: oldest first, so a batch capped at [limit] leaves the rest for the next run instead of jumping
            // the high-water mark past them (DESC skipped every message older than the newest 400).
            "${Telephony.Sms.DATE} ASC LIMIT $limit"
        )?.use { c ->
            val iId = c.getColumnIndex(Telephony.Sms._ID)
            val iAddr = c.getColumnIndex(Telephony.Sms.ADDRESS)
            val iBody = c.getColumnIndex(Telephony.Sms.BODY)
            val iDate = c.getColumnIndex(Telephony.Sms.DATE)
            val iSim = c.getColumnIndex(Telephony.Sms.SUBSCRIPTION_ID)
            while (c.moveToNext()) {
                out.add(mapOf(
                    "id" to (if (iId >= 0) c.getString(iId) else null),
                    "sender" to (if (iAddr >= 0) c.getString(iAddr) else null),
                    "body" to (if (iBody >= 0) c.getString(iBody) else null),
                    "date" to (if (iDate >= 0) c.getLong(iDate) else 0L),
                    "sim" to (if (iSim >= 0) c.getLong(iSim) else -1L)
                ))
            }
        }
        return out
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val action = widgetActionOf(intent)
        if (action != null) {
            pendingWidgetAction = action
            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, channelName).invokeMethod("widgetAction", action)
            }
        }
        val files = extractSharedFiles(intent)
        if (files != null) {
            pendingSharedFiles = files
            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, channelName).invokeMethod("sharedFiles", files)
            }
        }
        val shared = extractSharedText(intent)
        if (shared != null) {
            pendingSharedText = shared
            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, channelName).invokeMethod("sharedText", shared)
            }
        }
    }

    /**
     * Images and PDFs shared in through SEND or SEND_MULTIPLE, copied out of the sender's
     * content provider into `cache/shared` at once: the grant to read the sender's uri ends
     * with this activity, and the reader may save it offline long after. A file over 25 MB
     * is reported with its size and no path so the sheet can say it is too big, rather than
     * the phone reading it all into memory.
     */
    @Suppress("DEPRECATION")
    private fun extractSharedFiles(intent: Intent?): List<Map<String, Any?>>? {
        val action = intent?.action ?: return null
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return null
        val uris = ArrayList<Uri>()
        if (action == Intent.ACTION_SEND) {
            val one = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (one != null) uris.add(one)
        } else {
            val many = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            if (many != null) uris.addAll(many)
        }
        if (uris.isEmpty()) return null
        val dir = File(cacheDir, "shared")
        dir.mkdirs()
        val maxBytes = 25L * 1024 * 1024
        val out = ArrayList<Map<String, Any?>>()
        for (uri in uris) {
            try {
                val mime = contentResolver.getType(uri) ?: intent.type ?: "application/octet-stream"
                var name = "shared"
                var size = -1L
                contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME, android.provider.OpenableColumns.SIZE), null, null, null)?.use { c ->
                    if (c.moveToFirst()) {
                        val n = c.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                        val s = c.getColumnIndex(android.provider.OpenableColumns.SIZE)
                        if (n >= 0 && !c.isNull(n)) name = c.getString(n)
                        if (s >= 0 && !c.isNull(s)) size = c.getLong(s)
                    }
                }
                if (size > maxBytes) {
                    out.add(mapOf("name" to name, "mime" to mime, "size" to size, "path" to null))
                    continue
                }
                val safe = name.replace(Regex("[^A-Za-z0-9._ -]"), "_")
                val target = File(dir, "${System.currentTimeMillis()}_$safe")
                contentResolver.openInputStream(uri)?.use { input ->
                    target.outputStream().use { input.copyTo(it) }
                }
                out.add(mapOf("name" to name, "mime" to mime, "size" to target.length(), "path" to target.absolutePath))
            } catch (e: Exception) {
                // One unreadable file does not drop the rest.
            }
        }
        return if (out.isEmpty()) null else out
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)
            val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
            return when {
                text == null -> subject
                subject != null && !text.contains(subject) -> "$subject\n$text"
                else -> text
            }
        }
        return null
    }

    /**
     * Hand any downloaded file to whatever app on the phone opens that type.
     *
     * Same FileProvider mechanism installApk already relies on, generalised: an
     * exported PDF goes to the system PDF viewer, from which he can share, mail
     * or print it. Building a viewer inside this app would be a worse copy of
     * something every phone already has.
     *
     * ACTION_VIEW is wrapped in a chooser so a phone with two PDF readers asks
     * rather than silently picking, and a phone with none reports it instead of
     * throwing ActivityNotFoundException up the channel as a crash.
     */
    /** Copies [src] into the shared collection for its type and returns the folder it landed in, or null. */
    private fun saveToPhone(src: File, name: String, mime: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val (collection, folder) = when {
            mime.startsWith("image/") -> android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI to "Pictures/iSconl"
            mime.startsWith("video/") -> android.provider.MediaStore.Video.Media.EXTERNAL_CONTENT_URI to "Movies/iSconl"
            mime.startsWith("audio/") -> android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI to "Music/iSconl"
            else -> android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI to "Download/iSconl"
        }
        val values = android.content.ContentValues().apply {
            put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(android.provider.MediaStore.MediaColumns.MIME_TYPE, mime)
            put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(android.provider.MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(collection, values) ?: return null
        try {
            contentResolver.openOutputStream(uri)?.use { out -> src.inputStream().use { it.copyTo(out) } } ?: throw Exception("no stream")
            values.clear()
            values.put(android.provider.MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            return folder
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            return null
        }
    }

    private fun openFile(file: File, mime: String): Boolean {
        val uri: Uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val view = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val chooser = Intent.createChooser(view, "Open with").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(chooser)
            true
        } catch (e: android.content.ActivityNotFoundException) {
            false
        }
    }

    override fun onResume() {
        super.onResume()
        val f = pendingInstall ?: return
        if (canInstall()) {
            pendingInstall = null
            if (f.exists()) launchInstaller(f)
        }
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()

    /** Hands [file] to the system installer, first asking for "Install unknown
     *  apps" when Android hasn't granted it to iSconl yet (the silent failure
     *  behind "v0.3.54 available" with no install, 4 Oct 2026). */
    private fun installApk(file: File): String {
        if (!canInstall()) {
            pendingInstall = file
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return "needs_permission"
        }
        launchInstaller(file)
        return "installing"
    }

    private fun launchInstaller(file: File) {
        val uri: Uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val install = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(install)
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == smsRequestCode) {
            smsResult?.success(smsGranted())
            smsResult = null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == pickRequestCode) {
            val result = pickResult
            pickResult = null
            if (result == null) return
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                try {
                    contentResolver.openInputStream(data.data!!).use { input ->
                        result.success(input?.readBytes())
                    }
                } catch (e: Exception) {
                    result.error("READ", e.message, null)
                }
            } else {
                result.success(null)
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }
}
