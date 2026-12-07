import XCTest
@testable import KanshanFlowBuddy

final class KeychainHelperTests: XCTestCase {
    func testLoadCachesNonNilValueAndSkipsRepeatedKeychainFetch() {
        let account = "test.cache.hit.\(UUID().uuidString)"
        defer { KeychainHelper.clearCacheForTesting(account: account) }

        var fetchCount = 0
        let first = KeychainHelper.load(account: account) { _ in
            fetchCount += 1
            return "secret-value"
        }
        let second = KeychainHelper.load(account: account) { _ in
            fetchCount += 1
            return "should-not-be-called"
        }

        XCTAssertEqual(first, "secret-value")
        XCTAssertEqual(second, "secret-value")
        XCTAssertEqual(fetchCount, 1)
    }

    func testLoadCachesNilValueWithoutRetryingKeychain() {
        let account = "test.cache.nil.\(UUID().uuidString)"
        defer { KeychainHelper.clearCacheForTesting(account: account) }

        var fetchCount = 0
        let first = KeychainHelper.load(account: account) { _ in
            fetchCount += 1
            return nil
        }
        let second = KeychainHelper.load(account: account) { _ in
            fetchCount += 1
            return "unexpected"
        }

        XCTAssertNil(first)
        XCTAssertNil(second)
        XCTAssertEqual(fetchCount, 1)
    }

    func testSaveUpdatesCacheAndDeleteSetsCachedNil() {
        let account = "test.cache.mutate.\(UUID().uuidString)"
        defer { KeychainHelper.clearCacheForTesting(account: account) }

        let saved = KeychainHelper.save("  trimmed-secret \n", account: account) { secret, _ in
            XCTAssertEqual(secret, "trimmed-secret")
            return true
        }
        XCTAssertTrue(saved)

        var fetchCount = 0
        let loadedAfterSave = KeychainHelper.load(account: account) { _ in
            fetchCount += 1
            return "stale"
        }
        XCTAssertEqual(loadedAfterSave, "trimmed-secret")
        XCTAssertEqual(fetchCount, 0)

        let deleted = KeychainHelper.delete(account: account) { _ in true }
        XCTAssertTrue(deleted)

        let loadedAfterDelete = KeychainHelper.load(account: account) { _ in
            fetchCount += 1
            return "should-not-refetch"
        }
        XCTAssertNil(loadedAfterDelete)
        XCTAssertEqual(fetchCount, 0)
    }
}
