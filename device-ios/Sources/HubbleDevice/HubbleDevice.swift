import Foundation
import os

/// Gives your app a device token to send with a Hubble claim.
public enum HubbleDevice {
    public enum Environment: String, Codable, Sendable {
        case dev, prod
    }

    private static let tokens = DeviceTokens(
        fetchConfig: DeviceConfigClient.fetch,
        getToken: DeviceSignalProvider.getToken,
        storage: .standard,
        log: { Logger(subsystem: "money.myhubble.device", category: "HubbleDevice").warning("\($0, privacy: .public)") }
    )

    /// Call once, when the app starts.
    public static func configure(clientId: String, environment: Environment = .prod) {
        tokens.configure(clientId: clientId, environment: environment)
    }

    /// Call when the user taps claim. Nil when there is no token; the reason is logged.
    public static func getDeviceToken() async -> String? {
        await tokens.getDeviceToken()
    }

    /// Drops the token that is kept.
    public static func clear() {
        tokens.clear()
    }
}

/// An error whose text is ours, so it is safe to log as it is.
struct ReasonError: Error {
    let reason: String
}
