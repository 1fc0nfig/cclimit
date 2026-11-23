@testable import CClimitCore
import XCTest

final class StandingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_400_000)

    private func standing(_ org: String, account: String = "{}") -> AccountStanding? {
        AccountStanding.parse(Data(#"{"account":\#(account),"organization":\#(org)}"#.utf8), at: now)
    }

    func testPastDueIsPaymentFailedWithInvoice() throws {
        let s = try XCTUnwrap(standing(#"{"organization_type":"claude_max","rate_limit_tier":"default_claude_max_20x","subscription_status":"past_due","payment_auth_hosted_invoice_url":"https://invoice.stripe.com/i/abc"}"#))
        XCTAssertEqual(s.status, .paymentFailed)
        XCTAssertEqual(s.plan, .max20x)
        XCTAssertFalse(s.countsInPool)
        XCTAssertFalse(s.hidesByDefault)
        XCTAssertEqual(s.actionURL?.absoluteString, "https://invoice.stripe.com/i/abc")
        XCTAssertEqual(s.actionTitle, "Pay Invoice")
        XCTAssertEqual(s.shortMessage, "Payment failed")
    }

    func testPaymentFailedWithoutInvoiceOpensBilling() throws {
        let s = try XCTUnwrap(standing(#"{"organization_type":"claude_max","subscription_status":"unpaid","payment_auth_hosted_invoice_url":"http://not-https.example"}"#))
        XCTAssertEqual(s.status, .paymentFailed)
        XCTAssertNil(s.invoiceURL)
        XCTAssertEqual(s.actionURL, AccountStanding.billingURL)
    }

    func testActiveAndTrialCount() throws {
        let active = try XCTUnwrap(standing(#"{"organization_type":"claude_pro","subscription_status":"active","payment_auth_hosted_invoice_url":"https://x.example"}"#))
        XCTAssertEqual(active.status, .active)
        XCTAssertEqual(active.plan, .pro)
        XCTAssertNil(active.invoiceURL)
        XCTAssertTrue(active.countsInPool)
        XCTAssertNil(active.message)
        XCTAssertEqual(try XCTUnwrap(standing(#"{"subscription_status":"trialing"}"#)).status, .trial)
    }

    func testEndedAndPaused() throws {
        let ended = try XCTUnwrap(standing(#"{"organization_type":"claude_max","subscription_status":"canceled"}"#))
        XCTAssertEqual(ended.status, .ended)
        XCTAssertTrue(ended.hidesByDefault)
        XCTAssertFalse(ended.countsInPool)
        XCTAssertEqual(try XCTUnwrap(standing(#"{"subscription_status":"incomplete_expired"}"#)).status, .ended)
        XCTAssertEqual(try XCTUnwrap(standing(#"{"subscription_status":"paused"}"#)).status, .paused)
    }

    func testNoStatus() throws {
        // A Team seat has no Stripe status of its own.
        XCTAssertEqual(try XCTUnwrap(standing(#"{"organization_type":"claude_team"}"#)).status, .active)
        XCTAssertEqual(try XCTUnwrap(standing(#"{"organization_type":null}"#, account: #"{"has_claude_max":true}"#)).status, .active)
        let free = try XCTUnwrap(standing(#"{"organization_type":"claude_free"}"#, account: #"{"has_claude_max":false,"has_claude_pro":false}"#))
        XCTAssertEqual(free.status, .noSubscription)
        XCTAssertTrue(free.hidesByDefault)
    }

    func testUnknownStatusTrustsThePlan() throws {
        XCTAssertEqual(try XCTUnwrap(standing(#"{"organization_type":"claude_max","subscription_status":"something_new"}"#)).status, .active)
    }

    func testDowngradeShowsInPlan() throws {
        let s = try XCTUnwrap(standing(#"{"organization_type":"claude_max","rate_limit_tier":"default_claude_max_5x","subscription_status":"active"}"#))
        XCTAssertEqual(s.plan, .max5x)
    }

    func testNoOrganizationIsNil() {
        XCTAssertNil(AccountStanding.parse(Data(#"{"account":{}}"#.utf8), at: now))
    }

    func testHTTPStatuses() {
        XCTAssertThrowsError(try ProfileClient.standing(status: 401, body: Data(), retryAfter: nil, now: now)) {
            XCTAssertEqual($0 as? UsageError, .unauthorized)
        }
        XCTAssertThrowsError(try ProfileClient.standing(status: 429, body: Data(), retryAfter: 60, now: now)) {
            XCTAssertEqual($0 as? UsageError, .rateLimited(retryAfter: 60))
        }
    }

    func testProxyAPICallUnwrap() throws {
        let body = #"{"organization":{"organization_type":"claude_max","subscription_status":"past_due"}}"#
        let wrapped = try JSONSerialization.data(withJSONObject: ["status_code": 200, "body": body])
        let answer = try CLIProxyClient.unwrapAPICall(wrapped)
        let s = try ProfileClient.standing(status: answer.status, body: answer.body, retryAfter: answer.retryAfter, now: now)
        XCTAssertEqual(s.status, .paymentFailed)
    }

    func testRoundTripsThroughJSON() throws {
        let s = try XCTUnwrap(standing(#"{"organization_type":"claude_max","subscription_status":"past_due","payment_auth_hosted_invoice_url":"https://invoice.stripe.com/i/abc"}"#))
        let back = try JSONDecoder().decode(AccountStanding.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }
}
