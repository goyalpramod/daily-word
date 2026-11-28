import Foundation

/// Daily streaks, computed from the set of days you were active.
///
/// We store *days*, not a counter: each device records "I was active on 2026-11-25",
/// iCloud merges the sets, and the streak is recalculated. Two devices can never
/// disagree, and duplicates don't matter.
enum Streak {
    struct Summary: Equatable {
        /// Consecutive active days ending today, or ending yesterday if today isn't done yet.
        var current: Int
        var longest: Int
        var doneToday: Bool
        /// The last 7 days, oldest first: (day, wasActive).
        var week: [(date: Date, active: Bool)]

        static func == (a: Summary, b: Summary) -> Bool {
            a.current == b.current && a.longest == b.longest && a.doneToday == b.doneToday
                && a.week.map(\.active) == b.week.map(\.active)
        }
    }

    /// "2026-11-25" in the given calendar. Stable across locales.
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func summary(activeDays: Set<String>, now: Date = .now, calendar: Calendar = .current) -> Summary {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        func isActive(_ date: Date) -> Bool { activeDays.contains(key(for: date, calendar: calendar)) }

        let doneToday = isActive(today)
        // A streak stays alive until the end of today, so start counting from yesterday if needed.
        var cursor = doneToday ? 0 : -1
        var current = 0
        while isActive(day(cursor)) {
            current += 1
            cursor -= 1
        }

        // Longest run anywhere in history.
        let dates = activeDays.compactMap { date(fromKey: $0, calendar: calendar) }.sorted()
        var longest = 0, run = 0
        var previous: Date?
        for d in dates {
            if let p = previous, calendar.dateComponents([.day], from: p, to: d).day == 1 {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = d
        }

        let week = (-6...0).map { (date: day($0), active: isActive(day($0))) }
        return Summary(current: current, longest: max(longest, current), doneToday: doneToday, week: week)
    }

    static func date(fromKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
