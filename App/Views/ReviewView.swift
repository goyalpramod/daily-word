import SwiftUI
import SwiftData

/// One word at a time, picked by Practice: weak and rarely-seen words come up
/// often, words you know well come up rarely. Aim for a few a day; keep going if you like.
struct ReviewView: View {
    @Environment(\.modelContext) private var context
    @Query private var logs: [ReviewLog]
    @State private var current: Entry?
    @State private var revealed = false
    @State private var keepGoing = false
    @State private var loaded = false
    @State private var poolSize = 0

    private var goal: Int { Practice.goal(poolSize: poolSize) }

    private var reviewsToday: Int {
        let start = Calendar.current.startOfDay(for: .now)
        return logs.filter { $0.reviewedAt >= start }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if !loaded {
                    Color.clear
                } else if poolSize == 0 {
                    nothingYet
                } else if let current, Practice.goalOpen(reviewsToday: reviewsToday, poolSize: poolSize) || keepGoing {
                    card(current)
                } else {
                    // Goal reached, or every word you know has been practiced today.
                    doneForToday(canContinue: current != nil)
                }
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: EntryRoute.self) { EntryDetailView(entryID: $0.id) }
        }
        .onAppear {
            poolSize = Vocab.practiceCandidates(in: context).count
            if current == nil { current = Vocab.nextPractice(in: context) }
            loaded = true
        }
    }

    private func card(_ entry: Entry) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(min(reviewsToday, goal)), total: Double(max(goal, 1)))
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
                Text(reviewsToday < goal
                     ? "\(reviewsToday) of \(goal) today"
                     : "\(reviewsToday) of \(poolSize) words today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 12)

            Spacer()

            VStack(alignment: .leading, spacing: 18) {
                Text(entry.term)
                    .font(Theme.headword(entry.term.count > 14 ? 38 : 50))
                    .tracking(-0.5)
                    .fixedSize(horizontal: false, vertical: true)
                if revealed {
                    Text(entry.definition)
                        .font(Theme.definition)
                        .lineSpacing(5)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                    if let example = entry.example {
                        Text("“\(example)”")
                            .font(Theme.example)
                            .foregroundStyle(.secondary)
                            .transition(.opacity)
                    }
                    NavigationLink("Origin & related words", value: EntryRoute(id: entry.id))
                        .font(.callout)
                } else {
                    Text("Do you remember what it means? Tap to check.")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.25)) { revealed = true } }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(revealed ? "" : "Shows the meaning")

            Spacer()

            HStack(spacing: 12) {
                Button { grade(entry, .missed) } label: {
                    Text("Missed").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("1", modifiers: [])
                Button { grade(entry, .correct) } label: {
                    Text("Got it").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("2", modifiers: [])
            }
            .controlSize(.large)
            .opacity(revealed ? 1 : 0)
            .disabled(!revealed)
            .padding(.bottom, 24)
        }
        .pageColumn()
    }

    private func doneForToday(canContinue: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Done for today.")
                .font(Theme.headword(36))
            Text(canContinue
                 ? "You practiced \(reviewsToday) words. Words you missed will come up more often."
                 : "You've practiced every word you know today. New words join your practice the day after you learn them.")
                .font(Theme.body)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
            StreakView().padding(.top, 20)
            if canContinue {
                Button("Keep practicing") { keepGoing = true }
                    .buttonStyle(.bordered)
                    .padding(.top, 12)
            }
        }
        .pageColumn()
        .frame(maxHeight: .infinity)
    }

    private var nothingYet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nothing to practice yet.")
                .font(Theme.headword(36))
            Text("Each word you learn joins your practice from the next day.")
                .font(Theme.body)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
        }
        .pageColumn()
        .frame(maxHeight: .infinity)
    }

    private func grade(_ entry: Entry, _ grade: Practice.Grade) {
        Vocab.grade(id: entry.id, grade, in: context)
        withAnimation(.easeInOut(duration: 0.2)) {
            revealed = false
            current = Vocab.nextPractice(in: context, excluding: [entry.id])
        }
    }
}
