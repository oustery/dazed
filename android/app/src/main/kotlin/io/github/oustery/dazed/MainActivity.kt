package io.github.oustery.dazed

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.app.PictureInPictureParams
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Rational
import android.provider.DocumentsContract
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.content.PackageManagerCompat
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/// Платформенные интеграции (раздел 5 плана): только то, что нельзя сделать
/// на Dart. Все входящие данные считаются недоверенными: ссылки проходят
/// проверку в Dart-слое.
class MainActivity : FlutterActivity() {

    private var eventSink: EventChannel.EventSink? = null
    private var pendingLink: String? = null
    private var exportResult: MethodChannel.Result? = null
    private var exportSource: File? = null
    private var treeResult: MethodChannel.Result? = null

    companion object {
        private const val EXPORT_REQUEST_CODE = 4201
        private const val NOTIF_REQUEST_CODE = 4202
        private const val TREE_REQUEST_CODE = 4203
        private const val DOWNLOAD_CHANNEL_ID = "downloads"
        private const val DOWNLOAD_NOTIF_ID = 4301
        private const val RESTART_DELAY_MS = 250L
    }

    private var notifResult: MethodChannel.Result? = null

    /// SAF «Сохранить в…»: ACTION_CREATE_DOCUMENT через классический
    /// startActivityForResult (FlutterActivity не является
    /// androidx ComponentActivity, registerForActivityResult недоступен).
    private fun launchExport(fileName: String) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        startActivityForResult(intent, EXPORT_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIF_REQUEST_CODE) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        notifResult?.success(granted)
        notifResult = null
    }

    /// Уведомление о завершённой загрузке. Тихий отказ при отсутствии
    /// разрешения (Android 13+) — уведомление просто не показывается.
    private fun postDownloadNotification(title: String, body: String): Boolean = try {
        val manager = NotificationManagerCompat.from(this)
        if (!manager.areNotificationsEnabled()) {
            false
        } else {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        DOWNLOAD_CHANNEL_ID,
                        "Загрузки",
                        NotificationManager.IMPORTANCE_DEFAULT
                    )
                )
            }
            val launch = packageManager.getLaunchIntentForPackage(packageName)
            val pending = PendingIntent.getActivity(
                this, 0, launch,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val notification = NotificationCompat.Builder(this, DOWNLOAD_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setContentIntent(pending)
                .build()
            manager.notify(DOWNLOAD_NOTIF_ID, notification)
            true
        }
    } catch (e: Exception) {
        false
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == TREE_REQUEST_CODE) {
            val pending = treeResult
            treeResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                pending.success(null)
                return
            }
            pending.success(
                try {
                    // Долговременное право: папка переживает перезапуск приложения.
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                    uri.toString()
                } catch (e: Exception) {
                    null
                }
            )
            return
        }
        if (requestCode != EXPORT_REQUEST_CODE) return
        val pending = exportResult
        exportResult = null
        if (pending == null) return
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            pending.success(false)
            return
        }
        pending.success(
            try {
                copyToUri(uri)
            } catch (e: Exception) {
                false
            }
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dazed/platform")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "deviceAbi" -> result.success(
                        if (Build.SUPPORTED_ABIS.isNotEmpty()) Build.SUPPORTED_ABIS[0] else "arm64-v8a"
                    )
                    "installedVersionCode" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(PackageInfoCompat.getLongVersionCode(info).toInt())
                    }
                    "installedVersionName" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(info.versionName ?: "")
                    }
                    "enterPip" -> {
                        // v0.1.22: picture-in-picture из плеера (макет
                        // CloudBox). Android < 8 — no-op.
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                enterPictureInPictureMode(
                                    PictureInPictureParams.Builder()
                                        .setAspectRatio(Rational(16, 9))
                                        .build()
                                )
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "canRequestPackageInstalls" -> result.success(canInstall())
                    "openInstallPermissionSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            } catch (e: Exception) {
                                // Настройки недоступны — остаёмся в приложении.
                            }
                        }
                        result.success(null)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path") ?: ""
                        result.success(tryInstallApk(path))
                    }
                    "shareFile" -> {
                        val path = call.argument<String>("path") ?: ""
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        result.success(shareFile(path, mime))
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT < 33 ||
                            NotificationManagerCompat.from(this).areNotificationsEnabled()
                        ) {
                            result.success(true)
                        } else {
                            // Ответ придёт в onRequestPermissionsResult.
                            notifResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                NOTIF_REQUEST_CODE
                            )
                        }
                    }
                    "notifyDownloadDone" -> {
                        val title = call.argument<String>("title") ?: ""
                        val body = call.argument<String>("body") ?: ""
                        result.success(postDownloadNotification(title, body))
                    }
                    "startDownloadForeground" -> {
                        result.success(try {
                            // R-01: канал создаётся до старта службы —
                            // startForeground обязан показать уведомление
                            // в существующий канал не позднее 5 секунд.
                            DownloadForegroundService.ensureChannel(this)
                            ContextCompat.startForegroundService(
                                this,
                                Intent(this, DownloadForegroundService::class.java)
                            )
                            true
                        } catch (e: Exception) {
                            false
                        })
                    }
                    "stopDownloadForeground" -> {
                        stopService(Intent(this, DownloadForegroundService::class.java))
                        NotificationManagerCompat.from(this)
                            .cancel(DownloadForegroundService.NOTIF_ID)
                        result.success(null)
                    }
                    "updateDownloadNotification" -> {
                        val title = call.argument<String>("title") ?: ""
                        val text = call.argument<String>("text") ?: ""
                        DownloadForegroundService.update(this, title, text)
                        result.success(null)
                    }
                    "exportFile" -> {
                        val path = call.argument<String>("path") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "file"
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                        } else {
                            exportSource = file
                            exportResult = result
                            launchExport(fileName)
                        }
                    }
                    // v0.1.16: место сохранения — SAF-папка для копий готовых файлов.
                    "pickDownloadDir" -> {
                        treeResult = result
                        startActivityForResult(
                            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE),
                            TREE_REQUEST_CODE
                        )
                    }
                    "copyToDownloadDir" -> {
                        val path = call.argument<String>("path") ?: ""
                        val treeUri = call.argument<String>("treeUri") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "file"
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        result.success(copyToDownloadDir(path, treeUri, fileName, mime))
                    }
                    // Фидбек п.7 (исправление): applyLauncherIcon не был
                    // реализован на платформе — канал отвечал
                    // notImplemented, выбор сохранялся в настройках, но
                    // activity-alias никогда не переключались и иконка
                    // в лаунчере не менялась.
                    "setAppIcon" -> {
                        val id = call.argument<String>("id") ?: ""
                        result.success(applyLauncherIcon(id))
                    }
                    // Фидбек п.7: управляемый перезапуск после смены иконки —
                    // лаунчер гарантированно перерисовывает значок при новом
                    // запуске задачи.
                    "restartApp" -> {
                        scheduleRelaunch()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "dazed/intent")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    eventSink = sink
                    pendingLink?.let {
                        sink?.success(it)
                        pendingLink = null
                    }
                }

                override fun onCancel(args: Any?) {
                    eventSink = null
                }
            })

        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    /// ACTION_SEND (текст) и ACTION_VIEW (http/https). Схема проверяется
    /// грубо здесь, полноценно — в Dart (UrlGuard).
    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val link = when (intent.action) {
            Intent.ACTION_SEND -> {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
                text?.takeIf { it.startsWith("https://") || it.startsWith("http://") }
            }
            Intent.ACTION_VIEW -> intent.data?.toString()
            else -> null
        } ?: return
        if (eventSink == null) {
            pendingLink = link
        } else {
            eventSink?.success(link)
        }
    }

    private fun canInstall(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    /// Установка подписанного APK: только через системный установщик,
    /// без тихой установки (раздел 9 плана).
    private fun tryInstallApk(path: String): Boolean {
        if (!canInstall()) return false
        return try {
            val file = File(path)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun shareFile(path: String, mime: String): Boolean = try {
        val file = File(path)
        if (!file.exists()) false else {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val send = Intent(Intent.ACTION_SEND)
                .setType(mime)
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(Intent.createChooser(send, null))
            true
        }
    } catch (e: Exception) {
        false
    }

    private fun copyToUri(uri: Uri): Boolean {
        val source = exportSource ?: return false
        FileInputStream(source).use { input ->
            contentResolver.openOutputStream(uri)?.use { output ->
                input.copyTo(output)
            } ?: return false
        }
        return true
    }

    /// v0.1.16: копия файла в SAF-папку по tree-URI. Без зависимостей от
    /// androidx.documentfile — только DocumentsContract. Коллизии имён
    /// Android разрешает сам (суффикс « (1)»).
    private fun copyToDownloadDir(path: String, treeUriStr: String, fileName: String, mime: String): Boolean = try {
        val source = File(path)
        if (!source.exists() || treeUriStr.isEmpty()) false
        else {
            val treeUri = Uri.parse(treeUriStr)
            val docId = DocumentsContract.getTreeDocumentId(treeUri)
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
            val docUri = DocumentsContract.createDocument(
                contentResolver, parentUri, mime, fileName
            ) ?: return false
            FileInputStream(source).use { input ->
                contentResolver.openOutputStream(docUri)?.use { output ->
                    input.copyTo(output)
                } ?: return false
            }
            true
        }
    } catch (e: Exception) {
        false
    }

    /// Фидбек п.7: переключение launcher-компонента (activity-alias).
    /// Включается ровно один компонент: либо .MainActivity (вариант
    /// «dazed»), либо алиас выбранного варианта; остальные — выключаются.
    /// DONT_KILL_APP обязателен: системная смена enabled-состояния иначе
    /// убивает процесс до доставки результата канала; перезапуск выполняет
    /// Dart после ответа ([scheduleRelaunch]).
    ///
    /// Возвращает true, если вариант валиден и состояние применено (в т.ч.
    /// когда компонент уже в целевом состоянии — вызов идемпотентен, это
    /// нужно для повторного применения при старте, app.dart).
    private fun applyLauncherIcon(id: String): Boolean = try {
        val aliases = mapOf(
            "onyx" to "io.github.oustery.dazed.MainActivityIconOnyx",
            "aurora" to "io.github.oustery.dazed.MainActivityIconAurora",
            "sunset" to "io.github.oustery.dazed.MainActivityIconSunset",
        )
        val target = aliases[id]
        if (target == null && id != "dazed") {
            // Неизвестный вариант — недоверенные данные канала не применяются.
            false
        } else {
            val enableActivity = target == null
            val activity = ComponentName(this, "$packageName.MainActivity")
            if ((packageManager.getComponentEnabledSetting(activity) ==
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED) != enableActivity
            ) {
                packageManager.setComponentEnabledSetting(
                    activity,
                    if (enableActivity) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
            }
            // Целевой алиас включается ДО отключения .MainActivity: хотя бы
            // один launcher-компонент включён в любой момент.
            for ((_, alias) in aliases) {
                val cn = ComponentName(this, alias)
                val shouldBeEnabled = alias == target
                val isEnabled = packageManager.getComponentEnabledSetting(cn) ==
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                if (isEnabled != shouldBeEnabled) {
                    packageManager.setComponentEnabledSetting(
                        cn,
                        if (shouldBeEnabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP
                    )
                }
            }
            true
        }
    } catch (e: Exception) {
        false
    }

    /// Управляемый перезапуск: через короткую задержку запускается
    /// launcher-intent, затем процесс завершается. AlarmManager не
    /// используется: на Android 12+ setExact требует
    /// SCHEDULE_EXACT_ALARM; main-looper колбэк живёт до exit(0).
    private fun scheduleRelaunch() {
        val launch = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            )
        } ?: return
        Handler(Looper.getMainLooper()).postDelayed(
            {
                try {
                    applicationContext.startActivity(launch)
                } catch (_: Exception) {
                    // Перезапуск не удался — пользователь откроет приложение
                    // сам; иконка всё равно применена.
                }
                finishAffinity()
                Runtime.getRuntime().exit(0)
            },
            RESTART_DELAY_MS
        )
    }
}

