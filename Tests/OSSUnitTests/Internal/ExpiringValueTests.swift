import Atomics
import XCTest

@testable import AlibabaCloudOSS

final class ExpiringValueTests: XCTestCase {
    /// Test value returned from closure is given back
    func testValue() async throws {
        let expiringValue = ExpiringValue<Int>()
        let value = try await expiringValue.getValue {
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        XCTAssertEqual(value, 1)
    }

    /// Test an expired value is updated
    func testExpiredValue() async throws {
        let expiringValue = ExpiringValue<Int>(0, expires: Date())
        let value = try await expiringValue.getValue {
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        XCTAssertEqual(value, 1)
    }

    /// Test when a value is just about to expire it returns current value and kicks off
    /// new task to get new value
    #if swift(>=5.9) // makeStream doesn't exist in earlier versions of swift
        func testJustAboutToExpireValue() async throws {
            let expiringValue = ExpiringValue<Int>(0, expires: Date() + 1, threshold: 3)
            let (stream, source) = AsyncStream<Void>.makeStream()
            let value = try await expiringValue.getValue {
                source.finish()
                try await Task.sleep(nanoseconds: 1000)
                return (1, Date())
            }
            await stream.first { _ in true }
            // test it return current value
            XCTAssertEqual(value, 0)
        }
    #endif

    /// Test closure is not called if value has not expired
    func testClosureNotCalled() async throws {
        let called = ManagedAtomic(false)
        let expiringValue = ExpiringValue<Int>(0, expires: Date.distantFuture, threshold: 1)
        let value = try await expiringValue.getValue {
            called.store(true, ordering: .relaxed)
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date())
        }
        XCTAssertEqual(value, 0)
        XCTAssertEqual(called.load(ordering: .relaxed), false)
    }

    /// Test closure is only called once even though we asked for value 100 times
    func testClosureCalledOnce() async throws {
        let callCount = ManagedAtomic(0)
        let expiringValue = ExpiringValue<Int>()
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0 ..< 100 {
                group.addTask {
                    try await expiringValue.getValue {
                        callCount.wrappingIncrement(by: 1, ordering: .relaxed)
                        try await Task.sleep(nanoseconds: 100_000)
                        return (123, Date.distantFuture)
                    }
                }
            }
            for try await result in group {
                XCTAssertEqual(result, 123)
            }
        }
        XCTAssertEqual(callCount.load(ordering: .relaxed), 1)
    }

    /// Test value returned from closure is given back
    func testInitialClosure() async throws {
        let expiringValue = ExpiringValue<Int> {
            try await Task.sleep(nanoseconds: 1000)
            return (1, Date() + 3)
        }
        let value = try await expiringValue.getValue {
            (2, Date())
        }
        XCTAssertEqual(value, 1)
    }

    func testFailedRefreshIsCached() async {
        let cache = ExpiringValue(1, expires: .distantPast)
        await assertThrowsAsyncError(try await cache.getValue {
            throw RefreshFailure.unavailable
        }) {
            XCTAssertEqual($0 as? RefreshFailure, .unavailable)
        }
        await assertThrowsAsyncError(try await cache.getValue {
            XCTFail("A failed cache must not start another refresh")
            return (2, .distantFuture)
        }) {
            XCTAssertEqual($0 as? RefreshFailure, .unavailable)
        }
    }

    func testCancellingCacheCancelsInitialLoad() async {
        let (pending, release) = AsyncStream<Void>.makeStream()
        let cache = ExpiringValue<Int> {
            for await _ in pending {}
            try Task.checkCancellation()
            return (1, .distantFuture)
        }

        await cache.cancel()
        release.finish()
        await assertThrowsAsyncError(try await cache.getValue {
            XCTFail("The cancelled initial load must not be replaced")
            return (2, .distantFuture)
        }) {
            XCTAssertTrue($0 is CancellationError, "Unexpected error: \($0)")
        }
    }

    func testCancellingWaitingCallerCancelsRefresh() async {
        let (pending, release) = AsyncStream<Void>.makeStream()
        let started = expectation(description: "Refresh started")
        let cache = ExpiringValue(1, expires: .distantPast)
        let caller = Task {
            try await cache.getValue {
                started.fulfill()
                for await _ in pending {}
                try Task.checkCancellation()
                return (2, .distantFuture)
            }
        }

        await fulfillment(of: [started], timeout: 5)
        caller.cancel()
        release.finish()
        await assertThrowsAsyncError(try await caller.value) {
            XCTAssertTrue($0 is CancellationError, "Unexpected error: \($0)")
        }
    }

    func testBackgroundRefreshServesCachedValueUntilCancelled() async throws {
        // Refresh is due, but the cached value cannot expire during the test.
        let cache = ExpiringValue(1, expires: .distantFuture, threshold: .greatestFiniteMagnitude)
        let (pending, release) = AsyncStream<Void>.makeStream()
        let served = expectation(description: "Both reads returned without waiting for the refresh")
        let finished = expectation(description: "Background refresh observed cancellation")

        await cache.cancel() // No refresh is pending yet.
        let reads = Task {
            defer { served.fulfill() }
            let first = try await cache.getValue {
                for await _ in pending {}
                defer { finished.fulfill() }
                XCTAssertTrue(Task.isCancelled)
                try Task.checkCancellation()
                return (2, .distantFuture)
            }
            let second = try await cache.getValue {
                XCTFail("An in-flight refresh must not be duplicated")
                return (3, .distantFuture)
            }
            XCTAssertEqual(first, 1)
            XCTAssertEqual(second, 1)
        }

        await fulfillment(of: [served], timeout: 5)
        await cache.cancel()
        release.finish()
        await fulfillment(of: [finished], timeout: 5)
        try await reads.value
    }

    private enum RefreshFailure: Error {
        case unavailable
    }
}
