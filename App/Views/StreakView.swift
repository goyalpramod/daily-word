import SwiftUI
import SwiftData

/// The last seven days as dots, plus one plain sentence. Reads live from SwiftData,
/// so it updates the moment you open today's word or answer a review.
struct StreakView: View {
    @Query private var days: [ActivityDay]

    private var summary: Streak.Summary {
        Streak.summary(activeDays: Set(days.map(\.day)))
    }

    var body: some View {
        StreakStrip(summary: summary)
    }
}
