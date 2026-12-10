import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime

extension APIConfiguration {
    /// The one session for this run's API base URL. Never make a second: see `AuthSession`.
    static let liveSession = AuthSession(
        client: client(serverURL: baseURL, transport: liveTransport()),
        store: liveTokenStore(baseURL: baseURL, bundleID: Bundle.main.bundleIdentifier ?? "runningplan", defaults: .standard)
    )

    /// A client that signs its calls in through `liveSession`.
    static func liveSignedInClient() -> Client {
        client(serverURL: baseURL, transport: liveTransport(), middlewares: [AuthMiddleware(session: liveSession)])
    }

    /// The network. A Debug build started with `-api.offline YES` has none: every call fails as if the phone had no
    /// connection, so a UI test can edit offline and relaunch without the flag to come back online.
    static func liveTransport() -> ClientTransport {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "api.offline") { return NoConnectionTransport() }
        #endif
        return URLSessionTransport()
    }

    /// The Keychain store for this base URL. The `-auth.reset YES` launch argument signs out first: Keychain items
    /// outlive a reinstall, so UI tests pass it to start signed out. A Debug build also takes `-auth.seed
    /// "<access>|<refresh>|<userId>"` (after the reset) to start signed in, so a UI test that is not about sign-in
    /// can skip it; the tokens come from the UI-test API's `/__test/seed`.
    static func liveTokenStore(baseURL: URL, bundleID: String, defaults: UserDefaults) -> KeychainTokenStore {
        let store = KeychainTokenStore(service: KeychainTokenStore.service(for: baseURL, bundleID: bundleID))
        if defaults.bool(forKey: "auth.reset") { store.clear() }
        #if DEBUG
        if let seed = defaults.string(forKey: "auth.seed") {
            let parts = seed.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 3, !parts.contains("") {
                try? store.save(StoredTokens(accessToken: parts[0], refreshToken: parts[1], userId: parts[2]))
            }
        }
        #endif
        return store
    }
}

#if DEBUG
struct NoConnectionTransport: ClientTransport {
    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        throw URLError(.notConnectedToInternet)
    }
}
#endif
