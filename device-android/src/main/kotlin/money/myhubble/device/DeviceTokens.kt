package money.myhubble.device

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.withTimeoutOrNull
import money.myhubble.device.HubbleDevice.Environment

internal interface TokenStorage {
    fun read(): KeptToken?

    fun write(token: KeptToken)

    fun remove()
}

internal data class KeptToken(
    val clientId: String,
    val environment: Environment,
    val token: String,
    val createdAtMs: Long,
    val expiresAtMs: Long,
)

/** Keeps a token while it is young enough, and gets a new one when it is not. */
internal class DeviceTokens(
    private val fetchConfig: suspend (String, Environment) -> DeviceConfig,
    private val getToken: suspend (String) -> String,
    private val storage: TokenStorage,
    private val log: (String) -> Unit,
    private val now: () -> Long = System::currentTimeMillis,
    dispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    private data class Client(val clientId: String, val environment: Environment)

    // its own scope: a screen that closes must not stop a request another caller waits for
    private val scope = CoroutineScope(SupervisorJob() + dispatcher)

    // everything below is read and written under this object's lock
    private var client: Client? = null
    private var kept: KeptToken? = null
    private var running: Deferred<String?>? = null
    // goes up on every drop, so a request already on its way knows its token is no longer wanted
    private var generation = 0

    @Synchronized
    fun init(clientId: String, environment: Environment) {
        if (clientId.isBlank()) return log("init was called without a client id")
        val next = Client(clientId, environment)
        if (client != null && client != next) clear()
        client = next
    }

    @Synchronized
    fun clear() {
        generation++
        kept = null
        running = null
        runCatching { storage.remove() }
    }

    suspend fun getDeviceToken(): String? {
        // storage is read from disk the first time, so not on the caller's thread
        return scope.async { keptOrRunning() }.await().let { (token, request) ->
            token ?: request?.await()
        }
    }

    @Synchronized
    private fun keptOrRunning(): Pair<String?, Deferred<String?>?> {
        val client = client ?: return noToken("init was not called") to null
        readKept(client)?.let { return it to null }
        val started = generation
        val request =
            running
                ?: scope
                    .async(start = CoroutineStart.LAZY) { request(client, started) }
                    .also { running = it }
        return null to request
    }

    private suspend fun request(client: Client, started: Int): String? {
        val entry =
            try {
                newToken(client)
            } catch (exception: ReasonException) {
                noToken(exception.reason)
                null
            } catch (exception: Exception) {
                noToken("the device signal failed (${exception.javaClass.simpleName})")
                null
            }
        synchronized(this) {
            if (generation == started) {
                running = null
                if (entry != null) {
                    kept = entry
                    runCatching { storage.write(entry) }
                }
            }
        }
        return entry?.token
    }

    private suspend fun newToken(client: Client): KeptToken {
        val config =
            within(CONFIG_TIMEOUT_MS, "the client config") {
                fetchConfig(client.clientId, client.environment)
            }
        if (!config.enabled) throw ReasonException("the device check is off for this client")
        val key = config.publicKey ?: throw ReasonException("no key is set for this platform")

        val createdAtMs = now()
        val token = within(SIGNAL_TIMEOUT_MS, "the device signal") { getToken(key) }
        if (token.isBlank()) throw ReasonException("the device signal came back empty")
        return KeptToken(
            client.clientId,
            client.environment,
            token,
            createdAtMs,
            createdAtMs + config.cacheMinutes * 60_000L,
        )
    }

    /** Stops waiting on time even when the work itself cannot be stopped, such as a socket read. */
    private suspend fun <T : Any> within(limitMs: Long, what: String, work: suspend () -> T): T {
        val job = scope.async { work() }
        return withTimeoutOrNull(limitMs) { job.await() }
            ?: run {
                job.cancel()
                throw ReasonException("$what took over ${limitMs / 1000} seconds")
            }
    }

    private fun readKept(client: Client): String? {
        val entry = kept ?: runCatching { storage.read() }.getOrNull() ?: return null
        val time = now()
        val usable =
            entry.clientId == client.clientId &&
                entry.environment == client.environment &&
                // a clock that was moved back must not make an old token look new
                time >= entry.createdAtMs &&
                time < entry.expiresAtMs
        if (!usable) return null
        kept = entry
        return entry.token
    }

    private fun noToken(reason: String): String? {
        log("no device token: $reason")
        return null
    }

    companion object {
        const val CONFIG_TIMEOUT_MS = 5_000L
        const val SIGNAL_TIMEOUT_MS = 10_000L
    }
}
