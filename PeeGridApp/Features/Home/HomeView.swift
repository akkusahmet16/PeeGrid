import PeeGridCore
import SwiftUI

struct HomeView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isShowingManualEntry = false
    @State private var isShowingTargets = false
    @State private var tapPulseToken = 0
    @State private var seenLastEventID: UUID?
    @State private var seenTotalCount = 0

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                backgroundCanvas

                GeometryReader { proxy in
                    let isCompactHeight = proxy.size.height < 640 && !dynamicTypeSize.isAccessibilitySize
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            HomeClockHeader(isCompact: isCompactHeight)
                                .padding(.top, dynamicTypeSize.isAccessibilitySize ? PeeGridSpacing.m : (isCompactHeight ? PeeGridSpacing.xs : PeeGridSpacing.l))

                            Spacer(minLength: isCompactHeight ? PeeGridSpacing.xs : PeeGridSpacing.l)

                            TargetSelectorPill(summaryLabel: appState.targetSummaryLabel) {
                                HapticFeedback.selection()
                                isShowingTargets = true
                            }
                            .padding(.bottom, isCompactHeight ? PeeGridSpacing.xs : PeeGridSpacing.m)

                            IsedimHeroButton(
                                isCompact: isCompactHeight,
                                isDisabled: appState.isSaving,
                                tapPulseToken: tapPulseToken
                            ) {
                                HapticFeedback.pressDown()
                                appState.tapIsedim()
                            }
                            .padding(.bottom, isCompactHeight ? PeeGridSpacing.xs : PeeGridSpacing.sm)

                            Button {
                                HapticFeedback.selection()
                                isShowingManualEntry = true
                            } label: {
                                Label("Geçmiş kayıt ekle", systemImage: "clock.arrow.circlepath")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, PeeGridSpacing.m)
                                    .frame(minHeight: 44)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))

                            Spacer(minLength: isCompactHeight ? PeeGridSpacing.s : PeeGridSpacing.l)

                            progressFooter(isCompact: isCompactHeight)
                        }
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                        .padding(.horizontal, PeeGridSpacing.m)
                        .padding(
                            .bottom,
                            (appState.undoBanner != nil || appState.statusNotice != nil)
                                ? (isCompactHeight ? 84 : 96)
                                : (isCompactHeight ? PeeGridSpacing.l : PeeGridSpacing.l)
                        )
                    }
                }

                VStack(spacing: PeeGridSpacing.s) {
                    if let notice = appState.statusNotice {
                        NoticeToastView(message: notice)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    if let banner = appState.undoBanner {
                        UndoToastView(banner: banner, duration: AppState.undoDurationSeconds) {
                            appState.undoLatest()
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, PeeGridSpacing.m)
                .padding(.bottom, PeeGridSpacing.sm)
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.18) : PeeGridMotion.snappyState, value: appState.undoBanner)
            .animation(reduceMotion ? .easeInOut(duration: 0.18) : PeeGridMotion.snappyState, value: appState.statusNotice)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                seenLastEventID = appState.lastActiveEvent?.id
                seenTotalCount = appState.snapshot.totalValidCount
            }
            .onChange(of: appState.lastActiveEvent?.id) { _, newID in
                let newTotal = appState.snapshot.totalValidCount
                let shouldPulse = newID != nil && newID != seenLastEventID && newTotal > seenTotalCount
                seenLastEventID = newID
                seenTotalCount = newTotal
                if shouldPulse {
                    tapPulseToken += 1
                }
            }
            .sheet(isPresented: $isShowingManualEntry, onDismiss: {
                appState.manualSheetDidDismiss()
            }) {
                ManualEntrySheet(appState: appState)
            }
            .sheet(isPresented: $isShowingTargets) {
                TargetSelectionSheet(appState: appState)
            }
        }
    }

    private var backgroundCanvas: some View {
        ZStack(alignment: .top) {
            PeeGridTheme.background(for: colorScheme)
            RadialGradient(
                colors: [
                    PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.055 : 0.075),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.28),
                startRadius: 24,
                endRadius: 340
            )
        }
        .ignoresSafeArea()
    }

    private func progressFooter(isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? PeeGridSpacing.xs : PeeGridSpacing.s) {
            VStack(spacing: isCompact ? PeeGridSpacing.s : PeeGridSpacing.sm) {
                ProgressRowView(
                    title: "Günün Tamamı",
                    filled: appState.snapshot.dailyFilledCount,
                    target: GridConstants.dailyCellCount,
                    percent: appState.snapshot.dailyProgressPercent,
                    isComplete: appState.snapshot.dailyAchievement.isActive,
                    isCompact: isCompact
                )

                Rectangle()
                    .fill(PeeGridTheme.subtleBorder(for: colorScheme))
                    .frame(height: 0.5)

                ProgressRowView(
                    title: "Haftanın Tamamı",
                    filled: appState.snapshot.weeklyFilledCount,
                    target: GridConstants.weeklyCellCount,
                    percent: appState.snapshot.weeklyProgressPercent,
                    isComplete: appState.snapshot.weeklyAchievement.isActive,
                    isCompact: isCompact
                )
            }
            .peeGridCard(
                cornerRadius: isCompact ? PeeGridRadius.card : PeeGridRadius.heroCard,
                padding: isCompact ? PeeGridSpacing.sm : PeeGridSpacing.m
            )

            lastLogLine
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, PeeGridSpacing.xxs)
        }
    }

    private var lastLogLine: some View {
        HStack(spacing: PeeGridSpacing.xs) {
            Circle()
                .fill(appState.lastActiveEvent != nil ? PeeGridTheme.accent : PeeGridTheme.track(for: colorScheme))
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)

            if let last = appState.lastActiveEvent {
                let day = PeeGridFormatting.weekdayShort(last.localWeekday)
                let time = PeeGridFormatting.time(hour: last.localHour, minute: last.localMinute)
                Text("Son kayıt: \(day) \(time)")
                    .font(.footnote)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            } else {
                Text("İlk dakikanı boya")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HomeClockHeader: View {
    let isCompact: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var regularClockSize: CGFloat = 58
    @ScaledMetric(relativeTo: .largeTitle) private var compactClockSize: CGFloat = 44

    var body: some View {
        TimelineView(.everyMinute) { context in
            let current = PeeGridFormatting.currentLocalComponents(date: context.date)
            let dateHeader = PeeGridFormatting.shortDateHeader(date: context.date)
            let timeString = PeeGridFormatting.time(hour: current.hour, minute: current.minute)

            VStack(spacing: isCompact ? PeeGridSpacing.xxs : PeeGridSpacing.xs) {
                HStack(spacing: PeeGridSpacing.xs) {
                    Circle()
                        .fill(PeeGridTheme.accent)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)

                    Text(dateHeader)
                        .font(.caption.weight(.semibold))
                        .tracking(1.6)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Text(timeString)
                    .font(.system(size: isCompact ? compactClockSize : regularClockSize, weight: .bold, design: .default))
                    .tracking(-1.5)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.72)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(PeeGridFormatting.weekdayFull(current.weekday)), \(timeString)")
        }
    }
}

private struct TargetSelectorPill: View {
    let summaryLabel: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: action) {
            HStack(spacing: PeeGridSpacing.s) {
                ZStack {
                    Circle()
                        .fill(PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.26))
                        .frame(width: 12, height: 12)
                    Circle()
                        .fill(PeeGridTheme.accent)
                        .frame(width: 6, height: 6)
                }
                .accessibilityHidden(true)

                Text(summaryLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, PeeGridSpacing.m)
            .padding(.vertical, PeeGridSpacing.s)
            .modifier(TargetPillSurfaceModifier(reduceTransparency: reduceTransparency))
            .frame(minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))
        .accessibilityLabel("Hedef tablo: \(summaryLabel)")
        .accessibilityHint("Hedef tabloları görmek için dokun")
    }
}

