package com.wicked_code.covert_connect

import android.content.Context
import android.net.VpnService
import android.util.Log
import androidx.annotation.Keep

/**
 * Entry points called from Rust over JNI (see rust/src/android.rs).
 * Method names and signatures must match the Rust side.
 */
@Keep
object VpnBridge {
    private const val TAG = "CovertVpnBridge"
    private const val SERVICE_START_TIMEOUT_MS = 10_000L

    @Volatile
    private var appContext: Context? = null

    /** Loads the Rust library through JNI. Must be called before Dart starts using it. */
    @Synchronized
    fun init(context: Context) {
        if (appContext != null) return
        appContext = context.applicationContext
        UnderlyingNetwork.start(context.applicationContext)
        System.loadLibrary("rust_lib_covert_connect")
    }

    @JvmStatic
    fun appDir(): String = context().filesDir.absolutePath

    /** DNS servers of the network underneath the VPN joined with ',', or null when there is no network. */
    @JvmStatic
    fun dnsServers(): String? = UnderlyingNetwork.dnsServers?.joinToString(",")

    @JvmStatic
    fun protect(fd: Int): Boolean {
        // without the VPN service there is no VPN interface the socket could loop into
        val service = CovertVpnService.instance ?: return true
        return service.protect(fd)
    }

    /** Establishes the VPN interface and returns its fd, the caller takes ownership. */
    @JvmStatic
    fun openTun(address: String, prefix: Int, dns: String, mtu: Int): Int {
        val context = context()
        check(VpnService.prepare(context) == null) { "VPN permission is not granted" }
        val service = CovertVpnService.start(context, SERVICE_START_TIMEOUT_MS)
        val fd = service.establishTun(address, prefix, dns, mtu)
        Log.i(TAG, "VPN established: $address/$prefix, dns $dns, mtu $mtu, fd $fd")
        return fd
    }

    @JvmStatic
    fun closeTun() {
        CovertVpnService.instance?.stopSelf()
    }

    private fun context(): Context = checkNotNull(appContext) { "VpnBridge is not initialized" }
}
