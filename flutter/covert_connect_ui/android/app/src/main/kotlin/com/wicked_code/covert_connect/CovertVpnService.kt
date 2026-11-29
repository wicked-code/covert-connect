package com.wicked_code.covert_connect

import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.SystemClock
import android.util.Log

/** Owns the VPN interface lifetime. Packet processing happens in Rust on the fd returned by [establishTun]. */
class CovertVpnService : VpnService() {
    override fun onCreate() {
        super.onCreate()
        instance = this
        Log.i(TAG, "service created")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_NOT_STICKY

    override fun onRevoke() {
        Log.w(TAG, "VPN revoked")
        super.onRevoke()
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        Log.i(TAG, "service destroyed")
        super.onDestroy()
    }

    fun establishTun(address: String, prefix: Int, dns: String, mtu: Int): Int {
        val tun = Builder()
            .setSession(SESSION_NAME)
            .addAddress(address, prefix)
            .addRoute("0.0.0.0", 0)
            .addDnsServer(dns)
            .setMtu(mtu)
            .setBlocking(false)
            .establish() ?: throw IllegalStateException("VPN is not prepared")
        return tun.detachFd()
    }

    companion object {
        private const val TAG = "CovertVpnService"
        private const val SESSION_NAME = "Covert Connect"
        private const val START_POLL_INTERVAL_MS = 20L

        @Volatile
        var instance: CovertVpnService? = null
            private set

        /** Starts the service if needed and waits until it is created. Must not be called on the main thread. */
        fun start(context: Context, timeoutMs: Long): CovertVpnService {
            instance?.let { return it }
            context.startService(Intent(context, CovertVpnService::class.java))

            val deadline = SystemClock.elapsedRealtime() + timeoutMs
            while (SystemClock.elapsedRealtime() < deadline) {
                instance?.let { return it }
                Thread.sleep(START_POLL_INTERVAL_MS)
            }
            throw IllegalStateException("VPN service didn't start in $timeoutMs ms")
        }
    }
}
