import XCTest
@testable import Badges

final class DrawnStateTests: XCTestCase {
    private func state(badge: String?, animation: ActivityAnimation, phase: Int,
                       hidden: Bool = false, dimmed: Bool = false) -> DrawnState {
        DrawnState(hidden: hidden, options: .init(size: 19, badge: badge, dimmed: dimmed,
                                                 animation: animation, phase: phase))
    }

    func testOnlyVisibleChangesRequireARedraw() {
        let cases: [(String, DrawnState, DrawnState, Bool)] = [
            ("still icon ignores animation ticks",
             state(badge: nil, animation: .pulse, phase: 1), state(badge: nil, animation: .pulse, phase: 2), true),
            ("static badge ignores ticks",
             state(badge: "3", animation: .none, phase: 1), state(badge: "3", animation: .none, phase: 9), true),
            ("animated badge redraws every tick",
             state(badge: "3", animation: .blink, phase: 1), state(badge: "3", animation: .blink, phase: 2), false),
            ("new count redraws",
             state(badge: "3", animation: .none, phase: 0), state(badge: "4", animation: .none, phase: 0), false),
            ("dimming redraws",
             state(badge: nil, animation: .none, phase: 0), state(badge: nil, animation: .none, phase: 0, dimmed: true), false),
            ("hidden items ignore content",
             state(badge: "3", animation: .none, phase: 0, hidden: true), state(badge: nil, animation: .none, phase: 0, hidden: true), true),
        ]
        for (name, a, b, equal) in cases {
            XCTAssertEqual(a == b, equal, name)
        }
    }
}
