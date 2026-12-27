import PeeGridCore
import SwiftUI

struct PeeGridCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let padding: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(PeeGridTheme.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PeeGridTheme.specularRimGradient(for: colorScheme), lineWidth: 0.75)
            )
            .shadow(
                color: PeeGridTheme.cardShadow(for: colorScheme),
                radius: colorScheme == .dark ? 12 : 10,
                x: 0,
                y: colorScheme == .dark ? 6 : 4
            )
    }
}

extension View {
    func peeGridCard(
        cornerRadius: CGFloat = PeeGridRadius.card,
        padding: CGFloat = PeeGridSpacing.m
    ) -> some View {
        modifier(PeeGridCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

struct TactileScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? pressedScale : 1.0))
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(reduceMotion ? nil : PeeGridMotion.tactilePress, value: configuration.isPressed)
    }
}

struct PrecisionProgressBar: View {
    let filled: Int
    let target: Int
    var height: CGFloat = 6

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private var fraction: Double {
        guard target > 0 else { return 0 }
        return min(1.0, max(0.0, Double(filled) / Double(target)))
    }

    var body: some View {
        GeometryReader { geometry in
            let minVisibleWidth: CGFloat = filled > 0 ? 6 : 0
            let barWidth = min(geometry.size.width, max(minVisibleWidth, geometry.size.width * fraction))

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(PeeGridTheme.track(for: colorScheme))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                differentiateWithoutColor ? Color.primary.opacity(0.28) : Color.clear,
                                lineWidth: differentiateWithoutColor ? 0.75 : 0
                            )
                    )

                if filled > 0 {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    PeeGridTheme.accentHighlight,
                                    PeeGridTheme.accent,
                                    PeeGridTheme.color(for: .level4, scheme: colorScheme)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: barWidth)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    differentiateWithoutColor ? Color.primary.opacity(0.55) : Color.white.opacity(0.22),
                                    lineWidth: differentiateWithoutColor ? 1 : 0.5
                                )
                        )
                }
            }
            .animation(reduceMotion ? nil : PeeGridMotion.snappyState, value: filled)
        }
        .frame(height: height)
    }
}

struct ProgressRowView: View {
    let title: String
    let filled: Int
    let target: Int
    let percent: Double
    let isComplete: Bool
    var isCompact: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? PeeGridSpacing.xs : PeeGridSpacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: PeeGridSpacing.s) {
                HStack(spacing: PeeGridSpacing.xs) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    if isComplete {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                            .accessibilityLabel("Tamamlandı")
                    }
                }

                Spacer(minLength: PeeGridSpacing.xs)

                Text(PeeGridFormatting.percent(percent))
                    .font(.subheadline.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
            }

            PrecisionProgressBar(filled: filled, target: target, height: isCompact ? 5 : 6)

            Text("\(PeeGridFormatting.integer(filled)) / \(PeeGridFormatting.integer(target)) dakika")
                .font(.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(PeeGridFormatting.integer(filled)) bölü \(PeeGridFormatting.integer(target)), \(PeeGridFormatting.percent(percent))")
    }
}

