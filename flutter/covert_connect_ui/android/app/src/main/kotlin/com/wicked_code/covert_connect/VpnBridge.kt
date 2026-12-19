package com.wicked_code.covert_connect

import android.content.Context
import android.net.ConnectivityManager
import android.net.VpnService
import android.os.Process
import android.system.OsConstants
import android.util.Log
import androidx.annotation.Keep
import java.net.InetAddress
import java.net.InetSocketAddress

/**
 * JNI bridge with Rust: Rust calls the @JvmStatic methods (crates/sys-net/src/android/vpn_bridge.rs,
 * connectionOwner from crates/sys-process/src/android.rs),
 * the external methods are implemented in Rust (flutter/covert_connect_ui/rust/src/android.rs).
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

    /** Whether the user has allowed this app to run a VPN. The dialog asking for it is shown by [MainActivity]. */
    @JvmStatic
    fun hasConsent(): Boolean = VpnService.prepare(context()) == null

    /** DNS servers of the network underneath the VPN joined with ',', or null when there is no network. */
    @JvmStatic
    fun dnsServers(): String? = UnderlyingNetwork.dnsServers?.joinToString(",")

    /**
     * Package name of the app that owns the connection, "uid N" when the package isn't visible to us,
     * or null when no owner is found. Works only for connections inside our VPN.
     */
    @JvmStatic
    fun connectionOwner(tcp: Boolean, localIp: String, localPort: Int, remoteIp: String, remotePort: Int): String? {
        val connectivity = context().getSystemService(ConnectivityManager::class.java)
        val uid = connectivity.getConnectionOwnerUid(
            if (tcp) OsConstants.IPPROTO_TCP else OsConstants.IPPROTO_UDP,
            InetSocketAddress(InetAddress.getByName(localIp), localPort),
            InetSocketAddress(InetAddress.getByName(remoteIp), remotePort),
        )
        if (uid == Process.INVALID_UID) return null
        return context().packageManager.getPackagesForUid(uid)?.firstOrNull() ?: "uid $uid"
    }

    @JvmStatic
    fun protect(fd: Int): Boolean {
        // without the VPN service there is no VPN interface the socket could loop into
        val service = CovertVpnService.instance ?: return true
        return service.protect(fd)
    }

    /**
     * Establishes the VPN interface and returns its fd, the caller takes ownership.
     * [apps] are the packages allowed into the VPN joined with ',', null = all apps.
     */
    @JvmStatic
    fun openTun(address: String, prefix: Int, dns: String, mtu: Int, apps: String?): Int {
        check(hasConsent()) { "VPN permission is not granted" }
        val allowed = apps?.split(',')?.filter { it.isNotEmpty() }
        val service = CovertVpnService.start(context(), SERVICE_START_TIMEOUT_MS)
        val fd = service.establishTun(address, prefix, dns, mtu, allowed)
        Log.i(TAG, "VPN established: $address/$prefix, dns $dns, mtu $mtu, fd $fd, apps ${allowed ?: "all"}")
        return fd
    }

    /** Stops the VPN service, called when the client is switched off. */
    @JvmStatic
    fun closeTun() {
        CovertVpnService.instance?.stop()
    }

    /** Switches the client off when the VPN is stopped outside the app UI (system revoke, notification). */
    @JvmStatic
    external fun nativeSwitchOff(reason: String)

    @JvmStatic
    external fun nativeNotificationText(): String?

    private fun context(): Context = checkNotNull(appContext) { "VpnBridge is not initialized" }
}
