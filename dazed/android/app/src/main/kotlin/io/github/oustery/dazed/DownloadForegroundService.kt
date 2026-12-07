package io.github.oustery.dazed

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/// Foreground-служба загрузок (R-01, итерация «Надёжность» дорожной карты).
///
/// Зачем: движок загрузок жил только в процессе UI — уход с экрана,
/// блокировка телефона, Doze и OEM-заморозка прерывали скачивание. Служба
/// делает процесс приоритетным на время активных задач и держит частичный
/// wake lock (CPU продолжает считать при выключенном экране; сеть и Wi-Fi
/// остаются активными).
///
/// Служба не выполняет загрузку сама — она «прикрытие» для Dart-движка:
/// старт/стоп управляются из очереди загрузок через MethodChannel, уведомление
/// обновляется по каждому тику прогресса. На Android 14+ у типа dataSync есть
/// системный лимит (6 часов за сутки) — после него служба снимается системой,
/// а задачи продолжаются в обычном режиме процесса (как до R-01).
class DownloadForegroundService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?) = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        isRunning = true
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Загрузки")
            .setContentText("Скачивание файлов")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(launchIntent())
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
        wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_TAG)
            .apply {
                setReferenceCounted(false)
                acquire(WAKE_TIMEOUT_MS)
            }
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        super.onDestroy()
    }

    private fun launchIntent(): PendingIntent? {
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        return PendingIntent.getActivity(
            this, 0, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    companion object {
        private const val CHANNEL_ID = "downloads"
        const val NOTIF_ID = 4301
        private const val WAKE_TAG = "dazed:downloads"

        /// Частичный wake lock держится не дольше 6 часов: службы dataSync
        /// на Android 14+ и так ограничены этим окном, а таймаут защищает
        /// от утечки при сбое остановки службы.
        private const val WAKE_TIMEOUT_MS = 6L * 60 * 60 * 1000

        @Volatile
        var isRunning: Boolean = false
            private set

        /// Канал создаётся заранее: startForeground требует существующий
        /// канал к моменту показа уведомления. Тот же id, что использует
        /// MainActivity для уведомлений о завершении.
        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = NotificationManagerCompat.from(context)
                if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                    manager.createNotificationChannel(
                        NotificationChannel(
                            CHANNEL_ID,
                            "Загрузки",
                            NotificationManager.IMPORTANCE_LOW
                        )
                    )
                }
            }
        }

        /// Обновление постоянного уведомления из Dart (тик прогресса).
        /// Вызывается и когда служба уже снята — тогда это обычное
        /// уведомление в канале загрузок.
        fun update(context: Context, title: String, text: String) {
            try {
                ensureChannel(context)
                val launch = context.packageManager
                    .getLaunchIntentForPackage(context.packageName)
                val pending = PendingIntent.getActivity(
                    context, 0, launch,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                )
                val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                    .setSmallIcon(android.R.drawable.stat_sys_download)
                    .setContentTitle(title)
                    .setContentText(text)
                    .setOngoing(true)
                    .setOnlyAlertOnce(true)
                    .setContentIntent(pending)
                    .build()
                NotificationManagerCompat.from(context).notify(NOTIF_ID, notification)
            } catch (e: Exception) {
                // Разрешение не выдано или уведомления отключены — не критично.
            }
        }
    }
}
