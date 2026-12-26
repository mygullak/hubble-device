import Foundation

#if canImport(Fingerprint)
    import Fingerprint
#endif

/// Asks the vendor for a new token.
enum DeviceSignalProvider {
    #if canImport(Fingerprint)
        private static let timeout: TimeInterval = 10

        @Sendable
        static func getToken(publicKey: String) async throws -> String {
            let configuration = Configuration(
                apiKey: publicKey,
                region: .custom(
                    domain: "https://metrics.myhubble.money",
                    fallback: ["https://ap.api.fpjs.io"]
                )
            )
            do {
                return try await FingerprintFactory.getInstance(configuration)
                    .getVisitorIdResponse(timeout: timeout).eventId
            } catch {
                throw ReasonError(reason: "the device signal failed (\(name(of: error)))")
            }
        }

        /// Only the name of the error: its details can carry the address, and with it the key.
        private static func name(of error: Error) -> String {
            if case .apiError(let api)? = error as? FPError {
                return api.errorDetails?.code?.rawValue ?? "apiError"
            }
            guard error is FPError else { return String(describing: type(of: error)) }
            return Mirror(reflecting: error).children.first?.label ?? String(describing: error)
        }
    #else
        @Sendable
        static func getToken(publicKey: String) async throws -> String {
            throw ReasonError(reason: "device tokens are only made on iOS")
        }
    #endif
}
