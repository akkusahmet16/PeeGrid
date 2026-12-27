import PeeGridCore
import SwiftUI

struct GridDetailView: View {
    let title: String
    let snapshot: GridSnapshot
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var modeSelectionNamespace
    @State private var viewMode: GridViewMode = .weekly

    enum GridViewMode: Hashable {
        case weekly
        case daily
    }

    var body: some View {
        VStack(spacing: 0) {
            modeTray
                .padding(.horizontal, PeeGridSpacing.m)
                .padding(.vertical, PeeGridSpacing.s)
                .background(PeeGridTheme.background(for: colorScheme))

            Rectangle()
                .fill(PeeGridTheme.subtleBorder(for: colorScheme))
                .frame(height: 0.5)

            Group {
                switch viewMode {
                case .weekly:
                    WeeklyGridView(snapshot: snapshot, onInspectWeeklyMinute: onInspectWeeklyMinute)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
                case .daily:
                    DailyGridView(snapshot: snapshot)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
                }
            }
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: viewMode)
    }

    private var modeTray: some View {
        HStack(spacing: PeeGridSpacing.xs) {
            GridModeSegmentButton(
                title: "Haftanın Tamamı",
                filled: snapshot.weeklyFilledCount,
                target: GridConstants.weeklyCellCount,
                percent: snapshot.weeklyProgressPercent,
                isComplete: snapshot.weeklyAchievement.isActive,
                isSelected: viewMode == .weekly,
                namespace: modeSelectionNamespace
            ) {
                selectMode(.weekly)
            }

            GridModeSegmentButton(
                title: "Günün Tamamı",
                filled: snapshot.dailyFilledCount,
                target: GridConstants.dailyCellCount,
                percent: snapshot.dailyProgressPercent,
                isComplete: snapshot.dailyAchievement.isActive,
                isSelected: viewMode == .daily,
                namespace: modeSelectionNamespace
            ) {
                selectMode(.daily)
            }
        }
        .padding(PeeGridSpacing.xs)
        .background(
            RoundedRectangle(cornerRadius: PeeGridRadius.tray, style: .continuous)
                .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: PeeGridRadius.tray, style: .continuous)
                .strokeBorder(PeeGridTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
        )
    }

    private func selectMode(_ mode: GridViewMode) {
        guard viewMode != mode else { return }
        if reduceMotion {
            viewMode = mode
        } else {
            withAnimation(PeeGridMotion.snappyState) {
                viewMode = mode
            }
        }
    }
}

private struct GridModeSegmentButton: View {
    let title: String
    let filled: Int
    let target: Int
    let percent: Double
    let isComplete: Bool
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: PeeGridSpacing.xs) {
                HStack(spacing: PeeGridSpacing.xs) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if isComplete {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                    }
                }
                .foregroundStyle(isSelected ? .primary : .secondary)

                Text(PeeGridFormatting.percent(percent))
                    .font(.title3.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)

                Text("\(PeeGridFormatting.integer(filled)) / \(PeeGridFormatting.integer(target))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PeeGridSpacing.sm)
            .padding(.vertical, PeeGridSpacing.s)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                        .fill(PeeGridTheme.surface(for: colorScheme))
                        .overlay(
                            RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                .strokeBorder(PeeGridTheme.accent, lineWidth: 1.25)
                        )
                        .shadow(
                            color: PeeGridTheme.cardShadow(for: colorScheme),
                            radius: 6,
                            x: 0,
                            y: 2
                        )
                        .matchedGeometryEffect(id: "activeMode", in: namespace)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.98))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
