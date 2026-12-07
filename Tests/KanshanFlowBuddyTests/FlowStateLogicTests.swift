import XCTest
@testable import KanshanFlowBuddy

final class FlowStateLogicTests: XCTestCase {
    func testTransitionIdleToHustlingToStuckInDemoSpeed() {
        var evaluator = FlowRhythmEvaluator()
        var state: BuddyState = .idle

        // 模拟 0~5 秒内快速输入 10 次，在演示加速模式下进入 .hustling
        for i in 0..<10 {
            evaluator.recordKeystroke(at: 100.0 + Double(i) * 0.4)
        }
        state = evaluator.evaluateNextState(currentState: state, now: 105.0, isDemoSpeedEnabled: true)
        XCTAssertEqual(state, .hustling)

        // 随后发生 2 次切屏/剪贴板信号，并在停顿超过 8 秒后触发 .stuck
        evaluator.recordContextSignal(at: 108.0)
        evaluator.recordContextSignal(at: 111.0)

        state = evaluator.evaluateNextState(currentState: state, now: 114.0, isDemoSpeedEnabled: true)
        XCTAssertEqual(state, .stuck)
    }

    func testDoesNotOverrideSprintState() {
        var evaluator = FlowRhythmEvaluator()
        for i in 0..<25 {
            evaluator.recordKeystroke(at: 200.0 + Double(i) * 0.2)
        }
        let next = evaluator.evaluateNextState(currentState: .sprint, now: 205.0, isDemoSpeedEnabled: false)
        XCTAssertEqual(next, .sprint)
    }

    func testNormalModeRequires90SecondsPauseForStuck() {
        var evaluator = FlowRhythmEvaluator()
        for i in 0..<20 {
            evaluator.recordKeystroke(at: 100.0 + Double(i) * 0.3)
        }
        var state = evaluator.evaluateNextState(currentState: .idle, now: 106.0, isDemoSpeedEnabled: false)
        XCTAssertEqual(state, .hustling)

        evaluator.recordContextSignal(at: 120.0)
        evaluator.recordContextSignal(at: 130.0)

        // 停顿 30 秒还不够 90 秒，不应触发卡壳
        state = evaluator.evaluateNextState(currentState: state, now: 136.0, isDemoSpeedEnabled: false)
        XCTAssertNotEqual(state, .stuck)

        // 停顿达到 95 秒后触发 .stuck
        state = evaluator.evaluateNextState(currentState: state, now: 202.0, isDemoSpeedEnabled: false)
        XCTAssertEqual(state, .stuck)
    }
}
