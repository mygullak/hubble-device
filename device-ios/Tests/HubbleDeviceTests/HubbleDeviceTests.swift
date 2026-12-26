import XCTest

@testable import HubbleDevice

private let minute = 60.0

/// Stands in for our config, the vendor, the clock and the log.
private final class World: @unchecked Sendable {
    let lock = NSLock()
    var config = DeviceConfig(enabled: true, publicKey: "key-1", cacheMinutes: 10)
    var configError: Error?
    var vendorError: Error?
    var vendorToken: String?
    var vendorDelay: UInt64 = 0
    var vendorTakes: TimeInterval = 0
    var time = Date(timeIntervalSince1970: 1_000_000)
    var configCalls: [(String, HubbleDevice.Environment)] = []
    var vendorKeys: [String] = []
    var logs: [String] = []
    let storage: UserDefaults

    init() {
        let name = "hubble-device-tests-\(UUID().uuidString)"
        storage = UserDefaults(suiteName: name)!
        storage.removePersistentDomain(forName: name)
    }

    func start() -> DeviceTokens {
        DeviceTokens(
            fetchConfig: { id, environment in
                try self.lock.withLock {
                    self.configCalls.append((id, environment))
                    if let error = self.configError { throw error }
                    return self.config
                }
            },
            getToken: { key in
                let (count, delay) = self.lock.withLock { () -> (Int, UInt64) in
                    self.vendorKeys.append(key)
                    return (self.vendorKeys.count, self.vendorDelay)
                }
                if delay > 0 { try await Task.sleep(nanoseconds: delay) }
                return try self.lock.withLock {
                    self.time += self.vendorTakes
                    if let error = self.vendorError { throw error }
                    return self.vendorToken ?? "token-\(count)"
                }
            },
            storage: storage,
            log: { line in self.lock.withLock { self.logs.append(line) } },
            now: { self.lock.withLock { self.time } }
        )
    }
}

final class HubbleDeviceTests: XCTestCase {
    private var world: World!
    private var device: DeviceTokens!

    override func setUp() {
        world = World()
        device = world.start()
    }

    private func expectNoToken(_ reason: String, line: UInt = #line) async {
        let token = await device.getDeviceToken()
        XCTAssertNil(token, line: line)
        XCTAssertEqual(world.logs.last, "no device token: \(reason)", line: line)
    }

    private func expectToken(_ expected: String, line: UInt = #line) async {
        let token = await device.getDeviceToken()
        XCTAssertEqual(token, expected, line: line)
    }

    // 1
    func testFlagOffOrNoKeyNeverCallsTheVendor() async {
        device.configure(clientId: "zet", environment: .prod)
        world.config = DeviceConfig(enabled: false, publicKey: "key-1", cacheMinutes: 10)
        await expectNoToken("the device check is off for this client")
        world.config = DeviceConfig(enabled: true, publicKey: nil, cacheMinutes: 10)
        await expectNoToken("no key is set for this platform")
        XCTAssertEqual(world.vendorKeys, [])
    }

    // 2
    func testAsksOurConfigThenTheVendor() async {
        device.configure(clientId: "zet", environment: .dev)
        XCTAssertEqual(world.configCalls.count, 0)
        await expectToken("token-1")
        XCTAssertEqual(world.configCalls.first?.0, "zet")
        XCTAssertEqual(world.configCalls.first?.1, .dev)
        XCTAssertEqual(world.vendorKeys, ["key-1"])
        XCTAssertEqual(world.logs, [])
    }

    // 3
    func testOneVendorCallForCallsAtOnceAndForALaterOne() async {
        world.vendorDelay = 20_000_000
        device.configure(clientId: "zet", environment: .prod)
        let device = self.device!
        async let first = device.getDeviceToken()
        async let second = device.getDeviceToken()
        let both = await [first, second]
        XCTAssertEqual(both, ["token-1", "token-1"])
        world.time += 10 * minute - 1
        await expectToken("token-1")
        XCTAssertEqual(world.configCalls.count, 1)
    }

    // 4
    func testANewTokenAtTheCacheTimeReadsTheConfigAgain() async {
        world.config = DeviceConfig(enabled: true, publicKey: "key-1", cacheMinutes: 4)
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        world.time += 4 * minute - 1
        await expectToken("token-1")
        world.time += 1
        await expectToken("token-2")
        world.config = DeviceConfig(enabled: false, publicKey: "key-1", cacheMinutes: 4)
        world.time += 4 * minute
        await expectNoToken("the device check is off for this client")
    }

