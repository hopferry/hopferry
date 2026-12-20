package org.hopferry.hopferry

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper

// Reports whether the phone's current connection is working Wi-Fi or cable
// internet. Mobile data and metered Wi-Fi, such as many hotspots, don't count.
object Internet {
    private val main = Handler(Looper.getMainLooper())
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var release: Runnable? = null

    fun watch(context: Context, on: Boolean, report: (Boolean) -> Unit) {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        callback?.let(manager::unregisterNetworkCallback)
        callback = null
        if (!on) {
            loosen(manager)
            return
        }
        val watcher = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, found: NetworkCapabilities) {
                val allowed = allowed(manager, found)
                if (allowed) {
                    // Holds new connections to this network, so none can slip
                    // onto mobile data while the phone is switching over.
                    release?.let(main::removeCallbacks)
                    release = null
                    manager.bindProcessToNetwork(network)
                } else {
                    loosen(manager)
                }
                report(allowed)
            }

            override fun onLost(network: Network) {
                loosen(manager)
                report(false)
            }
        }
        callback = watcher
        manager.registerDefaultNetworkCallback(watcher, main)
    }

    // Waits until relay connections have had time to close.
    private fun loosen(manager: ConnectivityManager) {
        if (release != null) return
        release = Runnable {
            release = null
            manager.bindProcessToNetwork(null)
        }.also { main.postDelayed(it, 3000) }
    }

    @Suppress("DEPRECATION")
    private fun allowed(manager: ConnectivityManager, found: NetworkCapabilities): Boolean {
        val home = found.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            found.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        if (!home || found.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
            !found.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
            !found.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        ) return false
        if (found.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)) return true
        // A VPN usually calls itself metered. Look at the Wi-Fi beneath it.
        return found.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
            manager.allNetworks.mapNotNull(manager::getNetworkCapabilities).any {
                !it.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                    !it.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) &&
                    it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            }
    }
}
