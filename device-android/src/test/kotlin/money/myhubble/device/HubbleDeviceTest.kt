package money.myhubble.device

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import money.myhubble.device.HubbleDevice.Environment
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

private const val MINUTE = 60_000L

@OptIn(ExperimentalCoroutinesApi::class)
class HubbleDeviceTest {
    private var config = DeviceConfig(true, "key-1", 10)
    private var fetch: suspend () -> DeviceConfig = { config }
    private var vendor: suspend (Int) -> String = { "token-$it" }
    private var clockShift = 0L
    private val configCalls = mutableListOf<Pair<String, Environment>>()
    private val vendorKeys = mutableListOf<String>()
    private val logs = mutableListOf<String>()
    private var stored: String? = null

    private val storage =
        object : TokenStorage {
            override fun read() = stored?.let(PreferencesStorage::fromJson)

            override fun write(token: KeptToken) {
                stored = PreferencesStorage.toJson(token)
            }

            override fun remove() {
                stored = null
            }
        }

    private fun TestScope.start() =
        DeviceTokens(
            fetchConfig = { id, environment ->
                configCalls += id to environment
                fetch()
            },
            getToken = { key ->
                vendorKeys += key
                vendor(vendorKeys.size)
            },
            storage = storage,
            log = { logs += it },
            now = { 1_000_000 + currentTime + clockShift },
            dispatcher = StandardTestDispatcher(testScheduler),
        )

    private suspend fun DeviceTokens.expectNoToken(reason: String) {
        assertNull(getDeviceToken())
        assertEquals("no device token: $reason", logs.last())
    }

    // 1
    @Test
    fun `flag off or no key never calls the vendor`() = runTest {
        val device = start().apply { init("zet", Environment.PROD) }
        config = DeviceConfig(false, "key-1", 10)
        device.expectNoToken("the device check is off for this client")
        config = DeviceConfig(true, null, 10)
        device.expectNoToken("no key is set for this platform")
        assertEquals(emptyList<String>(), vendorKeys)
    }

    // 2
    @Test
    fun `asks our config, then the vendor`() = runTest {
        val device = start().apply { init("zet", Environment.DEV) }
        runCurrent()
        assertEquals(0, configCalls.size)
        assertEquals("token-1", device.getDeviceToken())
        assertEquals(listOf("zet" to Environment.DEV), configCalls)
        assertEquals(listOf("key-1"), vendorKeys)
        assertEquals(emptyList<String>(), logs)
    }

    // 3
    @Test
    fun `one vendor call for calls at once and for a later one`() = runTest {
        vendor = { delay(100); "token-$it" }
        val device = start().apply { init("zet", Environment.PROD) }
        val first = async { device.getDeviceToken() }
        val second = async { device.getDeviceToken() }
        assertEquals("token-1" to "token-1", first.await() to second.await())
        clockShift = 10 * MINUTE - 101
        assertEquals("token-1", device.getDeviceToken())
        assertEquals(1, configCalls.size)
    }

    @Test
    fun `a caller that goes away does not stop the others`() = runTest {
        vendor = { delay(100); "token-$it" }
        val device = start().apply { init("zet", Environment.PROD) }
        val first = async { device.getDeviceToken() }
        val second = async { device.getDeviceToken() }
        runCurrent()
        first.cancel()
        assertEquals("token-1", second.await())
    }

    // 4
    @Test
    fun `a new token at the cache time, with the config read again`() = runTest {
        config = DeviceConfig(true, "key-1", 4)
        val device = start().apply { init("zet", Environment.PROD) }
        assertEquals("token-1", device.getDeviceToken())
        clockShift = 4 * MINUTE - 1
        assertEquals("token-1", device.getDeviceToken())
        clockShift = 4 * MINUTE
        assertEquals("token-2", device.getDeviceToken())
        config = DeviceConfig(false, "key-1", 4)
        clockShift = 8 * MINUTE
        device.expectNoToken("the device check is off for this client")
    }

    @Test
    fun `the age counts from before the vendor is called, and a clock moved back drops it`() = runTest {
        vendor = { delay(9_000); "token-$it" }
        val device = start().apply { init("zet", Environment.PROD) }
        assertEquals("token-1", device.getDeviceToken())
        clockShift = 10 * MINUTE - 9_000
        assertEquals("token-2", device.getDeviceToken())
        clockShift = 0
        assertEquals("token-3", device.getDeviceToken())
    }

