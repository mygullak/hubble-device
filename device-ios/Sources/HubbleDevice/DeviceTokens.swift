import Foundation

/// Keeps a token while it is young enough, and gets a new one when it is not.
final class DeviceTokens: @unchecked Sendable {
    typealias Environment = HubbleDevice.Environment

    static let storageKey = "hubble_device_token_v1"

    private struct Client: Equatable {
        let clientId: String
        let environment: Environment
    }

    private struct KeptToken: Codable {
        let clientId: String
        let environment: Environment
        let token: String
        let createdAt: Date
        let expiresAt: Date
    }

    private let fetchConfig: @Sendable (String, Environment) async throws -> DeviceConfig
    private let getToken: @Sendable (String) async throws -> String
    private let storage: UserDefaults
    private let log: @Sendable (String) -> Void
    private let now: @Sendable () -> Date

    // everything below is read and written under the lock
    private let lock = NSLock()
    private var client: Client?
    private var kept: KeptToken?
    private var running: Task<String?, Never>?
    // goes up on every drop, so a request already on its way knows its token is no longer wanted
    private var generation = 0

    init(
        fetchConfig: @escaping @Sendable (String, Environment) async throws -> DeviceConfig,
        getToken: @escaping @Sendable (String) async throws -> String,
        storage: UserDefaults,
        log: @escaping @Sendable (String) -> Void,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fetchConfig = fetchConfig
        self.getToken = getToken
        self.storage = storage
        self.log = log
        self.now = now
    }

    func configure(clientId: String, environment: Environment) {
        guard !clientId.trimmingCharacters(in: .whitespaces).isEmpty else {
            return log("configure was called without a client id")
        }
        let next = Client(clientId: clientId, environment: environment)
        lock.withLock {
            if let client, client != next { drop() }
            client = next
        }
    }

    func clear() {
        lock.withLock { drop() }
    }

    func getDeviceToken() async -> String? {
        switch lock.withLock({ nextStep() }) {
        case .notConfigured: return noToken("configure was not called")
        case .kept(let token): return token
        case .wait(let task): return await task.value
        }
    }

    private enum Step {
        case notConfigured
        case kept(String)
        case wait(Task<String?, Never>)
    }

    private func nextStep() -> Step {
        guard let client else { return .notConfigured }
        if let token = readKept(client) { return .kept(token) }
        if let running { return .wait(running) }
        let started = generation
        let task = Task { await self.request(client, generation: started) }
        running = task
        return .wait(task)
    }

    private func request(_ client: Client, generation started: Int) async -> String? {
        var result: KeptToken?
        do {
            let config = try await fetchConfig(client.clientId, client.environment)
            guard config.enabled else { throw ReasonError(reason: "the device check is off for this client") }
            guard let key = config.publicKey else { throw ReasonError(reason: "no key is set for this platform") }

            let createdAt = now()
            let token = try await getToken(key)
            guard !token.isEmpty else { throw ReasonError(reason: "the device signal came back empty") }
            result = KeptToken(
                clientId: client.clientId,
                environment: client.environment,
                token: token,
                createdAt: createdAt,
                expiresAt: createdAt.addingTimeInterval(config.cacheMinutes * 60)
            )
        } catch let error as ReasonError {
            _ = noToken(error.reason)
        } catch {
            _ = noToken("the device signal failed")
        }

        let finished = result
        lock.withLock {
            guard generation == started else { return }
            running = nil
            guard let finished else { return }
            kept = finished
            storage.set(try? JSONEncoder().encode(finished), forKey: Self.storageKey)
        }
        return finished?.token
    }

    private func readKept(_ client: Client) -> String? {
        let entry =
            kept
            ?? storage.data(forKey: Self.storageKey).flatMap {
                try? JSONDecoder().decode(KeptToken.self, from: $0)
            }
        let time = now()
        guard let entry, entry.clientId == client.clientId, entry.environment == client.environment,
            // a clock that was moved back must not make an old token look new
            entry.createdAt <= time, time < entry.expiresAt
        else { return nil }
        kept = entry
        return entry.token
    }

    private func drop() {
        generation += 1
        kept = nil
        running = nil
        storage.removeObject(forKey: Self.storageKey)
    }

    private func noToken(_ reason: String) -> String? {
        log("no device token: \(reason)")
        return nil
    }
}
