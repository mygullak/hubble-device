package money.myhubble.device

import android.content.Context
import com.fingerprint.android.Configuration
import com.fingerprint.android.FingerprintFactory
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine

/** Asks the vendor for a new token. */
internal class DeviceSignalProvider(private val context: Context) {

    suspend fun getToken(publicKey: String): String {
        val client =
            FingerprintFactory(context)
                .createInstance(
                    Configuration(
                        apiKey = publicKey,
                        region = Configuration.Region.AP,
                        endpointUrl = "https://metrics.myhubble.money",
                        fallbackEndpointUrls = listOf(Configuration.Region.AP.endpointUrl),
                    )
                )
        return suspendCancellableCoroutine { waiting ->
            client.getVisitorId(
                DeviceTokens.SIGNAL_TIMEOUT_MS.toInt(),
                { response -> if (waiting.isActive) waiting.resume(response.eventId) },
                { error ->
                    // only the kind of error: its text can carry the address, and with it the key
                    val reason = "the device signal failed (${error.javaClass.simpleName})"
                    if (waiting.isActive) waiting.resumeWithException(ReasonException(reason))
                },
            )
        }
    }
}
