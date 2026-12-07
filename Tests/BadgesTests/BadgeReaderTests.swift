import os
import XCTest
@testable import Badges

final class BadgeReaderTests: XCTestCase {
    @MainActor
    func testSlowReadCoalescesQueuedPollsAndKeepsLatestCandidates() async {
        let started = expectation(description: "first scan started")
        let finished = expectation(description: "latest snapshot delivered")
        let releaseFirst = DispatchSemaphore(value: 0)
        let scans = OSAllocatedUnfairLock(initialState: [Set<String>]())
        let original: Set<String> = ["original"]
        let latest: Set<String> = ["latest"]
        let reader = BadgeReader { candidates in
            let isFirst = scans.withLock {
                $0.append(candidates)
                return $0.count == 1
            }
            if isFirst {
                started.fulfill()
                _ = releaseFirst.wait(timeout: .now() + 3)
            }
            return BadgeReader.Snapshot(titles: Dictionary(uniqueKeysWithValues: candidates.map { ($0, "1") }))
        }

        var deliveries: [Set<String>] = []
        reader.read(titleCandidates: original) { deliveries.append(Set($0.titles.keys)) }
        await fulfillment(of: [started], timeout: 2)
        for _ in 0..<10 {
            reader.read(titleCandidates: original) { deliveries.append(Set($0.titles.keys)) }
        }
        reader.read(titleCandidates: latest) {
            deliveries.append(Set($0.titles.keys))
            finished.fulfill()
        }
        releaseFirst.signal()
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertEqual(scans.withLock { $0 }, [original, latest])
        XCTAssertEqual(deliveries, [original, latest])
    }
}
