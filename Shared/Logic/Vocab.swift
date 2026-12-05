import Foundation
import SwiftData
import WidgetKit

/// The app's core operations, shared by the app, the widget and the widget's buttons.
/// Every function takes a `ModelContext` so callers decide which thread/context to use.
enum Vocab {
    private static let dailyPickKey = "dailyPick"         // "<dayIndex>|<entryID>"
    private static let revealedKey = "revealedQuizID"     // widget flashcard flipped?
    private static let widgetCardKey = "widgetCardID"     // the card the widget is showing

    // MARK: - Looking things up

    static func entry(id: String, in context: ModelContext) -> Entry? {
        if let curated = WordLibrary.shared.byID[id] { return curated }
        return customEntry(id: id, in: context)?.entry
    }

    static func customEntry(id: String, in context: ModelContext) -> CustomEntry? {
        var descriptor = FetchDescriptor<CustomEntry>(predicate: #Predicate { $0.entryID == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func customEntries(in context: ModelContext) -> [Entry] {
        let descriptor = FetchDescriptor<CustomEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        var seen = Set<String>()
        return ((try? context.fetch(descriptor)) ?? []).compactMap { custom in
            guard seen.insert(custom.entryID).inserted else { return nil }
            return custom.entry
        }
    }

    /// Progress for every entry you've met, keyed by entry ID.
    ///
    /// If two devices introduced the same word before syncing, iCloud ends up
    /// with two records for it. We keep the one with more history and delete
    /// the other, so duplicates heal themselves the next time this runs.
    static func allStates(in context: ModelContext) -> [String: ReviewState] {
        let all = (try? context.fetch(FetchDescriptor<ReviewState>())) ?? []
        var result: [String: ReviewState] = [:]
        var removedDuplicates = false
        for state in all {
            guard let existing = result[state.entryID] else {
                result[state.entryID] = state
                continue
            }
            let keepNew = (state.timesCorrect + state.timesWrong, state.lastReviewed ?? .distantPast)
                > (existing.timesCorrect + existing.timesWrong, existing.lastReviewed ?? .distantPast)
            let (keep, drop) = keepNew ? (state, existing) : (existing, state)
            keep.introducedOn = min(keep.introducedOn, drop.introducedOn)
            context.delete(drop)
            result[state.entryID] = keep
            removedDuplicates = true
        }
        if removedDuplicates { try? context.save() }
        return result
    }

    static func state(for id: String, in context: ModelContext) -> ReviewState? {
        allStates(in: context)[id]
    }

    // MARK: - Today's word

    static func todaysEntry(in context: ModelContext, now: Date = .now) -> Entry? {
        let library = WordLibrary.shared
        let day = Rotation.dayIndex(for: now)

        if let stored = SharedConfig.defaults.string(forKey: dailyPickKey) {
            let parts = stored.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2, Int(parts[0]) == day, let entry = library.byID[parts[1]] {
                introduce(id: entry.id, in: context, now: now)
                return entry
            }
        }

        let startOfToday = Calendar.current.startOfDay(for: now)
        let introducedBefore = Set(allStates(in: context).values
            .filter { $0.introducedOn < startOfToday }
            .map(\.entryID))
        guard let id = Rotation.pickDaily(orderedIDs: library.rotation, dayIndex: day, introducedBeforeToday: introducedBefore),
              let entry = library.byID[id] else { return nil }

        SharedConfig.defaults.set("\(day)|\(id)", forKey: dailyPickKey)
        introduce(id: id, in: context, now: now)
        return entry
    }

    /// Adds an entry to your practice pool; it can come up for practice from tomorrow.
    static func introduce(id: String, in context: ModelContext, now: Date = .now) {
        guard state(for: id, in: context) == nil else { return }
        context.insert(ReviewState(entryID: id, introducedOn: now))
        try? context.save()
    }

    // MARK: - Practice

    /// Words you can practice now: everything you met before today, except today's word.
    static func practiceCandidates(in context: ModelContext, now: Date = .now) -> [Practice.Candidate] {
        let startOfToday = Calendar.current.startOfDay(for: now)
        let todayID = currentDailyPickID(now: now)
        return allStates(in: context).values
            .filter { $0.introducedOn < startOfToday && $0.entryID != todayID }
            .map(\.candidate)
    }

    /// The next word to practice, chosen by Practice (Thompson sampling).
    /// A word comes up at most once a day, so it never repeats within a session.
    static func nextPractice(in context: ModelContext, now: Date = .now, excluding: Set<String> = []) -> Entry? {
        var candidates = practiceCandidates(in: context, now: now)
        let skip = excluding.union(practicedToday(in: context, now: now))
        while !candidates.isEmpty {
            guard let id = Practice.pick(from: candidates, excluding: skip, now: now) else { return nil }
            if let entry = entry(id: id, in: context) { return entry }
            candidates.removeAll { $0.id == id }   // e.g. a deleted custom word
        }
        return nil
    }

    /// IDs of words already answered today (on any device).
    static func practicedToday(in context: ModelContext, now: Date = .now) -> Set<String> {
        let start = Calendar.current.startOfDay(for: now)
        let descriptor = FetchDescriptor<ReviewLog>(predicate: #Predicate { $0.reviewedAt >= start })
        return Set(((try? context.fetch(descriptor)) ?? []).map(\.entryID))
    }

    static func reviewsToday(in context: ModelContext, now: Date = .now) -> Int {
        let start = Calendar.current.startOfDay(for: now)
        let descriptor = FetchDescriptor<ReviewLog>(predicate: #Predicate { $0.reviewedAt >= start })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    static func grade(id: String, _ grade: Practice.Grade, in context: ModelContext, now: Date = .now) {
        guard let state = state(for: id, in: context) else { return }
        state.lastReviewed = now
        switch grade {
        case .correct: state.timesCorrect += 1
        case .missed: state.timesWrong += 1
        }
        context.insert(ReviewLog(entryID: id, reviewedAt: now, correct: grade == .correct))
        try? context.save()
        if SharedConfig.defaults.string(forKey: revealedKey) == id {
            SharedConfig.defaults.removeObject(forKey: revealedKey)
        }
        if SharedConfig.defaults.string(forKey: widgetCardKey) == id {
            SharedConfig.defaults.removeObject(forKey: widgetCardKey)   // the widget moves on
        }
        recordActivity(in: context, now: now)
        reloadWidgets()
    }

    /// The widget keeps showing the same card until you answer it, otherwise it
    /// would reshuffle on every timeline refresh.
    static func widgetCard(in context: ModelContext, now: Date = .now) -> Entry? {
        let candidates = practiceCandidates(in: context, now: now)
        if let stored = SharedConfig.defaults.string(forKey: widgetCardKey),
           candidates.contains(where: { $0.id == stored }),
           !practicedToday(in: context, now: now).contains(stored),
           let entry = entry(id: stored, in: context) {
            return entry
        }
        let next = nextPractice(in: context, now: now)
        SharedConfig.defaults.set(next?.id, forKey: widgetCardKey)
        return next
    }

    private static func currentDailyPickID(now: Date) -> String? {
        guard let stored = SharedConfig.defaults.string(forKey: dailyPickKey) else { return nil }
        let parts = stored.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, Int(parts[0]) == Rotation.dayIndex(for: now) else { return nil }
        return parts[1]
    }

    // MARK: - Streak

    /// Marks today as active. Safe to call often: it only writes once per day.
    static func recordActivity(in context: ModelContext, now: Date = .now) {
        let key = Streak.key(for: now)
        var descriptor = FetchDescriptor<ActivityDay>(predicate: #Predicate { $0.day == key })
        descriptor.fetchLimit = 1
        guard ((try? context.fetch(descriptor)) ?? []).isEmpty else { return }
        context.insert(ActivityDay(day: key))
        try? context.save()
        reloadWidgets()
    }

    static func streak(in context: ModelContext, now: Date = .now) -> Streak.Summary {
        let days = Set(((try? context.fetch(FetchDescriptor<ActivityDay>())) ?? []).map(\.day))
        return Streak.summary(activeDays: days, now: now)
    }

    // MARK: - Widget flashcard state

    static func isRevealed(_ id: String) -> Bool {
        SharedConfig.defaults.string(forKey: revealedKey) == id
    }

    static func setRevealed(_ id: String?) {
        SharedConfig.defaults.set(id, forKey: revealedKey)
    }

    // MARK: - Your own words

    /// Saves (or updates) a word you added and puts it in your review deck.
    @discardableResult
    static func saveCustom(_ draft: Entry, in context: ModelContext, now: Date = .now) -> Entry {
        var entry = draft
        entry.category = Entry.customCategory
        if entry.id.isEmpty || !entry.id.hasPrefix("my-") {
            entry.id = "my-" + Entry.makeID(for: entry.term)
        }
        if let existing = customEntry(id: entry.id, in: context) {
            existing.update(with: entry)
        } else {
            context.insert(CustomEntry(entry: entry))
        }
        try? context.save()
        introduce(id: entry.id, in: context, now: now)
        reloadWidgets()
        return entry
    }

    static func deleteCustom(id: String, in context: ModelContext) {
        let customs = (try? context.fetch(FetchDescriptor<CustomEntry>(predicate: #Predicate { $0.entryID == id }))) ?? []
        let states = (try? context.fetch(FetchDescriptor<ReviewState>(predicate: #Predicate { $0.entryID == id }))) ?? []
        customs.forEach(context.delete)
        states.forEach(context.delete)
        try? context.save()
        reloadWidgets()
    }

    // MARK: - Widget snapshot

    struct Snapshot {
        var today: Entry?
        var quiz: Entry?
        var quizRevealed = false
        var reviewsToday = 0
        /// How many words can be practiced at all (met before today).
        var poolSize = 0
        var streak = 0

        var goal: Int { Practice.goal(poolSize: poolSize) }
    }

    static func snapshot(now: Date = .now) -> Snapshot {
        let context = ModelContext(DataStore.container)
        let today = todaysEntry(in: context, now: now)
        let reviews = reviewsToday(in: context, now: now)
        let pool = practiceCandidates(in: context, now: now).count
        // The widget offers practice only until today's goal is met.
        let quiz = Practice.goalOpen(reviewsToday: reviews, poolSize: pool) ? widgetCard(in: context, now: now) : nil
        return Snapshot(
            today: today,
            quiz: quiz,
            quizRevealed: quiz.map { isRevealed($0.id) } ?? false,
            reviewsToday: reviews,
            poolSize: pool,
            streak: streak(in: context, now: now).current
        )
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
