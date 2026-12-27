import PeeGridCore
import SwiftUI

struct GridDetailView: View {
    let title: String
    let snapshot: GridSnapshot
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var viewMode: GridViewMode = .weekly

    enum GridViewMode {
        case weekly
        case daily
    }

    var body: some View {
        VStack(spacing: 0) {
            progressHeader
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(PeeGridTheme.surface(for: colorScheme))

            Divider()

            Group {
                switch viewMode {
                case .weekly:
                    WeeklyGridView(snapshot: snapshot, onInspectWeeklyMinute: onInspectWeeklyMinute)
                case .daily:
                    DailyGridView(snapshot: snapshot)
                }
            }
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var progressHeader: some View {
        HStack(spacing: 10) {
            modeButton(
                mode: .weekly,
                title: "Haftanın Tamamı",
                filled: snapshot.weeklyFilledCount,
                target: GridConstants.weeklyCellCount,
                percent: snapshot.weeklyProgressPercent,
                isComplete: snapshot.weeklyAchievement.isActive
            )

            modeButton(
                mode: .daily,
                title: "Günün Tamamı",
                filled: snapshot.dailyFilledCount,
                target: GridConstants.dailyCellCount,
                percent: snapshot.dailyProgressPercent,
                isComplete: snapshot.dailyAchievement.isActive
            )
        }
    }

    private func modeButton(
        mode: GridViewMode,
        title: String,
        filled: Int,
        target: Int,
        percent: Double,
        isComplete: Bool
    ) -> some View {
        let isSelected = viewMode == mode
        return Button {
            HapticFeedback.selection()
            viewMode = mode
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if isComplete {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption2)
                            .foregroundStyle(PeeGridTheme.accent)
                    }
                }
                .foregroundStyle(isSelected ? .primary : .secondary)

                Text(PeeGridFormatting.percent(percent))
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Text("\(PeeGridFormatting.integer(filled)) / \(PeeGridFormatting.integer(target))")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.22)
                            : PeeGridTheme.background(for: colorScheme)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? PeeGridTheme.accent : PeeGridTheme.subtleBorder(for: colorScheme),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
