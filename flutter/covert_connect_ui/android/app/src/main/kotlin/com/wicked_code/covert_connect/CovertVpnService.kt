package com.wicked_code.covert_connect

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.net.VpnService
import android.os.Build
import android.os.SystemClock
import android.util.Log

/**
 * Owns the VPN interface lifetime. Packet processing happens in Rust on the fd returned by [establishTun].
 * Runs as a foreground service from the first VPN start until the client is switched off.
 */
class CovertVpnService : VpnService() {
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                startForegroundWithNotification()
                instance = this
                Log.i(TAG, "service started")
            }
            ACTION_DISCONNECT -> VpnBridge.nativeSwitchOff("disconnected from the notification")
            else -> Log.w(TAG, "ignored start command ${intent?.action}")
        }
        return START_NOT_STICKY
    }

    override fun onRevoke() {
        Log.w(TAG, "VPN revoked")
        VpnBridge.nativeSwitchOff("VPN revoked by the system")
        super.onRevoke()
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        Log.i(TAG, "service destroyed")
        super.onDestroy()
    }

    /** [apps] are the packages allowed into the VPN, null = all apps. */
    fun establishTun(address: String, prefix: Int, dns: String, mtu: Int, apps: List<String>?): Int {
        val builder = Builder()
            .setSession(SESSION_NAME)
            .addAddress(address, prefix)
            .addRoute("0.0.0.0", 0)
            .addDnsServer(dns)
            .setMtu(mtu)
            .setBlocking(false)
        // our app always stays inside the VPN: that's the tested setup for the DNS server and NAT listeners on the TUN address
        apps?.plus(packageName)?.toSet()?.forEach { app ->
            try {
                builder.addAllowedApplication(app)
            } catch (e: PackageManager.NameNotFoundException) {
                Log.w(TAG, "app $app is not installed, skipped")
            }
        }
        val tun = builder.establish() ?: throw IllegalStateException("VPN is not prepared")
        return tun.detachFd()
    }

    /** Stops the service and removes its notification. */
    fun stop() {
        if (instance === this) instance = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** Re-posts the notification, which isn't shown if it was posted before the notification permission was granted. */
    fun refreshNotification() {
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification())
    }

    private fun startForegroundWithNotification() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "VPN status", NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
            }
        )

        val openApp = PendingIntent.getActivity(
            this,
            0,
            packageManager.getLaunchIntentForPackage(packageName),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val disconnect = PendingIntent.getService(
            this,
            0,
            Intent(this, CovertVpnService::class.java).setAction(ACTION_DISCONNECT),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val icon = Icon.createWithResource(this, R.drawable.ic_launcher_monochrome)

        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(icon)
            .setContentTitle(SESSION_NAME)
            .setContentText("VPN is on")
            .setContentIntent(openApp)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .addAction(Notification.Action.Builder(icon, "Disconnect", disconnect).build())
            .build()
    }

    companion object {
        private const val TAG = "CovertVpnService"
        private const val SESSION_NAME = "Covert Connect"
        private const val CHANNEL_ID = "vpn_status"
        private const val NOTIFICATION_ID = 1
        private const val ACTION_START = "com.wicked_code.covert_connect.START"
        private const val ACTION_DISCONNECT = "com.wicked_code.covert_connect.DISCONNECT"
        private const val START_POLL_INTERVAL_MS = 20L

        @Volatile
        var instance: CovertVpnService? = null
            private set

        /** Starts the service if needed and waits until it runs in the foreground. Must not be called on the main thread. */
        fun start(context: Context, timeoutMs: Long): CovertVpnService {
            instance?.let { return it }
            context.startForegroundService(Intent(context, CovertVpnService::class.java).setAction(ACTION_START))

            val deadline = SystemClock.elapsedRealtime() + timeoutMs
            while (SystemClock.elapsedRealtime() < deadline) {
                instance?.let { return it }
                Thread.sleep(START_POLL_INTERVAL_MS)
            }
            throw IllegalStateException("VPN service didn't start in $timeoutMs ms")
        }
    }
}
