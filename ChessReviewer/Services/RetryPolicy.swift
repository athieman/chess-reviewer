import Foundation

/// Exponential backoff with jitter for API retries, shared by
/// ChessComService and LichessService.
enum RetryPolicy {
    /// Total attempts per request: 1 initial + up to 9 retries.
    static let maxAttempts = 10

    /// Delay before the first retry; doubles with each retry and caps at
    /// `maxDelayNs`.
    static let baseDelayNs: UInt64 = 500_000_000
    static let maxDelayNs: UInt64 = 30_000_000_000

    /// HTTP statuses worth retrying: rate limiting and server-side 5xx.
    static func isRetryableStatus(_ code: Int) -> Bool {
        code == 429 || (500...599).contains(code)
    }

    /// Delay before the retry numbered `attempt` (0 = before the second
    /// attempt): exponential backoff with jitter — uniform over
    /// [cap/2, cap] so concurrent downloads do not retry in lockstep —
    /// with the server's `Retry-After` as a floor when it sent one.
    /// `scale` shortens the delay for tests.
    static func delayNs(beforeRetry attempt: Int, retryAfterNs: UInt64? = nil, scale: Double = 1) -> UInt64 {
        let cap = min(maxDelayNs, baseDelayNs << min(attempt, 6))
        let jittered = UInt64.random(in: cap / 2 ... cap)
        let nanoseconds = max(jittered, retryAfterNs ?? 0)
        return UInt64(Double(nanoseconds) * scale)
    }
}