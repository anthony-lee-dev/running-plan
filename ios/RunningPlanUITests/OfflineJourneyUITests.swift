import XCTest

/// Slice 5 "Done when" (issue #67): edit offline, come back online and the edit syncs; a conflicting edit asks keep mine
/// or theirs. "Offline" is `-api.offline YES` (a Debug build whose network always fails); relaunching without it is
/// coming back online. The local API's tokens belong to its host and port, so this is the only place offline is
/// driven end to end; `OfflineSyncTests` covers the cases around it.
final class OfflineJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAnOfflineEditSyncsOnReconnectAndAConflictAsksWhichToKeep() async throws {
        let api = try LocalAPI.url()
        let seed = try await LocalAPI.seed(api)

        // Online once, so the plan is on the device.
        LocalAPI.launch(api, as: seed).terminate()

        // 1. Edit offline: the change shows at once, with the offline banner, and nothing reaches the server.
        let offline = LocalAPI.launch(api, as: seed, offline: true)
        let firstTitle = try rename(sessionAt: 0, to: "Offline one", in: offline)
        XCTAssertTrue(offline.descendants(matching: .any)["offline.banner"].waitForExistence(timeout: 10), offline.debugDescription)
        let during = try await serverSessions(api, seed)
        XCTAssertFalse(during.contains { $0.title == "Offline one" }, "The edit must not have reached the server while offline")
        offline.terminate()

        // 2. Back online: the queued edit goes out and the server holds it.
        let syncsBefore = try await LocalAPI.requestCount(api, "POST /v1/sync")
        let online = LocalAPI.launch(api, as: seed)
        try await waitForSync(api, after: syncsBefore)
        // The app reloads the plan after an applied edit; leave it time to finish before the app is stopped.
        try await Task.sleep(for: .seconds(2))
        let held = try await serverSessions(api, seed)
        XCTAssertTrue(held.contains { $0.title == "Offline one" }, "The offline edit did not sync (was '\(firstTitle)')")
        XCTAssertFalse(online.descendants(matching: .any)["screen.conflict"].exists, "A lone edit must not ask anything")
        online.terminate()

        // 3. Edit another session offline, change it on the server meanwhile, then reconnect: the app asks.
        let second = LocalAPI.launch(api, as: seed, offline: true)
        let secondTitle = try rename(sessionAt: 1, to: "Mine offline", in: second)
        second.terminate()
        for session in try await serverSessions(api, seed) where session.title == secondTitle {
            try await serverRename(api, seed, session, to: "Theirs on the server")
        }

        let reconnected = LocalAPI.launch(api, as: seed)
        XCTAssertTrue(reconnected.descendants(matching: .any)["screen.conflict"].waitForExistence(timeout: 30), reconnected.debugDescription)
        reconnected.buttons["conflict.keepMine"].tap()
        XCTAssertTrue(reconnected.buttons["conflict.keepMine"].waitForNonExistence(timeout: 15), "The sheet stayed after Keep mine")
        try await waitForTitle(api, seed, "Mine offline")
        reconnected.terminate()
    }

    // MARK: Steps

    /// Opens the session at `index` in the Plan tab's week, sets its title, saves, and returns the title it had.
    @MainActor
    private func rename(sessionAt index: Int, to name: String, in app: XCUIApplication) throws -> String {
        app.buttons["Plan"].firstMatch.tap()
        let session = app.buttons.matching(identifier: "week.session").element(boundBy: index)
        XCTAssertTrue(session.waitForExistence(timeout: 15), app.debugDescription)
        session.tap()
        XCTAssertTrue(app.staticTexts["session.title"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["session.edit"].tap()
        let title = app.textFields["editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), app.debugDescription)
        title.tap()
        let old = title.value as? String ?? ""
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name)
        app.buttons["editor.save"].tap()
        let shown = app.staticTexts["session.title"]
        XCTAssertTrue(shown.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(shown.label, name)
        return old
    }

    private struct ServerSession {
        let id: String
        let title: String
        let revision: Int
    }

    private func serverSessions(_ api: URL, _ seed: LocalAPI.Seed) async throws -> [ServerSession] {
        var request = URLRequest(url: api.appending(path: "v1/plans/\(seed.planId)"))
        request.setValue("Bearer \(seed.accessToken)", forHTTPHeaderField: "authorization")
        let (data, _) = try await LocalAPI.send(request)
        let plan = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sessions = try XCTUnwrap(plan["sessions"] as? [[String: Any]])
        return sessions.compactMap { json in
            guard let id = json["id"] as? String, let title = json["title"] as? String, let revision = json["revision"] as? Int else { return nil }
            return ServerSession(id: id, title: title, revision: revision)
        }
    }

    private func serverRename(_ api: URL, _ seed: LocalAPI.Seed, _ session: ServerSession, to name: String) async throws {
        var request = URLRequest(url: api.appending(path: "v1/sessions/\(session.id)"))
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(seed.accessToken)", forHTTPHeaderField: "authorization")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("\"\(session.revision)\"", forHTTPHeaderField: "if-match")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["title": name])
        let (data, response) = try await LocalAPI.send(request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, String(decoding: data, as: UTF8.self))
    }

    private func waitForSync(_ api: URL, after before: Int) async throws {
        for _ in 0..<60 {
            if try await LocalAPI.requestCount(api, "POST /v1/sync") > before { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTFail("The app never called /v1/sync after coming back online")
    }

    private func waitForTitle(_ api: URL, _ seed: LocalAPI.Seed, _ name: String) async throws {
        for _ in 0..<40 {
            if try await serverSessions(api, seed).contains(where: { $0.title == name }) { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTFail("The server never got '\(name)'")
    }
}
