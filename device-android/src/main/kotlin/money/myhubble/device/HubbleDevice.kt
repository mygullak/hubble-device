package money.myhubble.device

import android.content.Context
import android.util.Log

/** Gives your app a device token to send with a Hubble claim. */
object HubbleDevice {
    enum class Environment { DEV, PROD }

    @Volatile private var tokens: DeviceTokens? = null

    /** Call once, when the app starts. */
    @JvmStatic
    @JvmOverloads
    fun init(context: Context, clientId: String, environment: Environment = Environment.PROD) {
        val current =
            tokens
                ?: synchronized(this) {
                    tokens ?: create(context.applicationContext).also { tokens = it }
                }
        current.init(clientId, environment)
    }

    /** Call when the user taps claim. Null when there is no token; the reason is logged. */
    suspend fun getDeviceToken(): String? {
        val current = tokens
        if (current == null) {
            log("no device token: init was not called")
            return null
        }
        return current.getDeviceToken()
    }

    /** Drops the token that is kept. */
    @JvmStatic
    fun clear() {
        tokens?.clear()
    }

    private fun create(context: Context): DeviceTokens {
        val signals = DeviceSignalProvider(context)
        return DeviceTokens(
            fetchConfig = DeviceConfigClient::fetch,
            getToken = signals::getToken,
            storage = PreferencesStorage(context),
            log = ::log,
        )
    }

    private fun log(message: String) {
        Log.w("HubbleDevice", message)
    }
}

/** An error whose text is ours, so it is safe to log as it is. */
internal class ReasonException(val reason: String) : Exception(reason)