private struct TargetPillSurfaceModifier: ViewModifier {
    let reduceTransparency: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(
                    Capsule(style: .continuous)
                        .fill(PeeGridTheme.surface(for: colorScheme))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(PeeGridTheme.specularRimGradient(for: colorScheme), lineWidth: 0.75)
                )
                .shadow(
                    color: PeeGridTheme.cardShadow(for: colorScheme),
                    radius: 8,
                    x: 0,
                    y: 3
                )
        }
    }
}

private struct IsedimHeroButton: View {
    let isCompact: Bool
    let isDisabled: Bool
    let tapPulseToken: Int
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var rippleProgress: CGFloat = 0
    @State private var rippleOpacity: Double = 0

    private var diameter: CGFloat { isCompact ? 152 : 208 }
    private var bezelDiameter: CGFloat { diameter + PeeGridSpacing.l }

    var body: some View {
        ZStack {
            bezelRing
                .frame(width: bezelDiameter, height: bezelDiameter)
                .accessibilityHidden(true)

            Circle()
                .strokeBorder(PeeGridTheme.accent, lineWidth: 2)
                .frame(width: diameter, height: diameter)
                .scaleEffect(0.98 + rippleProgress * 0.36)
                .opacity(rippleOpacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Button(action: action) {
                VStack(spacing: PeeGridSpacing.xs) {
                    Image(systemName: "drop.fill")
                        .font(isCompact ? .title3.weight(.semibold) : .title2.weight(.semibold))
                        .modifier(ConditionalBounceModifier(isEnabled: !reduceMotion, trigger: tapPulseToken))

                    Text("İşedim")
                        .font(isCompact ? .title2.bold() : .title.bold())
                        .tracking(-0.3)
                }
                .foregroundStyle(PeeGridTheme.inkOnAccent)
                .frame(width: diameter, height: diameter)
            }
            .buttonStyle(IsedimDialButtonStyle(diameter: diameter, isCompact: isCompact))
            .disabled(isDisabled)
            .accessibilityLabel("İşedim")
            .accessibilityHint("Şimdiki yerel dakikayı kişisel tablona kaydeder")
            .accessibilityInputLabels(["İşedim", "Kaydet"])
        }
        .onChange(of: tapPulseToken) { _, _ in
            guard !reduceMotion else { return }
            rippleProgress = 0
            rippleOpacity = 0.65
            withAnimation(.easeOut(duration: 0.55)) {
                rippleProgress = 1.0
                rippleOpacity = 0.0
            } completion: {
                rippleProgress = 0
            }
        }
    }

    private var bezelRing: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 2
            let baseColor = colorScheme == .dark ? Color.white : Color.black

            var trackPath = Path()
            trackPath.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(trackPath, with: .color(baseColor.opacity(colorScheme == .dark ? 0.08 : 0.07)), lineWidth: 1)

            for index in 0..<12 {
                let isMajor = index % 3 == 0
                let angle = Double(index) * (.pi / 6.0) - (.pi / 2.0)
                let tickLength: CGFloat = isMajor ? 7 : 4
                let outer = radius
                let inner = radius - tickLength

                var tick = Path()
                tick.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * inner, y: center.y + CGFloat(sin(angle)) * inner))
                tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * outer, y: center.y + CGFloat(sin(angle)) * outer))

                let opacity = isMajor
                    ? (colorScheme == .dark ? 0.34 : 0.28)
                    : (colorScheme == .dark ? 0.14 : 0.12)
                context.stroke(tick, with: .color(baseColor.opacity(opacity)), style: StrokeStyle(lineWidth: isMajor ? 1.5 : 1, lineCap: .round))
            }
        }
    }
}

