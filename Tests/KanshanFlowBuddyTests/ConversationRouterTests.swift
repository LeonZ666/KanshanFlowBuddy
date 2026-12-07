import XCTest
@testable import KanshanFlowBuddy

final class ConversationRouterTests: XCTestCase {
    private func makeDate(hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 15
        components.hour = hour
        components.minute = minute
        return Calendar.current.date(from: components)!
    }

    func testPureGreetingsRespondWithTimeAwareNaturalReplies() {
        let early = ConversationRouter.route("你好", hasActiveDraft: false, now: makeDate(hour: 7, minute: 30))
        guard case let .instantGreeting(earlyReply) = early else {
            return XCTFail("清晨问候应直接命中 instantGreeting")
        }
        XCTAssertTrue(earlyReply.contains("早"))

        let afternoon = ConversationRouter.route("你好呀", hasActiveDraft: false, now: makeDate(hour: 15, minute: 10))
        guard case let .instantGreeting(afternoonReply) = afternoon else {
            return XCTFail("下午问候应直接命中 instantGreeting")
        }
        XCTAssertTrue(afternoonReply.contains("下午好"))

        let evening = ConversationRouter.route("看山，在吗？", hasActiveDraft: false, now: makeDate(hour: 19, minute: 45))
        guard case let .instantGreeting(eveningReply) = evening else {
            return XCTFail("傍晚呼唤应直接命中 instantGreeting")
        }
        XCTAssertTrue(eveningReply.contains("晚上好"))

        let lateNight = ConversationRouter.route("哈喽", hasActiveDraft: false, now: makeDate(hour: 23, minute: 30))
        guard case let .instantGreeting(lateReply) = lateNight else {
            return XCTFail("深夜问候应直接命中 instantGreeting")
        }
        XCTAssertTrue(lateReply.contains("晚") || lateReply.contains("夜"))
    }

    func testGreetingWithConcreteQuestionRoutesToPlanning() {
        let route1 = ConversationRouter.route(
            "你好，帮我查一下 SwiftUI 怎么避免重复刷新",
            hasActiveDraft: false,
            now: makeDate(hour: 10, minute: 0)
        )
        XCTAssertEqual(route1, .needsPlanning)

        let route2 = ConversationRouter.route(
            "早上好，帮我写个本周复盘大纲",
            hasActiveDraft: false,
            now: makeDate(hour: 9, minute: 0)
        )
        XCTAssertEqual(route2, .needsPlanning)
    }

    func testCasualChatRoutesWithoutZhihuSearch() {
        XCTAssertEqual(ConversationRouter.route("今天好累啊", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("谢谢你", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("你是谁呀", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("陪我聊会儿", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("你吃了吗？", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("中午吃什么好呢？", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("今天天气真不错", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("讲个笑话吧", hasActiveDraft: false), .casualChat)
        XCTAssertEqual(ConversationRouter.route("哈哈真的吗", hasActiveDraft: false), .casualChat)
    }

    func testSpecificQuestionsAndWorkspaceTasksRouteToPlanning() {
        XCTAssertEqual(ConversationRouter.route("Swift 6 并发报错怎么修", hasActiveDraft: false), .needsPlanning)
        XCTAssertEqual(ConversationRouter.route("知乎上大家怎么评价独立开发", hasActiveDraft: false), .needsPlanning)
        XCTAssertEqual(ConversationRouter.route("另存为周报.md", hasActiveDraft: true), .needsPlanning)
    }
}
