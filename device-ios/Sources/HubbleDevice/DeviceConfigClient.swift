import Foundation

struct DeviceConfig: Equatable {
    let enabled: Bool
    let publicKey: String?
    let cacheMinutes: Double
}

/// Reads our client config, which says whether to make a token and with which key.
enum DeviceConfigClient {
    private struct Body: Decodable {
        let device_token_enabled: Bool?
        let devicePublicKey: String?
        let deviceTokenCacheMinutes: Double?
    }

    private static let defaultCacheMinutes = 10.0

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        // the whole call, not only the wait between two bytes
        settings.timeoutIntervalForResource = 5
        return URLSession(configuration: settings)
    }()

    @Sendable
    static func fetch(clientId: String, environment: HubbleDevice.Environment) async throws -> DeviceConfig {
        let request = request(clientId: clientId, environment: environment)
        return try await withCheckedThrowingContinuation { continuation in
            session.dataTask(with: request) { data, response, error in
                continuation.resume(with: Result { try read(data, response, error) })
            }.resume()
        }
    }

    static func request(clientId: String, environment: HubbleDevice.Environment) -> URLRequest {
        let host = environment == .dev ? "api.dev.myhubble.money" : "api.myhubble.money"
        var request = URLRequest(url: URL(string: "https://\(host)/v1/client/config/minimal")!)
        request.setValue(clientId, forHTTPHeaderField: "X-CLIENT-ID")
        request.setValue("IOS", forHTTPHeaderField: "X-PLATFORM")
        return request
    }

    static func read(_ data: Data?, _ response: URLResponse?, _ error: Error?) throws -> DeviceConfig {
        if (error as? URLError)?.code == .timedOut {
            throw ReasonError(reason: "the client config took over 5 seconds")
        }
        guard error == nil, let status = (response as? HTTPURLResponse)?.statusCode else {
            throw ReasonError(reason: "the client config could not be read")
        }
        guard status == 200 else { throw ReasonError(reason: "the client config answered \(status)") }
        guard let data, let body = try? JSONDecoder().decode(Body.self, from: data) else {
            throw ReasonError(reason: "the client config could not be read")
        }
        let minutes = body.deviceTokenCacheMinutes ?? 0
        return DeviceConfig(
            enabled: body.device_token_enabled == true,
            publicKey: body.devicePublicKey.flatMap { $0.isEmpty ? nil : $0 },
            cacheMinutes: minutes > 0 ? minutes : defaultCacheMinutes
        )
    }
}
