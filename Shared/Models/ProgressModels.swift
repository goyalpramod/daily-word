import Foundation
import SwiftData

// These models sync through iCloud (CloudKit). CloudKit has rules that shape them:
// every property needs a default value, and unique constraints aren't allowed.
// That's why duplicates are cleaned up in code (see Vocab.state(for:)) rather
// than prevented by the database.

/// Your learning progress for one entry (curated or custom).
@Model
final class ReviewState {
    var entryID: String = ""
    var introducedOn: Date = Date.now
    var timesCorrect: Int = 0
    var timesWrong: Int = 0
    var lastReviewed: Date?

    // Unused since build 3 (practice is now picked by Practice.swift, not due dates).
    // Kept so the iCloud schema only ever grows; removing fields isn't allowed in production.
    var dueDate: Date = Date.now
    var intervalDays: Int = 0
    var ease: Double = 2.5
    var streak: Int = 0

    init(entryID: String, introducedOn: Date) {
        self.entryID = entryID
        self.introducedOn = introducedOn
    }

    var strength: Double { Practice.strength(correct: timesCorrect, missed: timesWrong) }

    var candidate: Practice.Candidate {
        .init(id: entryID, correct: timesCorrect, missed: timesWrong, lastSeen: lastReviewed ?? introducedOn)
    }
}

/// One answer in a review. Append-only, so records from different devices never
/// conflict, and "how many reviews today" is just a count.
@Model
final class ReviewLog {
    var entryID: String = ""
    var reviewedAt: Date = Date.now
    var correct: Bool = false

    init(entryID: String, reviewedAt: Date, correct: Bool) {
        self.entryID = entryID
        self.reviewedAt = reviewedAt
        self.correct = correct
    }
}

/// A day you were active (opened today's word or answered a review).
/// The streak is computed from these; see Streak.swift.
@Model
final class ActivityDay {
    var day: String = ""          // "2026-11-25"
    var recordedAt: Date = Date.now

    init(day: String) {
        self.day = day
    }
}

/// A word or phrase you added yourself. The full `Entry` is stored as JSON so
/// the schema can evolve without SwiftData/CloudKit migrations.
@Model
final class CustomEntry {
    var entryID: String = ""
    var term: String = ""
    var createdAt: Date = Date.now
    var payload: Data = Data()

    init(entry: Entry) {
        self.entryID = entry.id
        self.term = entry.term
        self.payload = (try? JSONEncoder().encode(entry)) ?? Data()
    }

    var entry: Entry? { try? JSONDecoder().decode(Entry.self, from: payload) }

    func update(with entry: Entry) {
        term = entry.term
        payload = (try? JSONEncoder().encode(entry)) ?? payload
    }
}
