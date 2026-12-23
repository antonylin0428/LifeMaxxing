import SwiftUI

/// A compact, month-navigable, GitHub-style activity grid for one goal -
/// shaded with the category's own accent color, never the mascot/XP
/// treatment, since this is about a single goal's consistency, not XP.
/// Built entirely on calendar-day strings (via PersonalGoalDateMath), never
/// raw `Date`/`TimeZone` arithmetic, so month length and weekday alignment
/// can't drift with the device's current timezone or DST.
struct GoalActivityHeatmap: View {
    let checkedInDates: Set<String>
    let accentColor: Color

    @State private var year: Int
    @State private var month: Int

    private let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]

    init(checkedInDates: Set<String>, accentColor: Color) {
        self.checkedInDates = checkedInDates
        self.accentColor = accentColor
        let today = PersonalGoalDateMath.dateComponents(from: Date().localDayString)
        _year = State(initialValue: today?.year ?? 2026)
        _month = State(initialValue: today?.month ?? 1)
    }

    private var isCurrentMonth: Bool {
        let today = PersonalGoalDateMath.dateComponents(from: Date().localDayString)
        return year == today?.year && month == today?.month
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { previousMonth() } label: {
                    Image(systemName: "chevron.left")
                        .font(Theme.font(13, .regular))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(PersonalGoalDateMath.monthTitle(year: year, month: month))
                    .font(Theme.font(14, .semibold))
                    .foregroundStyle(Theme.textPrimary)

                Spacer()

                Button { nextMonth() } label: {
                    Image(systemName: "chevron.right")
                        .font(Theme.font(13, .regular))
                        .foregroundStyle(isCurrentMonth ? Theme.textSecondary.opacity(0.3) : Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(isCurrentMonth)
            }

            HStack(spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(Theme.font(10, .regular))
                        .foregroundStyle(Theme.textSecondary.opacity(0.5))
                        .frame(maxWidth: .infinity)
                }
            }

            let cells = PersonalGoalDateMath.monthGrid(year: year, month: month)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    dayCell(cell)
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ cell: PersonalGoalDateMath.HeatmapDay) -> some View {
        if let day = cell.day, let dateString = cell.dateString {
            let isChecked = checkedInDates.contains(dateString)
            Text("\(day)")
                .font(Theme.font(11, .regular))
                .foregroundStyle(isChecked ? .white : Theme.textSecondary.opacity(0.6))
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isChecked ? accentColor.opacity(0.85) : Theme.surface)
                )
        } else {
            Color.clear.aspectRatio(1, contentMode: .fit)
        }
    }

    private func previousMonth() {
        month -= 1
        if month < 1 { month = 12; year -= 1 }
    }

    private func nextMonth() {
        guard !isCurrentMonth else { return }
        month += 1
        if month > 12 { month = 1; year += 1 }
    }
}
