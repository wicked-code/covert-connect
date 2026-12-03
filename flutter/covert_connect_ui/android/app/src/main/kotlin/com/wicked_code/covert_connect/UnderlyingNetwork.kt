package com.wicked_code.covert_connect

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.util.Log

/**
 * Tracks the system default network underneath our VPN and its DNS servers.
 * While the VPN is up, the app's own default network is the VPN, so a NOT_VPN request is used instead.
 */
object UnderlyingNetwork {
    private const val TAG = "CovertUnderlyingNet"

    private class Snapshot(val network: Network, val dnsServers: List<String>)

    @Volatile
    private var current: Snapshot? = null

    /** DNS servers of the current underlying network, or null when there is no network. */
    val dnsServers: List<String>?
        get() = current?.dnsServers

    fun start(context: Context) {
        val cm = context.getSystemService(ConnectivityManager::class.java)

        // callbacks arrive asynchronously; at process start our VPN isn't up, so the active network can be used right away
        cm.activeNetwork?.let { network ->
            if (cm.getNetworkCapabilities(network)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) == true) {
                cm.getLinkProperties(network)?.let { update(network, it) }
            }
        }

        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        // unlike registerNetworkCallback, a request reports only the best matching network, i.e. the system default one
        cm.requestNetwork(request, object : ConnectivityManager.NetworkCallback() {
            // always follows onAvailable, and is called again when DNS servers change
            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                update(network, linkProperties)
            }

            override fun onLost(network: Network) {
                if (current?.network == network) {
                    current = null
                    Log.i(TAG, "network $network lost")
                }
            }
        })
    }

    private fun update(network: Network, linkProperties: LinkProperties) {
        // link-local servers need a scope id, which an IP address can't carry on the Rust side
        val dns = linkProperties.dnsServers
            .filterNot { it.isLinkLocalAddress }
            .mapNotNull { it.hostAddress }
        val previous = current
        if (previous?.network != network || previous.dnsServers != dns) {
            Log.i(TAG, "network $network (${linkProperties.interfaceName}), dns $dns")
        }
        current = Snapshot(network, dns)
    }
}