struct IntensityLegendView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private func label(for tier: IntensityTier) -> String {
        switch tier {
        case .empty: return "0"
        case .level1: return "1"
        case .level2: return "2–3"
        case .level3: return "4–6"
        case .level4: return "7–10"
        case .level5: return "11+"
        @unknown default: return ""
        }
    }

    private func tierNumber(for tier: IntensityTier) -> String {
        switch tier {
        case .empty: return "0"
        case .level1: return "1"
        case .level2: return "2"
        case .level3: return "3"
        case .level4: return "4"
        case .level5: return "5"
        @unknown default: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
            HStack {
                Text("Yoğunluk skalası")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Kayıt sayısı")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: PeeGridSpacing.xs) {
                ForEach(IntensityTier.allCases, id: \.self) { tier in
                    VStack(spacing: PeeGridSpacing.xs) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                            .frame(maxWidth: .infinity)
                            .frame(height: 18)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(
                                        differentiateWithoutColor
                                            ? Color.primary.opacity(tier == .empty ? 0.25 : 0.45)
                                            : PeeGridTheme.subtleBorder(for: colorScheme),
                                        lineWidth: differentiateWithoutColor ? 1 : 0.5
                                    )
                            )
                            .overlay {
                                if differentiateWithoutColor {
                                    Text(tierNumber(for: tier))
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .minimumScaleFactor(0.75)
                                        .foregroundStyle(PeeGridTheme.cellTextColor(for: tier, scheme: colorScheme))
                                }
                            }

                        Text(label(for: tier))
                            .font(.caption)
                            .monospacedDigit()
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Yoğunluk skalası: boş sıfır, bir, iki ila üç, dört ila altı, yedi ila on, on bir ve üzeri kayıt")
    }
}

struct HourlySparkStripView: View {
    let snapshot: GridSnapshot

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let hours = GridConstants.hoursPerDay
            let gap: CGFloat = 2
            let totalGap = gap * CGFloat(hours - 1)
            let barWidth = max(1, (size.width - totalGap) / CGFloat(hours))

            for hour in 0..<hours {
                let start = hour * GridConstants.minutesPerHour
                let end = start + GridConstants.minutesPerHour
                let filledMinutes = snapshot.dailyIntensities[start..<end].count(where: { $0 > 0 })
                let rect = CGRect(
                    x: CGFloat(hour) * (barWidth + gap),
                    y: 0,
                    width: barWidth,
                    height: size.height
                )
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 2.5),
                    with: .color(PeeGridTheme.hourColor(filledMinutes: filledMinutes, scheme: colorScheme))
                )
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

struct UndoCountdownBar: View {
    let id: UUID
    let duration: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var remainingFraction: CGFloat = 1.0

    var body: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(PeeGridTheme.accent)
                .frame(width: geometry.size.width * remainingFraction, height: 2.5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 2.5)
        .onAppear {
            guard !reduceMotion else { return }
            remainingFraction = 1.0
            withAnimation(.linear(duration: duration)) {
                remainingFraction = 0.0
            }
        }
        .onChange(of: id) { _, _ in
            guard !reduceMotion else {
                remainingFraction = 1.0
                return
            }
            remainingFraction = 1.0
            withAnimation(.linear(duration: duration)) {
                remainingFraction = 0.0
            }
        }
        .accessibilityHidden(true)
    }
}

struct HourFilmstripView: View {
    let selectedHour: Int
    let filledMinutesForHour: (Int) -> Int
    let currentHour: Int?
    let onSelectHour: (Int) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: PeeGridSpacing.s) {
                    ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                        let filled = filledMinutesForHour(hour)
                        let isSelected = hour == selectedHour
                        let isNow = hour == currentHour

                        Button {
                            onSelectHour(hour)
                        } label: {
                            VStack(spacing: PeeGridSpacing.xs) {
                                Circle()
                                    .fill(isNow ? PeeGridTheme.accent : Color.clear)
                                    .frame(width: 4, height: 4)
                                    .accessibilityHidden(true)

                                Text(String(format: "%02d", hour))
                                    .font(.caption.bold())
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? .primary : (isNow ? PeeGridTheme.accentText(for: colorScheme) : .secondary))

                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(PeeGridTheme.hourColor(filledMinutes: filled, scheme: colorScheme))
                                    .frame(width: 26, height: 6)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .strokeBorder(
                                                differentiateWithoutColor && filled > 0
                                                    ? Color.primary.opacity(0.45)
                                                    : Color.clear,
                                                lineWidth: differentiateWithoutColor && filled > 0 ? 0.75 : 0
                                            )
                                    )

                                Text("\(filled)")
                                    .font(.system(size: 11, weight: filled > 0 ? .semibold : .regular))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.75)
                                    .lineLimit(1)
                                    .foregroundStyle(filled > 0 ? .primary : .secondary)
                            }
                            .frame(width: 44, height: 62)
                            .background(
                                RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                    .fill(isSelected ? PeeGridTheme.surface(for: colorScheme) : PeeGridTheme.elevatedSurface(for: colorScheme))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? PeeGridTheme.accent : PeeGridTheme.subtleBorder(for: colorScheme),
                                        lineWidth: isSelected ? 1.5 : 0.75
                                    )
                            )
                            .shadow(
                                color: isSelected ? PeeGridTheme.cardShadow(for: colorScheme) : Color.clear,
                                radius: 5,
                                x: 0,
                                y: 2
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
                        .id(hour)
                        .accessibilityLabel("\(String(format: "%02d.00", hour)), \(filled) dakika dolu")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, PeeGridSpacing.m)
                .padding(.vertical, PeeGridSpacing.xs)
            }
            .onAppear {
                proxy.scrollTo(selectedHour, anchor: .center)
            }
            .onChange(of: selectedHour) { _, newHour in
                if reduceMotion {
                    proxy.scrollTo(newHour, anchor: .center)
                } else {
                    withAnimation(PeeGridMotion.snappyState) {
                        proxy.scrollTo(newHour, anchor: .center)
                    }
                }
            }
        }
    }
}