private struct ConditionalBounceModifier: ViewModifier {
    let isEnabled: Bool
    let trigger: Int

    func body(content: Content) -> some View {
        if isEnabled {
            content.symbolEffect(.bounce, value: trigger)
        } else {
            content
        }
    }
}

private struct IsedimDialButtonStyle: ButtonStyle {
    let diameter: CGFloat
    let isCompact: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .background(
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: pressed
                                    ? [PeeGridTheme.accent, PeeGridTheme.accentPressed, PeeGridTheme.accentDeep]
                                    : [PeeGridTheme.accentHighlight, PeeGridTheme.accent, PeeGridTheme.accentDeep],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(
                            color: colorScheme == .dark
                                ? PeeGridTheme.accent.opacity(pressed ? 0.12 : 0.22)
                                : Color(hex: 0xB88A00).opacity(pressed ? 0.18 : 0.30),
                            radius: pressed ? 6 : (isCompact ? 14 : 18),
                            x: 0,
                            y: pressed ? 2 : (isCompact ? 7 : 10)
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.10),
                            radius: pressed ? 3 : 8,
                            x: 0,
                            y: pressed ? 1 : 4
                        )

                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(pressed ? 0.30 : 0.58),
                                    Color.black.opacity(pressed ? 0.20 : 0.14)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                }
            )
            .scaleEffect(reduceMotion ? 1.0 : (pressed ? 0.94 : 1.0))
            .opacity(pressed ? 0.96 : 1.0)
            .animation(
                reduceMotion ? nil : (pressed ? PeeGridMotion.tactilePress : PeeGridMotion.tactileRelease),
                value: pressed
            )
            .contentShape(.circle)
    }
}

