import Foundation

/// Chooses which past word to practice next, like a multi-armed bandit.
///
/// Each word is an "arm". We want to pull the arms you're weak on most often,
/// try words you've barely practiced, and still revisit words you know well now
/// and then. Thompson sampling does exactly that:
///
///  1. For each word, draw a random "chance you'll miss it" from
///     Beta(misses + 1, rights + 1). A word you often miss tends to draw high;
///     a word you always get right tends to draw low but occasionally draws high;
///     a word with little history has a wide spread, so it gets explored.
///  2. Add a small boost that grows with days since you last saw it, because
///     memory fades even for words you once knew.
///  3. Show the word with the highest score.
///
/// Plus a small exploration slice: 10% of the time the pick is uniformly random,
/// so even a word you've nailed a dozen times keeps a real (small) chance of coming up.
/// Without it, a mastered word almost never out-draws the rest.
enum Practice {
    enum Grade { case correct, missed }

    struct Candidate: Equatable {
        var id: String
        var correct: Int
        var missed: Int
        /// Last review, or the day you met it if it has never been reviewed.
        var lastSeen: Date
    }

    /// Reviews a day before the app says "done for today" (you can keep going).
    static let dailyGoal = 5

    /// Each word comes up at most once a day, so the goal can't exceed how many words you have.
    static func goal(poolSize: Int) -> Int { min(dailyGoal, poolSize) }

    /// Whether today's goal is still open. The widget stops here; the app lets you choose to keep going.
    static func goalOpen(reviewsToday: Int, poolSize: Int) -> Bool {
        reviewsToday < goal(poolSize: poolSize)
    }
    /// Largest boost for a long-unseen word, on the same 0…1 scale as the miss chance.
    static let forgettingBoost = 0.3
    /// Days for the boost to reach ~63% of its maximum.
    static let forgettingDays = 30.0
    /// Share of picks that ignore history entirely and choose any past word at random.
    static let exploreRate = 0.1

    static func pick<R: RandomNumberGenerator>(from candidates: [Candidate], excluding excluded: Set<String> = [],
                                               now: Date = .now, using rng: inout R) -> String? {
        let pool = candidates.filter { !excluded.contains($0.id) }
        if !pool.isEmpty, Double.random(in: 0..<1, using: &rng) < exploreRate {
            return pool.randomElement(using: &rng)?.id
        }
        var best: (id: String, score: Double)?
        for c in candidates where !excluded.contains(c.id) {
            let score = score(c, now: now, using: &rng)
            if best == nil || score > best!.score { best = (c.id, score) }
        }
        // Everything excluded (e.g. every word already practiced today) → nothing to show.
        return best?.id
    }

    static func pick(from candidates: [Candidate], excluding excluded: Set<String> = [], now: Date = .now) -> String? {
        var rng = SystemRandomNumberGenerator()
        return pick(from: candidates, excluding: excluded, now: now, using: &rng)
    }

    static func score<R: RandomNumberGenerator>(_ c: Candidate, now: Date, using rng: inout R) -> Double {
        let missChance = sampleBeta(a: c.missed + 1, b: c.correct + 1, using: &rng)
        let days = max(0, now.timeIntervalSince(c.lastSeen) / 86_400)
        return missChance + forgettingBoost * (1 - exp(-days / forgettingDays))
    }

    /// How well you know a word, 0…1, for the UI: your accuracy (smoothed so one
    /// lucky answer isn't "mastered"), discounted until there's enough history.
    static func strength(correct: Int, missed: Int) -> Double {
        let n = correct + missed
        guard n > 0 else { return 0 }
        let accuracy = Double(correct + 1) / Double(n + 2)
        return accuracy * min(1, Double(n) / 6)
    }

    // MARK: - Sampling

    /// Beta(a, b) via two Gamma draws. a and b are small positive integers here.
    static func sampleBeta<R: RandomNumberGenerator>(a: Int, b: Int, using rng: inout R) -> Double {
        let x = sampleGamma(shape: a, using: &rng)
        let y = sampleGamma(shape: b, using: &rng)
        return x / (x + y)
    }

    /// Gamma(k, 1) for integer k: the sum of k exponential draws.
    /// Shapes are capped; beyond ~200 reviews the Beta is already very narrow.
    static func sampleGamma<R: RandomNumberGenerator>(shape: Int, using rng: inout R) -> Double {
        var sum = 0.0
        for _ in 0..<min(max(shape, 1), 200) {
            sum -= log(Double.random(in: Double.ulpOfOne..<1, using: &rng))
        }
        return sum
    }
}

/// A small seeded generator (SplitMix64) so tests are repeatable.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
