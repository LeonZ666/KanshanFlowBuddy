import XCTest
@testable import KanshanFlowBuddy

final class PrivacySanitizerTests: XCTestCase {
    func testRedactsAPIKeysAndJWT() {
        let raw = """
        Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTYifQ.signaturepart
        OPENAI_API_KEY="sk-proj1234567890abcdef123456"
        GEMINI=AIzaSyDummyKey1234567890abcdef12345
        error: NSWindow canBecomeKey returned false
        """

        let result = PrivacySanitizer.sanitize(raw)
        XCTAssertTrue(result.hasRedactions)
        XCTAssertGreaterThanOrEqual(result.redactedCount, 3)
        XCTAssertFalse(result.sanitizedText.contains("sk-proj1234567890"))
        XCTAssertFalse(result.sanitizedText.contains("AIzaSyDummyKey"))
        XCTAssertFalse(result.sanitizedText.contains("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"))
        XCTAssertTrue(result.sanitizedText.contains(PrivacySanitizer.placeholder))
        XCTAssertTrue(result.sanitizedText.contains("canBecomeKey"))
    }

    func testTruncatesLongInputToMaxLength() {
        let longText = String(repeating: "SwiftUI报错", count: 120)
        let result = PrivacySanitizer.sanitize(longText)
        XCTAssertTrue(result.wasTruncated)
        XCTAssertLessThanOrEqual(result.sanitizedText.count, PrivacySanitizer.maxInputLength)
    }

    func testEmptyInputReturnsEmptyResult() {
        let result = PrivacySanitizer.sanitize("   \n  ")
        XCTAssertEqual(result.sanitizedText, "")
        XCTAssertEqual(result.redactedCount, 0)
        XCTAssertFalse(result.wasTruncated)
    }
}
