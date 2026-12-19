package com.ogneliss.mail

// Свои события сети (2.7.16, разбор работы в фоне 06.12.2026,
// docs/plan/BACKGROUND_REVIEW_2026-12.md, этап B1). connectivity_plus
// сообщает только тип сети — не видно смены одной Wi-Fi на другую, нового
// адреса у оператора, «подключено, но интернета нет» (белый список, страница
// входа в кафе) и «сеть закрыта приложению» (экономия трафика, Doze). Всё
// это — штатный обратный вызов сети по умолчанию, без новых библиотек.
//
// В Dart уходит только то, что нужно почте: идентификатор сети, «интернет
// проверен», страница входа, сеть закрыта приложению, тип и счётчик смены
// адресов. Сами адреса — нет (личные данные, а в журнал они не нужны).

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object NetworkWatch {
    private const val CHANNEL = "ogneliss/network"

    /** Пауза перед отправкой в Dart: при смене сети события идут пачкой. */
    private const val SETTLE_MS = 700L

    @Volatile
    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())
    private var callback: ConnectivityManager.NetworkCallback? = null

    // Состояние сети по умолчанию; меняется только в главном потоке.
    private var net: Network? = null
    private var validated = false
    private var captive = false
    private var blocked = false
    private var transport = ""
    private var addrs: Set<String> = emptySet()
    private var addrEpoch = 0
    private var lastSent: Map<String, Any>? = null

    private val emitTask = Runnable { emit() }

    fun register(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        val ch = MethodChannel(messenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(start(app))
                "snapshot" -> result.success(snapshot())
                else -> result.notImplemented()
            }
        }
    }

    /** Движок уничтожен — события некому отдавать. */
    fun detach(context: Context) {
        channel = null
        val cb = callback ?: return
        callback = null
        try {
            val cm = context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            cm.unregisterNetworkCallback(cb)
        } catch (e: Exception) {
        }
    }

    private fun start(context: Context): Map<String, Any>? {
        if (callback != null) return snapshot()
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return null
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                main.post {
                    adopt(network)
                    schedule()
                }
            }

            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                main.post {
                    adopt(network)
                    validated = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                    captive = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)
                    transport = transportOf(caps)
                    schedule()
                }
            }

            override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) {
                val now = lp.linkAddresses.mapNotNull { it.address?.hostAddress }.toSet()
                main.post {
                    adopt(network)
                    // Адрес пропал — соединения на нём мертвы. Новый адрес
                    // рядом со старыми (временные адреса IPv6) — не повод.
                    if (addrs.isNotEmpty() && !now.containsAll(addrs)) addrEpoch++
                    addrs = now
                    schedule()
                }
            }

            override fun onBlockedStatusChanged(network: Network, isBlocked: Boolean) {
                main.post {
                    adopt(network)
                    blocked = isBlocked
                    schedule()
                }
            }

            override fun onLost(network: Network) {
                main.post {
                    if (network == net) {
                        net = null
                        validated = false
                        captive = false
                        blocked = false
                        transport = ""
                        addrs = emptySet()
                        schedule()
                    }
                }
            }
        }
        return try {
            cm.registerDefaultNetworkCallback(cb)
            callback = cb
            // Сеть по умолчанию — сразу, не ждать первого обратного вызова
            // (19.12.2026, журнал владельца: после каждого запуска «Сеть: нет
            // сети», через 0,7 с «другая — Wi-Fi», и через 5 с «соединения
            // закрыты — другая сеть, связь восстановлена»: только что
            // открытые соединения рвались, push перезапускался, «Входящие»
            // проверялись ещё раз). Обратный вызов приходит позже, через
            // главный поток, а ответ уходил раньше — с пустым состоянием.
            seed(cm)
            snapshot().also { lastSent = it }
        } catch (e: Exception) {
            null
        }
    }

    /** Текущая сеть по умолчанию — до первого обратного вызова. */
    private fun seed(cm: ConnectivityManager) {
        if (net != null) return
        try {
            val n = cm.activeNetwork ?: return
            val caps = cm.getNetworkCapabilities(n) ?: return
            net = n
            validated = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            captive = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)
            transport = transportOf(caps)
            addrs = cm.getLinkProperties(n)?.linkAddresses?.mapNotNull { it.address?.hostAddress }?.toSet()
                ?: emptySet()
        } catch (e: Exception) {
            // Нет — состояние придёт с обратным вызовом, как раньше.
        }
    }

    /** Другая сеть по умолчанию — её признаки заново. */
    private fun adopt(network: Network) {
        if (network == net) return
        net = network
        validated = false
        captive = false
        blocked = false
        transport = ""
        addrs = emptySet()
    }

    private fun transportOf(caps: NetworkCapabilities): String = when {
        caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
        else -> "other"
    }

    private fun snapshot(): Map<String, Any> = mapOf(
        "id" to (net?.networkHandle ?: 0L),
        "validated" to validated,
        "captive" to captive,
        "blocked" to blocked,
        "transport" to transport,
        "addrEpoch" to addrEpoch,
    )

    private fun schedule() {
        main.removeCallbacks(emitTask)
        main.postDelayed(emitTask, SETTLE_MS)
    }

    private fun emit() {
        val s = snapshot()
        if (s == lastSent) return
        val ch = channel ?: return
        lastSent = s
        try {
            ch.invokeMethod("network", s)
        } catch (e: Exception) {
        }
    }
}
