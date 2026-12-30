import XCTest
@testable import ChessReviewer

/// The shared retry backoff invariants: exponential growth, a cap, jitter
/// within the [cap/2, cap] band, the Retry-After floor, and the test scale.
final class RetryPolicyTests: XCTestCase {
    func testDelaysGrowExponentiallyAndCap() {
        for attempt in 0..<RetryPolicy.maxAttempts {
            let cap = min(RetryPolicy.maxDelayNs, RetryPolicy.baseDelayNs << min(attempt, 6))
            let delay = RetryPolicy.delayNs(beforeRetry: attempt)
            XCTAssertGreaterThanOrEqual(delay, cap / 2, "attempt \(attempt) below the jitter floor")
            XCTAssertLessThanOrEqual(delay, cap, "attempt \(attempt) above the cap")
        }
        // Way past the growth window: the cap still holds.
        XCTAssertLessThanOrEqual(RetryPolicy.delayNs(beforeRetry: 20), RetryPolicy.maxDelayNs)
    }

    func testRetryAfterFloorsTheDelay() {
        let floor: UInt64 = 7_000_000_000
        for _ in 0..<20 {
            XCTAssertGreaterThanOrEqual(
                RetryPolicy.delayNs(beforeRetry: 0, retryAfterNs: floor), floor)
        }
    }

    func testScaleShortensDelays() {
        let delay = RetryPolicy.delayNs(beforeRetry: 5, scale: 0.001)
        XCTAssertLessThan(delay, RetryPolicy.maxDelayNs / 100)
    }

    func testRetryableStatuses() {
        XCTAssertTrue(RetryPolicy.isRetryableStatus(429))
        for code in [500, 502, 503, 504, 599] {
            XCTAssertTrue(RetryPolicy.isRetryableStatus(code), "\(code) should be retryable")
        }
        for code in [200, 301, 400, 404, 418] {
            XCTAssertFalse(RetryPolicy.isRetryableStatus(code), "\(code) should not be retried")
        }
    }
}