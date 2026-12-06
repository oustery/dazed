package io.github.oustery.dazed

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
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

    /// SAF «Сохранить в…»: ACTION_CREATE_DOCUMENT. MIME обобщённый,
    /// имя файла задаёт Dart.
    private val exportLauncher = registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream")
    ) { uri: Uri? ->
        val pending = exportResult
        exportResult = null
        if (pending == null) return@registerForActivityResult
        if (uri == null) {
            pending.success(false)
            return@registerForActivityResult
        }
        pending.success(try {
            copyToUri(uri)
        } catch (e: Exception) {
            false
        })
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
                    "exportFile" -> {
                        val path = call.argument<String>("path") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "file"
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                        } else {
                            exportSource = file
                            exportResult = result
                            exportLauncher.launch(fileName)
                        }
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

    private var exportSource: File? = null
}

