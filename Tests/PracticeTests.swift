import XCTest

final class PracticeTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func daysAgo(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }

    /// Picks `trials` times and counts how often each id wins.
    func tally(_ candidates: [Practice.Candidate], trials: Int = 4000, excluding: Set<String> = []) -> [String: Int] {
        var rng = SeededGenerator(seed: 42)
        var counts: [String: Int] = [:]
        for _ in 0..<trials {
            if let id = Practice.pick(from: candidates, excluding: excluding, now: now, using: &rng) {
                counts[id, default: 0] += 1
            }
        }
        return counts
    }

    func testWeakWordsComeUpMoreThanStrongOnes() {
        let counts = tally([
            .init(id: "weak", correct: 2, missed: 6, lastSeen: daysAgo(1)),
            .init(id: "strong", correct: 12, missed: 0, lastSeen: daysAgo(1)),
        ])
        XCTAssertGreaterThan(counts["weak", default: 0], counts["strong", default: 0] * 5)
    }

    func testStrongWordsStillComeUpSometimes() {
        let counts = tally([
            .init(id: "weak", correct: 3, missed: 3, lastSeen: daysAgo(1)),
            .init(id: "strong", correct: 8, missed: 0, lastSeen: daysAgo(1)),
        ])
        XCTAssertGreaterThan(counts["strong", default: 0], 0, "mastered words should never disappear entirely")
    }

    func testUnpracticedWordsGetExplored() {
        // A brand-new word (no history) vs one you know fairly well.
        let counts = tally([
            .init(id: "new", correct: 0, missed: 0, lastSeen: daysAgo(1)),
            .init(id: "known", correct: 6, missed: 1, lastSeen: daysAgo(1)),
        ])
        XCTAssertGreaterThan(counts["new", default: 0], counts["known", default: 0])
    }

    func testLongUnseenWordsDriftBackUp() {
        let recent = Practice.Candidate(id: "recent", correct: 8, missed: 1, lastSeen: daysAgo(1))
        let forgotten = Practice.Candidate(id: "forgotten", correct: 8, missed: 1, lastSeen: daysAgo(90))
        let counts = tally([recent, forgotten])
        XCTAssertGreaterThan(counts["forgotten", default: 0], counts["recent", default: 0])
    }

    func testExcludedWordsAreNeverPicked() {
        let a = Practice.Candidate(id: "a", correct: 0, missed: 5, lastSeen: daysAgo(1))
        let b = Practice.Candidate(id: "b", correct: 5, missed: 0, lastSeen: daysAgo(1))
        XCTAssertNil(tally([a, b], trials: 500, excluding: ["a"])["a"], "practiced-today words must not repeat")
        XCTAssertTrue(tally([a], trials: 10, excluding: ["a"]).isEmpty, "nothing left → no pick, not a repeat")
    }

    func testWidgetStopsAtTheDailyGoal() {
        XCTAssertTrue(Practice.goalOpen(reviewsToday: 4, poolSize: 40))
        XCTAssertFalse(Practice.goalOpen(reviewsToday: 5, poolSize: 40), "after 5 the widget shows Done")
        XCTAssertFalse(Practice.goalOpen(reviewsToday: 9, poolSize: 40))
        XCTAssertFalse(Practice.goalOpen(reviewsToday: 2, poolSize: 2), "small pool: goal is the pool size")
        XCTAssertFalse(Practice.goalOpen(reviewsToday: 0, poolSize: 0))
    }

    func testGoalNeverExceedsPool() {
        XCTAssertEqual(Practice.goal(poolSize: 0), 0)
        XCTAssertEqual(Practice.goal(poolSize: 2), 2)
        XCTAssertEqual(Practice.goal(poolSize: 40), Practice.dailyGoal)
    }

    func testDailySessionNeverRepeatsAWord() {
        // Simulate a day: pick, mark practiced, repeat until the pool runs out.
        let pool = (0..<4).map { Practice.Candidate(id: "w\($0)", correct: $0, missed: 3 - $0, lastSeen: daysAgo(2)) }
        var rng = SeededGenerator(seed: 9)
        var practiced = Set<String>()
        while let id = Practice.pick(from: pool, excluding: practiced, now: now, using: &rng) {
            XCTAssertFalse(practiced.contains(id))
            practiced.insert(id)
        }
        XCTAssertEqual(practiced.count, pool.count)
    }

    func testEmptyPoolPicksNothing() {
        var rng = SeededGenerator(seed: 1)
        XCTAssertNil(Practice.pick(from: [], now: now, using: &rng))
    }

    func testBetaSamplerHasTheRightMean() {
        var rng = SeededGenerator(seed: 7)
        let n = 20_000
        let mean = (0..<n).map { _ in Practice.sampleBeta(a: 3, b: 7, using: &rng) }.reduce(0, +) / Double(n)
        XCTAssertEqual(mean, 0.3, accuracy: 0.01)   // Beta(3,7) mean = 3/10
    }

    func testStrength() {
        XCTAssertEqual(Practice.strength(correct: 0, missed: 0), 0)
        XCTAssertLessThan(Practice.strength(correct: 1, missed: 0), 0.3, "one lucky answer isn't mastery")
        XCTAssertGreaterThan(Practice.strength(correct: 10, missed: 0), 0.85)
        XCTAssertLessThan(Practice.strength(correct: 3, missed: 7), 0.4)
    }
}

final class RotationTests: XCTestCase {
    let ids = (0..<50).map { "word-\($0)" }

    func testStableHashIsDeterministic() {
        XCTAssertEqual(Rotation.stableHash("ameliorate"), Rotation.stableHash("ameliorate"))
        XCTAssertEqual(Rotation.order(ids), Rotation.order(ids.reversed()))
    }

    func testConsecutiveDaysGiveDifferentWords() {
        let order = Rotation.order(ids)
        var introduced = Set<String>()
        var seen = [String]()
        for day in 100..<130 {
            let id = Rotation.pickDaily(orderedIDs: order, dayIndex: day, introducedBeforeToday: introduced)!
            seen.append(id)
            introduced.insert(id)
        }
        XCTAssertEqual(Set(seen).count, seen.count, "no repeats while unseen words remain")
    }

    func testWordIntroducedTodayIsNotSkipped() {
        // Another device already introduced today's word; this device must agree.
        let order = Rotation.order(ids)
        let first = Rotation.pickDaily(orderedIDs: order, dayIndex: 7, introducedBeforeToday: [])
        let again = Rotation.pickDaily(orderedIDs: order, dayIndex: 7, introducedBeforeToday: [])
        XCTAssertEqual(first, again)
    }

    func testSkipsWordsLearnedOnEarlierDays() {
        let order = Rotation.order(ids)
        let natural = Rotation.pickDaily(orderedIDs: order, dayIndex: 3, introducedBeforeToday: [])!
        let next = Rotation.pickDaily(orderedIDs: order, dayIndex: 3, introducedBeforeToday: [natural])!
        XCTAssertNotEqual(natural, next)
    }

    func testMakeID() {
        XCTAssertEqual(Entry.makeID(for: "Devil's advocate"), "devils-advocate")
        XCTAssertEqual(Entry.makeID(for: "tête-à-tête"), "tete-a-tete")
        XCTAssertEqual(Entry.makeID(for: "  by the same token "), "by-the-same-token")
    }
}
