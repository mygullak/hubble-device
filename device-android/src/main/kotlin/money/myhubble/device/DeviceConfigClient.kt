package money.myhubble.device

import java.net.HttpURLConnection
import java.net.URL
import money.myhubble.device.HubbleDevice.Environment
import org.json.JSONObject

internal data class DeviceConfig(
    val enabled: Boolean,
    val publicKey: String?,
    val cacheMinutes: Int,
)

/** Reads our client config, which says whether to make a token and with which key. */
internal object DeviceConfigClient {
    private const val DEFAULT_CACHE_MINUTES = 10

    fun fetch(clientId: String, environment: Environment): DeviceConfig =
        read(address(environment), clientId)

    fun address(environment: Environment): String {
        val host = if (environment == Environment.DEV) "api.dev.myhubble.money" else "api.myhubble.money"
        return "https://$host/v1/client/config/minimal"
    }

    fun read(address: String, clientId: String): DeviceConfig {
        val body =
            try {
                val connection = URL(address).openConnection() as HttpURLConnection
                try {
                    connection.connectTimeout = DeviceTokens.CONFIG_TIMEOUT_MS.toInt()
                    connection.readTimeout = DeviceTokens.CONFIG_TIMEOUT_MS.toInt()
                    connection.setRequestProperty("X-CLIENT-ID", clientId)
                    connection.setRequestProperty("X-PLATFORM", "ANDROID")
                    val status = connection.responseCode
                    if (status != 200) throw ReasonException("the client config answered $status")
                    JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
                } finally {
                    connection.disconnect()
                }
            } catch (exception: ReasonException) {
                throw exception
            } catch (_: Exception) {
                throw ReasonException("the client config could not be read")
            }
        return DeviceConfig(
            enabled = body.optBoolean("device_token_enabled"),
            publicKey =
                if (body.isNull("devicePublicKey")) null
                else body.getString("devicePublicKey").ifBlank { null },
            cacheMinutes =
                body.optInt("deviceTokenCacheMinutes").takeIf { it > 0 } ?: DEFAULT_CACHE_MINUTES,
        )
    }
}
