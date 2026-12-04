import Foundation

/// Whether a login the CLI proxy holds should still be read through the proxy.
/// The proxy only knows the headers of traffic that went through it. When Claude Code on
/// this Mac talks to Anthropic directly, those headers freeze while the real usage moves on.
public enum ProxyFreshness {
    /// How long the proxy's last headers count as current.
    public static let freshFor: TimeInterval = 10 * 60

    /// A login with a local token reads directly once the proxy has not seen it for
    /// `freshFor`. A proxy-only login has no other source, so it always uses the proxy.
    public static func readsDirectly(hasLocalToken: Bool, observedAt: Date?, now: Date) -> Bool {
        hasLocalToken && isStale(observedAt: observedAt, now: now)
    }

    /// The proxy's headers are too old to show as current. A proxy-only login then asks
    /// for fresh ones with a probe through the proxy.
    public static func isStale(observedAt: Date?, now: Date) -> Bool {
        guard let observedAt else { return true }
        return now.timeIntervalSince(observedAt) > freshFor
    }
}