    // 5
    @Test
    fun `clear, another client or another environment drops the token`() = runTest {
        val device = start().apply { init("zet", Environment.PROD) }
        assertEquals("token-1", device.getDeviceToken())
        device.init("zet", Environment.PROD)
        assertEquals("token-1", device.getDeviceToken())
        device.clear()
        assertEquals("token-2", device.getDeviceToken())
        device.init("other", Environment.PROD)
        assertEquals("token-3", device.getDeviceToken())
        device.init("other", Environment.DEV)
        assertEquals("token-4", device.getDeviceToken())
    }

    @Test
    fun `a token on its way when clear is called is not kept`() = runTest {
        vendor = { delay(1_000); "token-$it" }
        val device = start().apply { init("zet", Environment.PROD) }
        val late = async { device.getDeviceToken() }
        delay(500)
        device.clear()
        assertEquals("token-2", device.getDeviceToken())
        assertEquals("token-1", late.await())
        assertEquals("token-2", device.getDeviceToken())
    }

    // 6
    @Test
    fun `failures give null, say why, and the next call tries again`() = runTest {
        val device = start()
        device.expectNoToken("init was not called")
        device.init(" ", Environment.PROD)
        assertEquals("init was called without a client id", logs.last())
        device.init("zet", Environment.PROD)
        fetch = { throw ReasonException("the client config answered 500") }
        device.expectNoToken("the client config answered 500")
        fetch = { awaitCancellation() }
        device.expectNoToken("the client config took over 5 seconds")
        fetch = { config }
        vendor = { throw IllegalStateException("key-1 is wrong") }
        device.expectNoToken("the device signal failed (IllegalStateException)")
        vendor = { awaitCancellation() }
        device.expectNoToken("the device signal took over 10 seconds")
        vendor = { "" }
        device.expectNoToken("the device signal came back empty")
        vendor = { "token-$it" }
        assertEquals("token-4", device.getDeviceToken())
    }

    @Test
    fun `reads the config over http`() {
        val server = MockWebServer()
        val address = server.url("/").toString()
        fun answer(body: String, status: Int = 200) =
            server.enqueue(MockResponse().setResponseCode(status).setBody(body))
        fun read() = DeviceConfigClient.read(address, "zet")
        fun failure() = assertThrows(ReasonException::class.java) { read() }.reason

        answer("""{"device_token_enabled":true,"devicePublicKey":"k","deviceTokenCacheMinutes":7}""")
        assertEquals(DeviceConfig(true, "k", 7), read())
        val request = server.takeRequest()
        assertEquals("zet", request.getHeader("X-CLIENT-ID"))
        assertEquals("ANDROID", request.getHeader("X-PLATFORM"))
        // a missing cache time is 10 minutes
        answer("""{"device_token_enabled":false,"devicePublicKey":null}""")
        assertEquals(DeviceConfig(false, null, 10), read())
        answer("oops")
        assertEquals("the client config could not be read", failure())
        answer("{}", 500)
        assertEquals("the client config answered 500", failure())
        server.shutdown()
        assertEquals("the client config could not be read", failure())
    }

    // 7
    @Test
    fun `no vendor name in the public class or in what is kept`() = runTest {
        start().apply { init("zet", Environment.PROD) }.getDeviceToken()
        val names = HubbleDevice::class.java.methods.map { it.name } + PreferencesStorage.NAME + stored
        assertFalse(names.joinToString().contains(Regex("finger|fpjs", RegexOption.IGNORE_CASE)))
    }

    // 9
    @Test
    fun `dev and prod addresses`() {
        assertEquals(
            "https://api.dev.myhubble.money/v1/client/config/minimal",
            DeviceConfigClient.address(Environment.DEV),
        )
        assertEquals(
            "https://api.myhubble.money/v1/client/config/minimal",
            DeviceConfigClient.address(Environment.PROD),
        )
    }

    @Test
    fun `a restart keeps the token`() = runTest {
        start().apply { init("zet", Environment.PROD) }.getDeviceToken()
        val restarted = start().apply { init("zet", Environment.PROD) }
        assertEquals("token-1", restarted.getDeviceToken())
    }
}
