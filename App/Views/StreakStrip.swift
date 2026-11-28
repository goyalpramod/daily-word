import SwiftUI

/// The last seven days as dots, plus one plain sentence.
struct StreakStrip: View {
    let summary: Streak.Summary

    var body: some View {
        let s = summary
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ForEach(Array(s.week.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 6) {
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Circle()
                            .fill(day.active ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.18)))
                            .overlay {
                                if index == s.week.count - 1 && !day.active {
                                    Circle().strokeBorder(.tint, lineWidth: 1.5)
                                }
                            }
                            .frame(width: 12, height: 12)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Active \(s.week.filter(\.active).count) of the last 7 days")

            Text(sentence(s))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func sentence(_ s: Streak.Summary) -> String {
        switch (s.current, s.doneToday) {
        case (0, _):
            return "Open Daily Word each day to build a streak."
        case (1, true):
            return "Day one. Come back tomorrow to keep it going."
        case (let n, true):
            return n >= s.longest && n > 2 ? "\(n) days in a row. Your best yet." : "\(n) days in a row."
        case (let n, false):
            return "\(n) days in a row. Today keeps it going."
        }
    }
}
