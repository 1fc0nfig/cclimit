import Foundation

/// Whether Anthropic still bills a login's plan, from `/api/oauth/profile`. The plan Claude
/// Code stores next to the token is written at sign-in and never changes, so only this
/// endpoint sees a failed payment, a pause, a cancellation or a plan change.
public struct AccountStanding: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case active
        case trial
        /// Stripe `past_due`, `unpaid` or `incomplete`: the charge failed, the plan is held.
        case paymentFailed
        case paused
        /// Stripe `canceled` or `incomplete_expired`.
        case ended
        /// A signed-in login with no paid plan.
        case noSubscription
    }

    public let status: Status
    /// `organization_type` and `rate_limit_tier`, as fresh as the check.
    public let organizationType: String?
    public let rateLimitTier: String?
    /// Stripe's hosted page for the unpaid invoice, sent only while a payment is due.
    public let invoiceURL: URL?
    public let checkedAt: Date

    public init(
        status: Status, organizationType: String?, rateLimitTier: String?, invoiceURL: URL?, checkedAt: Date
    ) {
        self.status = status
        self.organizationType = organizationType
        self.rateLimitTier = rateLimitTier
        self.invoiceURL = invoiceURL
        self.checkedAt = checkedAt
    }

    /// The plan as Anthropic bills it now. `.unknown` when the answer names none.
    public var plan: PlanTier {
        let type = organizationType?.lowercased().replacingOccurrences(of: "claude_", with: "")
        return PlanTier(subscriptionType: type, rateLimitTier: rateLimitTier)
    }

    /// Only a plan that is paid for adds capacity to the pool.
    public var countsInPool: Bool { status == .active || status == .trial }

    /// An account with no plan behind it starts hidden, like a login nobody uses.
    public var hidesByDefault: Bool { status == .ended || status == .noSubscription }

    /// Where the user fixes it: the invoice while one is due, else Claude's billing page.
    public var actionURL: URL? {
        switch status {
        case .paymentFailed: return invoiceURL ?? Self.billingURL
        case .paused, .ended, .noSubscription: return Self.billingURL
        case .active, .trial: return nil
        }
    }

    public var actionTitle: String? {
        switch status {
        case .paymentFailed: return invoiceURL != nil ? "Pay Invoice" : "Open Billing"
        case .paused, .ended: return "Open Billing"
        case .noSubscription: return "See Plans"
        case .active, .trial: return nil
        }
    }

    public static let billingURL = URL(string: "https://claude.ai/settings/billing")!

    /// Two or three words for a compact account row.
    public var shortMessage: String? {
        switch status {
        case .active, .trial: return nil
        case .paymentFailed: return "Payment failed"
        case .paused: return "Plan paused"
        case .ended: return "Plan ended"
        case .noSubscription: return "No plan"
        }
    }

    public var message: String? {
        switch status {
        case .active, .trial:
            return nil
        case .paymentFailed:
            return "Anthropic could not charge this plan. The account stays out of the pool until the payment goes through."
        case .paused:
            return "This plan is paused. The account stays out of the pool until it resumes."
        case .ended:
            return "This plan has ended. The account is out of the pool, and it hides while another account is live."
        case .noSubscription:
            return "This login has no Claude plan, so it has no usage limits to show."
        }
    }

    /// The `/api/oauth/profile` answer. Nil when it has no organization block.
    public static func parse(_ data: Data, at now: Date) -> AccountStanding? {
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let org = root["organization"] as? [String: Any]
        else { return nil }
        let account = root["account"] as? [String: Any] ?? [:]
        let type = org["organization_type"] as? String
        let rawStatus = (org["subscription_status"] as? String)?.lowercased() ?? ""
        let invoice = (org["payment_auth_hosted_invoice_url"] as? String)
            .flatMap(URL.init(string:))
            .flatMap { $0.scheme == "https" ? $0 : nil }

        let status: Status
        switch rawStatus {
        case "active": status = .active
        case "trialing": status = .trial
        case "past_due", "unpaid", "incomplete": status = .paymentFailed
        case "paused": status = .paused
        case "canceled", "cancelled", "incomplete_expired": status = .ended
        case "":
            // Team and Enterprise seats carry no Stripe status of their own.
            let paidType = ["max", "pro", "team", "enterprise", "ultra"]
                .contains { type?.lowercased().contains($0) == true }
            let paidFlag = account["has_claude_max"] as? Bool == true || account["has_claude_pro"] as? Bool == true
            status = paidType || paidFlag ? .active : .noSubscription
        default:
            // A status this build does not know: trust the plan rather than raise a false alarm.
            status = .active
        }
        return AccountStanding(
            status: status, organizationType: type, rateLimitTier: org["rate_limit_tier"] as? String,
            invoiceURL: status == .paymentFailed ? invoice : nil, checkedAt: now)
    }
}

/// The endpoint Claude Code reads its account and plan from.
public struct ProfileClient: Sendable {
    public static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/profile")!

    let session: URLSession
    let userAgentVersion: String

    public init(session: URLSession = .shared, userAgentVersion: String = UsageClient.defaultUserAgentVersion) {
        self.session = session
        self.userAgentVersion = userAgentVersion
    }

    public func fetch(token: String, now: Date = Date()) async throws -> AccountStanding {
        var request = UsageClient.request(token: token, userAgentVersion: userAgentVersion)
        request.url = Self.endpoint
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw UsageError.offline
        }
        guard let http = response as? HTTPURLResponse else {
            throw UsageError.schemaChanged("non-HTTP response")
        }
        return try Self.standing(status: http.statusCode, body: data, retryAfter: UsageClient.retryAfter(from: http), now: now)
    }

    static func standing(status: Int, body: Data, retryAfter: TimeInterval?, now: Date) throws -> AccountStanding {
        switch status {
        case 200:
            guard let standing = AccountStanding.parse(body, at: now) else {
                throw UsageError.schemaChanged("profile has no organization")
            }
            return standing
        case 401: throw UsageError.unauthorized
        case 403: throw UsageError.forbidden
        case 429: throw UsageError.rateLimited(retryAfter: retryAfter)
        default: throw UsageError.schemaChanged("profile HTTP \(status)")
        }
    }
}
