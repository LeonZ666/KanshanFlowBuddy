import XCTest
@testable import KanshanFlowBuddy

final class KanshanArtworkRigTests: XCTestCase {
    func testRestingRigKeepsAllLayersOnTheSameCanvas() throws {
        let layers = try XCTUnwrap(KanshanArtworkRig.resting)
        XCTAssertEqual(layers.body.width, 320)
        XCTAssertEqual(layers.body.height, 320)
        XCTAssertEqual(layers.eyes.width, layers.body.width)
        XCTAssertEqual(layers.eyes.height, layers.body.height)
        XCTAssertEqual(layers.paw.width, layers.body.width)
        XCTAssertEqual(layers.paw.height, layers.body.height)
    }
}
