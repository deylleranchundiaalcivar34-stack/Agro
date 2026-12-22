package com.agro.app.proyecto_agro

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID

class MainActivity : FlutterFragmentActivity() {
    private data class Report(val name: String, val mimeType: String, val bytes: ByteArray)
    private data class PendingSave(val report: Report, val result: MethodChannel.Result)

    private var noticeChannel: MethodChannel? = null
    private var noticeReady = false
    private fun ensureNoticeChannel() {
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            val channel = android.app.NotificationChannel("agro_updates", "Novedades de AGRO+", android.app.NotificationManager.IMPORTANCE_HIGH)
            channel.lockscreenVisibility = androidx.core.app.NotificationCompat.VISIBILITY_PRIVATE
            getSystemService(android.app.NotificationManager::class.java).createNotificationChannel(channel)
        }
    }
    private fun takeNotice(intent: Intent?): Map<String, Any?>? {
        val raw = intent?.getStringExtra("agro_native_notice") ?: return null
        intent.removeExtra("agro_native_notice")
        return try { val json = org.json.JSONObject(raw); json.keys().asSequence().associateWith { json.opt(it) } } catch (_: Exception) { null }
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (noticeReady) takeNotice(intent)?.let { noticeChannel?.invokeMethod("tap", it) }
    }
    private var pendingSave: PendingSave? = null
    private var pendingMicrophone: MethodChannel.Result? = null
    private val microphonePermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        getSharedPreferences("agro_permission_requests", MODE_PRIVATE).edit()
            .putBoolean(android.Manifest.permission.RECORD_AUDIO, true).apply()
        val pending = pendingMicrophone
        pendingMicrophone = null
        pending?.success(permissionState(android.Manifest.permission.RECORD_AUDIO))
    }

    private val createReport = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { response ->
        val pending = pendingSave ?: return@registerForActivityResult
        pendingSave = null
        val uri = response.data?.data
        if (response.resultCode != Activity.RESULT_OK || uri == null) {
            pending.result.success(false)
        } else {
            try {
                val output = contentResolver.openOutputStream(uri, "wt")
                    ?: throw IOException("No output stream")
                output.use { it.write(pending.report.bytes) }
                pending.result.success(true)
            } catch (error: IOException) {
                pending.result.error("save_failed", null, null)
            } catch (error: SecurityException) {
                pending.result.error("save_failed", null, null)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureNoticeChannel()
        noticeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agro/foreground_notifications")
        noticeChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "initial" -> { noticeReady = true; result.success(takeNotice(intent)) }
                "clear" -> {
                    val manager = getSystemService(android.app.NotificationManager::class.java)
                    manager.activeNotifications.filter {
                        it.notification.flags and android.app.Notification.FLAG_FOREGROUND_SERVICE == 0
                    }.forEach { manager.cancel(it.tag, it.id) }
                    intent.removeExtra("agro_native_notice")
                    result.success(null)
                }
                "show" -> {
                    if (!androidx.core.app.NotificationManagerCompat.from(this).areNotificationsEnabled() ||
                        (android.os.Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)) {
                        result.success(false)
                    } else {
                      try {
                        val manager = getSystemService(android.app.NotificationManager::class.java)
                        ensureNoticeChannel()
                        val id = (call.argument<String>("id") ?: java.util.UUID.randomUUID().toString()).hashCode()
                        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                            .putExtra("agro_native_notice", org.json.JSONObject(call.argument<Map<String, Any?>>("data") ?: emptyMap<String, Any?>()).toString())
                        val pending = android.app.PendingIntent.getActivity(this, id, open, android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
                        val notification = androidx.core.app.NotificationCompat.Builder(this, "agro_updates")
                            .setSmallIcon(com.agro.app.proyecto_agro.R.drawable.ic_stat_agro)
                            .setColor(android.graphics.Color.rgb(46, 125, 50))
                            .setContentTitle(call.argument<String>("title"))
                            .setContentText(call.argument<String>("body"))
                            .setVisibility(androidx.core.app.NotificationCompat.VISIBILITY_PRIVATE)
                            .setPublicVersion(androidx.core.app.NotificationCompat.Builder(this, "agro_updates")
                                .setSmallIcon(com.agro.app.proyecto_agro.R.drawable.ic_stat_agro)
                                .setContentTitle("AGRO+").setContentText("Tienes una nueva notificación.").build())
                            .setOnlyAlertOnce(true)
                            .setPriority(androidx.core.app.NotificationCompat.PRIORITY_HIGH)
                            .setAutoCancel(true).setContentIntent(pending).build()
                        manager.notify(id, notification)
                        result.success(true)
                      } catch (_: SecurityException) { result.success(false) }
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agro/device_permissions")
            .setMethodCallHandler { call, result ->
                if (call.method == "requestMicrophone") {
                    val state = permissionState(android.Manifest.permission.RECORD_AUDIO)
                    if (pendingMicrophone != null) {
                        result.error("permission_in_progress", null, null)
                    } else if (state != "pending" && state != "denied") {
                        result.success(state)
                    } else {
                        pendingMicrophone = result
                        try { microphonePermission.launch(android.Manifest.permission.RECORD_AUDIO) }
                        catch (_: RuntimeException) {
                            pendingMicrophone = null
                            result.error("permission_unavailable", null, null)
                        }
                    }
                } else if (call.method != "read") {
                    result.notImplemented()
                } else {
                    result.success(mapOf(
                        "location" to permissionState(android.Manifest.permission.ACCESS_COARSE_LOCATION),
                        "notifications" to if (android.os.Build.VERSION.SDK_INT >= 33)
                            permissionState("android.permission.POST_NOTIFICATIONS")
                            else if (getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled()) "granted" else "denied",
                        "camera" to permissionState(android.Manifest.permission.CAMERA),
                        "photos" to "notRequired",
                        "microphone" to permissionState(android.Manifest.permission.RECORD_AUDIO),
                    ))
                }
            }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "agro/admin_report_files",
        ).setMethodCallHandler { call, result ->
            if (call.method != "save" && call.method != "share") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val name = call.argument<String>("name")
            val mimeType = call.argument<String>("mimeType")
            val bytes = call.argument<ByteArray>("bytes")
            if (name == null || !REPORT_NAME.matches(name) || bytes == null ||
                bytes.isEmpty() || bytes.size > MAX_SIZE ||
                mimeType == null || MIME_BY_EXTENSION[name.substringAfterLast('.')] != mimeType
            ) {
                result.error("invalid_report", null, null)
                return@setMethodCallHandler
            }

            val report = Report(name, mimeType, bytes)
            if (call.method == "save") {
                save(report, result)
            } else {
                share(report, result)
            }
        }
    }

    private fun permissionState(permission: String): String {
        return try {
            @Suppress("DEPRECATION")
            val declared = packageManager.getPackageInfo(packageName, android.content.pm.PackageManager.GET_PERMISSIONS).requestedPermissions
            if (declared?.contains(permission) != true) return "notRequired"
            if (checkSelfPermission(permission) == android.content.pm.PackageManager.PERMISSION_GRANTED) return "granted"
            val requested = getSharedPreferences("agro_permission_requests", MODE_PRIVATE).getBoolean(permission, false)
            when {
                packageManager.isPermissionRevokedByPolicy(permission, packageName) -> "restricted"
                shouldShowRequestPermissionRationale(permission) -> "denied"
                requested -> "permanentlyDenied"
                else -> "pending"
            }
        } catch (_: Exception) { "unavailable" }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        val editor = getSharedPreferences("agro_permission_requests", MODE_PRIVATE).edit()
        permissions.forEach { editor.putBoolean(it, true) }
        editor.apply()
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun save(report: Report, result: MethodChannel.Result) {
        if (pendingSave != null) {
            result.error("save_in_progress", null, null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = report.mimeType
            putExtra(Intent.EXTRA_TITLE, report.name)
        }

        pendingSave = PendingSave(report, result)
        try {
            createReport.launch(intent)
        } catch (error: RuntimeException) {
            pendingSave = null
            result.error("document_picker_unavailable", null, null)
        }
    }

    private fun share(report: Report, result: MethodChannel.Result) {
        val sharedFiles = File(cacheDir, "admin_reports")
        val expiredBefore = System.currentTimeMillis() - CACHE_RETENTION_MS
        sharedFiles.listFiles()?.filter { it.lastModified() < expiredBefore }
            ?.forEach { it.deleteRecursively() }

        val directory = File(sharedFiles, UUID.randomUUID().toString())
        try {
            if (!directory.mkdirs()) throw IOException("No cache directory")
            val file = File(directory, report.name)
            file.writeBytes(report.bytes)
            val uri = FileProvider.getUriForFile(this, "$packageName.admin_reports", file)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = report.mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData.newUri(contentResolver, report.name, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, null))
            result.success(true)
        } catch (error: IOException) {
            directory.deleteRecursively()
            result.error("share_failed", null, null)
        } catch (error: RuntimeException) {
            directory.deleteRecursively()
            result.error("share_failed", null, null)
        }
    }

    private companion object {
        val REPORT_NAME = Regex("""AGRO\+-[a-z]+-\d{4}-\d{2}-\d{2}\.(csv|xlsx)""")
        val MIME_BY_EXTENSION = mapOf(
            "csv" to "text/csv",
            "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        )
        const val MAX_SIZE = 2 * 1024 * 1024
        const val CACHE_RETENTION_MS = 24L * 60 * 60 * 1000
    }
}
