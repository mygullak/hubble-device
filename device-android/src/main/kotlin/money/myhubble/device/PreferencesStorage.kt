package money.myhubble.device

import android.content.Context
import money.myhubble.device.HubbleDevice.Environment
import org.json.JSONObject

internal class PreferencesStorage(context: Context) : TokenStorage {
    private val preferences by lazy { context.getSharedPreferences(NAME, Context.MODE_PRIVATE) }

    override fun read(): KeptToken? = preferences.getString(NAME, null)?.let(::fromJson)

    override fun write(token: KeptToken) {
        preferences.edit().putString(NAME, toJson(token)).apply()
    }

    override fun remove() {
        preferences.edit().clear().apply()
    }

    companion object {
        const val NAME = "hubble_device_token_v1"

        fun toJson(token: KeptToken): String =
            JSONObject()
                .put("clientId", token.clientId)
                .put("environment", token.environment.name)
                .put("token", token.token)
                .put("createdAtMs", token.createdAtMs)
                .put("expiresAtMs", token.expiresAtMs)
                .toString()

        fun fromJson(text: String): KeptToken =
            JSONObject(text).run {
                KeptToken(
                    getString("clientId"),
                    Environment.valueOf(getString("environment")),
                    getString("token"),
                    getLong("createdAtMs"),
                    getLong("expiresAtMs"),
                )
            }
    }
}
