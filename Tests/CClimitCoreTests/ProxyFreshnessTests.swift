import XCTest
@testable import CClimitCore

final class ProxyFreshnessTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testLocalLoginWithFrozenProxyReadsDirectly() {
        // The reported case: the proxy last saw the login 18 h ago.
        XCTAssertTrue(ProxyFreshness.readsDirectly(
            hasLocalToken: true, observedAt: now.addingTimeInterval(-18 * 3600), now: now))
    }

    func testLocalLoginNeverSeenByProxyReadsDirectly() {
        XCTAssertTrue(ProxyFreshness.readsDirectly(hasLocalToken: true, observedAt: nil, now: now))
    }

    func testLocalLoginWithFreshProxyUsesProxy() {
        XCTAssertFalse(ProxyFreshness.readsDirectly(
            hasLocalToken: true, observedAt: now.addingTimeInterval(-60), now: now))
    }

    func testProxyOnlyLoginAlwaysUsesProxy() {
        XCTAssertFalse(ProxyFreshness.readsDirectly(
            hasLocalToken: false, observedAt: now.addingTimeInterval(-18 * 3600), now: now))
    }
}

final class ProxyProbeParseTests: XCTestCase {
    func testProbeAnswerReadsUnifiedHeaders() throws {
        let json = #"{"status_code":200,"header":{"Anthropic-Ratelimit-Unified-7d-Utilization":["0.15"],"Anthropic-Ratelimit-Unified-7d-Reset":["1796979600"]},"body":"{}"}"#
        let snap = try CLIProxyClient.parseProbe(Data(json.utf8))
        XCTAssertEqual(snap.sevenDay?.utilization ?? -1, 15, accuracy: 0.001)
        XCTAssertNil(snap.fiveHour)
    }

    func testProbeAnswer403IsForbidden() {
        let json = #"{"status_code":403,"header":{},"body":"{}"}"#
        XCTAssertThrowsError(try CLIProxyClient.parseProbe(Data(json.utf8))) { error in
            guard case UsageError.forbidden = error else { return XCTFail("\(error)") }
        }
    }
}