private struct UndoToastView: View {
    let banner: UndoBannerState
    let duration: Double
    let onUndo: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDarkSurface = colorScheme == .light
        VStack(spacing: 0) {
            HStack(spacing: PeeGridSpacing.sm) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isDarkSurface ? PeeGridTheme.accent : PeeGridTheme.inkOnAccent)
                    .accessibilityHidden(true)

                Text("\(banner.timeLabel) kaydedildi")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isDarkSurface ? Color.white : PeeGridTheme.inkOnAccent)

                Spacer(minLength: PeeGridSpacing.s)

                Button(action: onUndo) {
                    Text("Geri al")
                        .font(.subheadline.bold())
                        .foregroundStyle(PeeGridTheme.inkOnAccent)
                        .padding(.horizontal, PeeGridSpacing.sm)
                        .frame(minHeight: 44)
                        .background(
                            Capsule(style: .continuous)
                                .fill(PeeGridTheme.accent)
                        )
                        .contentShape(.capsule)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.95))
            }
            .padding(.horizontal, PeeGridSpacing.m)
            .padding(.vertical, PeeGridSpacing.s)

            UndoCountdownBar(id: banner.id, duration: duration)
        }
        .background(
            RoundedRectangle(cornerRadius: PeeGridRadius.card, style: .continuous)
                .fill(isDarkSurface ? Color(hex: 0x18181B) : Color(hex: 0xF2F2F7))
        )
        .clipShape(RoundedRectangle(cornerRadius: PeeGridRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PeeGridRadius.card, style: .continuous)
                .strokeBorder(
                    isDarkSurface ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                    lineWidth: 0.75
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.18), radius: 14, x: 0, y: 6)
        .accessibilityElement(children: .contain)
    }
}

private struct NoticeToastView: View {
    let message: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDarkSurface = colorScheme == .light
        Text(message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(isDarkSurface ? Color.white : PeeGridTheme.inkOnAccent)
            .multilineTextAlignment(.center)
            .padding(.horizontal, PeeGridSpacing.m)
            .padding(.vertical, PeeGridSpacing.sm)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                    .fill(isDarkSurface ? Color(hex: 0x18181B) : Color(hex: 0xF2F2F7))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                    .strokeBorder(
                        isDarkSurface ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.14), radius: 10, x: 0, y: 4)
    }
}
