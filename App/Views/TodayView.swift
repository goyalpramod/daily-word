import SwiftUI
import SwiftData

/// Today's word as a full page, with a quiet way into practice at the bottom.
struct TodayView: View {
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var states: [ReviewState]
    @Query private var logs: [ReviewLog]

    @State private var today: Entry?
    @State private var bonus: BonusWord?
    @State private var lookup: LookupTerm?

    private var reviewsToday: Int {
        let start = Calendar.current.startOfDay(for: .now)
        return logs.filter { $0.reviewedAt >= start }.count
    }

    /// Words you can practice: met before today. They join practice the day after you meet them.
    private var poolSize: Int {
        let start = Calendar.current.startOfDay(for: .now)
        return Set(states.filter { $0.introducedOn < start && $0.entryID != today?.id }.map(\.entryID)).count
    }
    private var hasPastWords: Bool { poolSize > 0 }
    private var goal: Int { Practice.goal(poolSize: poolSize) }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.todayPath) {
            ScrollView {
                if let today {
                    EntryPage(
                        entry: today,
                        caption: Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                        onLookUp: { lookup = LookupTerm(term: $0) }
                    ) {
                        footer
                    }
                    .pageColumn()
                    .padding(.vertical, 32)
                }
            }
            .scrollIndicators(.hidden)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: EntryRoute.self) { EntryDetailView(entryID: $0.id) }
            .modifier(LookupSheet(term: $lookup))
        }
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider().padding(.bottom, 10)
            StreakView().padding(.bottom, 12)
            if !hasPastWords {
                Text("Past words join your practice from tomorrow.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Button { router.tab = .review } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(reviewsToday < goal ? "Practice past words" : "Practice more")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                        Text(reviewsToday < goal
                             ? "\(reviewsToday) of \(goal) today"
                             : "Today's practice is done.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            if let bonus {
                Button {
                    if let curated = WordLibrary.shared.entry(matchingTerm: bonus.term) {
                        router.todayPath.append(EntryRoute(id: curated.id))
                    } else {
                        lookup = LookupTerm(term: bonus.term)
                    }
                } label: {
                    (Text("Also today on Wiktionary: ").foregroundStyle(.secondary)
                     + Text(bonus.term).font(.system(.subheadline, design: .serif).italic()).foregroundStyle(Color.accentColor))
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    private func load() async {
        today = Vocab.todaysEntry(in: context)
        Vocab.recordActivity(in: context)
        Vocab.reloadWidgets()
        bonus = await BonusWordService().todaysWord()
    }
}
