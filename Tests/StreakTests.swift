import XCTest

final class StreakTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    func keys(_ dates: [Date]) -> Set<String> { Set(dates.map { Streak.key(for: $0, calendar: cal) }) }

    func testNoActivity() {
        let s = Streak.summary(activeDays: [], now: date(2026, 11, 25), calendar: cal)
        XCTAssertEqual(s.current, 0)
        XCTAssertEqual(s.longest, 0)
        XCTAssertFalse(s.doneToday)
        XCTAssertEqual(s.week.count, 7)
    }

    func testConsecutiveDaysIncludingToday() {
        let days = keys([date(2026, 11, 23), date(2026, 11, 24), date(2026, 11, 25)])
        let s = Streak.summary(activeDays: days, now: date(2026, 11, 25), calendar: cal)
        XCTAssertEqual(s.current, 3)
        XCTAssertTrue(s.doneToday)
    }

    func testStreakStaysAliveUntilTodayEnds() {
        // Active yesterday and the day before, not yet today: still a 2-day streak.
        let days = keys([date(2026, 11, 23), date(2026, 11, 24)])
        let s = Streak.summary(activeDays: days, now: date(2026, 11, 25, hour: 8), calendar: cal)
        XCTAssertEqual(s.current, 2)
        XCTAssertFalse(s.doneToday)
    }

    func testGapResetsCurrentButKeepsLongest() {
        let days = keys([date(2026, 11, 10), date(2026, 11, 11), date(2026, 11, 12), date(2026, 11, 13),
                         date(2026, 11, 25)])
        let s = Streak.summary(activeDays: days, now: date(2026, 11, 25), calendar: cal)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.longest, 4)
    }

    func testMissingYesterdayBreaksStreak() {
        let days = keys([date(2026, 11, 22), date(2026, 11, 23)])
        let s = Streak.summary(activeDays: days, now: date(2026, 11, 25), calendar: cal)
        XCTAssertEqual(s.current, 0)
        XCTAssertEqual(s.longest, 2)
    }

    func testAcrossMonthBoundary() {
        let days = keys([date(2026, 11, 30), date(2026, 12, 1)])
        let s = Streak.summary(activeDays: days, now: date(2026, 12, 1), calendar: cal)
        XCTAssertEqual(s.current, 2)
        XCTAssertEqual(s.longest, 2)
    }

    func testWeekStripMarksActiveDays() {
        let days = keys([date(2026, 11, 19), date(2026, 11, 25)])
        let s = Streak.summary(activeDays: days, now: date(2026, 11, 25), calendar: cal)
        XCTAssertEqual(s.week.map(\.active), [true, false, false, false, false, false, true])
    }

    func testKeyRoundTrip() {
        let d = date(2026, 1, 5)
        XCTAssertEqual(Streak.key(for: d, calendar: cal), "2026-01-05")
        XCTAssertEqual(Streak.date(fromKey: "2026-01-05", calendar: cal), cal.startOfDay(for: d))
    }
}