    func testTheAgeCountsFromBeforeTheVendorIsCalled() async {
        world.vendorTakes = 9
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        world.time += 10 * minute - 9
        await expectToken("token-2")
    }

    func testAClockMovedBackDoesNotKeepAnOldToken() async {
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        world.time -= 1
        await expectToken("token-2")
    }

    // 5
    func testClearOrAnotherClientOrEnvironmentDropsTheToken() async {
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        device.clear()
        await expectToken("token-2")
        device.configure(clientId: "other", environment: .prod)
        await expectToken("token-3")
        device.configure(clientId: "other", environment: .dev)
        await expectToken("token-4")
    }

    func testATokenOnItsWayWhenClearIsCalledIsNotKept() async {
        world.vendorDelay = 50_000_000
        device.configure(clientId: "zet", environment: .prod)
        let device = self.device!
        let late = Task { await device.getDeviceToken() }
        while world.lock.withLock({ world.vendorKeys.isEmpty }) { await Task.yield() }
        device.clear()
        await expectToken("token-2")
        let lateToken = await late.value
        XCTAssertEqual(lateToken, "token-1")
        await expectToken("token-2")
    }

    // 6
    func testFailuresGiveNilSayWhyAndTheNextCallTriesAgain() async {
        await expectNoToken("configure was not called")
        device.configure(clientId: " ", environment: .prod)
        XCTAssertEqual(world.logs.last, "configure was called without a client id")
        device.configure(clientId: "zet", environment: .prod)
        world.configError = ReasonError(reason: "the client config answered 500")
        await expectNoToken("the client config answered 500")
        world.configError = nil
        world.vendorError = URLError(.badURL)
        await expectNoToken("the device signal failed")
        world.vendorError = nil
        world.vendorToken = ""
        await expectNoToken("the device signal came back empty")
        world.vendorToken = nil
        await expectToken("token-3")
    }

    func testReadingTheConfigAnswer() throws {
        func read(_ json: String, _ status: Int = 200) throws -> DeviceConfig {
            let response = HTTPURLResponse(
                url: URL(string: "https://x")!, statusCode: status, httpVersion: nil, headerFields: nil)
            return try DeviceConfigClient.read(Data(json.utf8), response, nil)
        }
        XCTAssertEqual(
            try read(#"{"device_token_enabled":true,"devicePublicKey":"k","deviceTokenCacheMinutes":7}"#),
            DeviceConfig(enabled: true, publicKey: "k", cacheMinutes: 7))
        // a missing cache time is 10 minutes
        XCTAssertEqual(
            try read(#"{"device_token_enabled":false,"devicePublicKey":null}"#),
            DeviceConfig(enabled: false, publicKey: nil, cacheMinutes: 10))
        for (json, status, reason) in [
            ("{}", 500, "the client config answered 500"), ("oops", 200, "the client config could not be read"),
        ] {
            XCTAssertThrowsError(try read(json, status)) { XCTAssertEqual(($0 as? ReasonError)?.reason, reason) }
        }
        XCTAssertThrowsError(try DeviceConfigClient.read(nil, nil, URLError(.timedOut))) {
            XCTAssertEqual(($0 as? ReasonError)?.reason, "the client config took over 5 seconds")
        }
    }

    // 7
    func testNoVendorNameInWhatIsKept() async {
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        XCTAssertNotNil(world.storage.data(forKey: "hubble_device_token_v1"))
    }

    // 9
    func testDevAndProdAddresses() {
        let dev = DeviceConfigClient.request(clientId: "zet", environment: .dev)
        XCTAssertEqual(dev.url?.absoluteString, "https://api.dev.myhubble.money/v1/client/config/minimal")
        XCTAssertEqual(dev.value(forHTTPHeaderField: "X-CLIENT-ID"), "zet")
        XCTAssertEqual(dev.value(forHTTPHeaderField: "X-PLATFORM"), "IOS")
        let prod = DeviceConfigClient.request(clientId: "zet", environment: .prod)
        XCTAssertEqual(prod.url?.host, "api.myhubble.money")
    }

    func testARestartKeepsTheToken() async {
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
        device = world.start()
        device.configure(clientId: "zet", environment: .prod)
        await expectToken("token-1")
    }
}
