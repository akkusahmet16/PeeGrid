import PeeGridCore
import SwiftUI

extension AchievementCode: @retroactive Identifiable {
    public var id: String { rawValue }
}

private struct MedallionKeyframeValues {
    var scale: Double = 0.72
    var rotationDegrees: Double = -6.0
    var opacity: Double = 0.0
}

struct CelebrationSheet: View {
    let code: AchievementCode
    let isShared: Bool
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playTrigger = false
    @State private var burstStartDate: Date?
    @State private var burstFinished = false
    @State private var reducedMotionOpacity: Double = 0.0

    var body: some View {
        ZStack {
            backgroundLayer

            if !reduceMotion, let startDate = burstStartDate, !burstFinished {
                CelebrationBurstCanvas(startDate: startDate)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            ScrollView {
                VStack(spacing: PeeGridSpacing.l) {
                    AchievementMedallionView(
                        code: code,
                        playTrigger: playTrigger,
                        reduceMotion: reduceMotion,
                        reducedMotionOpacity: reducedMotionOpacity
                    )
                    .padding(.top, PeeGridSpacing.xl)

                    VStack(spacing: PeeGridSpacing.sm) {
                        Text(PeeGridFormatting.achievementSubtitle(code).uppercased(with: Locale(identifier: "en_US")))
                            .font(.caption.bold())
                            .tracking(1.4)
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                            .padding(.horizontal, PeeGridSpacing.sm)
                            .padding(.vertical, PeeGridSpacing.xs + 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.18))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(PeeGridTheme.accent.opacity(0.32), lineWidth: 0.75)
                            )

                        Text(PeeGridFormatting.achievementTitle(code))
                            .font(.title.bold())
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.center)

                        Text(PeeGridFormatting.achievementCelebrationBody(code, isShared: isShared))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, PeeGridSpacing.xs)
                    }
                    .padding(.horizontal, PeeGridSpacing.l)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, PeeGridSpacing.l)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onDismiss) {
                Text("Tamam")
                    .font(.headline.bold())
                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(
                        RoundedRectangle(cornerRadius: PeeGridRadius.tray, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [PeeGridTheme.accentHighlight, PeeGridTheme.accent, PeeGridTheme.accentDeep],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: PeeGridRadius.tray, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.55), Color.black.opacity(0.12)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1
                                    )
                            )
                            .shadow(
                                color: colorScheme == .dark
                                    ? PeeGridTheme.accent.opacity(0.18)
                                    : Color(hex: 0xB88A00).opacity(0.24),
                                radius: 12,
                                x: 0,
                                y: 5
                            )
                    )
                    .contentShape(.rect)
            }
            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.97))
            .padding(.horizontal, PeeGridSpacing.l)
            .padding(.vertical, PeeGridSpacing.sm)
            .background(PeeGridTheme.background(for: colorScheme).opacity(0.94))
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            HapticFeedback.celebrationFanfare()
            if reduceMotion {
                withAnimation(.easeInOut(duration: 0.18)) {
                    reducedMotionOpacity = 1.0
                }
            } else {
                playTrigger = true
                burstStartDate = Date()
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2.3))
                    burstFinished = true
                }
            }
        }
    }

    private var backgroundLayer: some View {
        ZStack(alignment: .top) {
            PeeGridTheme.background(for: colorScheme)
            RadialGradient(
                colors: [
                    PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.11 : 0.16),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.22),
                startRadius: 12,
                endRadius: 280
            )
        }
        .ignoresSafeArea()
    }
}

private struct AchievementMedallionView: View {
    let code: AchievementCode
    let playTrigger: Bool
    let reduceMotion: Bool
    let reducedMotionOpacity: Double

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if reduceMotion {
            medallionContent
                .opacity(reducedMotionOpacity)
        } else {
            medallionContent
                .keyframeAnimator(
                    initialValue: MedallionKeyframeValues(),
                    trigger: playTrigger
                ) { content, value in
                    content
                        .scaleEffect(value.scale)
                        .rotationEffect(.degrees(value.rotationDegrees))
                        .opacity(value.opacity)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        SpringKeyframe(1.08, duration: 0.34, spring: .bouncy(duration: 0.34, extraBounce: 0.22))
                        SpringKeyframe(1.0, duration: 0.30, spring: .smooth(duration: 0.30))
                    }
                    KeyframeTrack(\.rotationDegrees) {
                        CubicKeyframe(2.5, duration: 0.32)
                        CubicKeyframe(0.0, duration: 0.32)
                    }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(1.0, duration: 0.18)
                    }
                }
        }
    }

    private var medallionContent: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outerRadius = min(size.width, size.height) / 2 - 2
                let ringColor = PeeGridTheme.accentText(for: colorScheme)

                var ring = Path()
                ring.addEllipse(in: CGRect(x: center.x - outerRadius, y: center.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2))
                context.stroke(ring, with: .color(ringColor.opacity(0.22)), lineWidth: 1)

                for i in 0..<24 {
                    let isMajor = i % 6 == 0
                    let angle = Double(i) * (.pi / 12.0) - (.pi / 2.0)
                    let length: CGFloat = isMajor ? 10 : 5
                    let inner = outerRadius - length
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * inner, y: center.y + CGFloat(sin(angle)) * inner))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * outerRadius, y: center.y + CGFloat(sin(angle)) * outerRadius))
                    context.stroke(
                        tick,
                        with: .color(ringColor.opacity(isMajor ? 0.65 : 0.30)),
                        style: StrokeStyle(lineWidth: isMajor ? 2 : 1, lineCap: .round)
                    )
                }
            }
            .frame(width: 144, height: 144)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            PeeGridTheme.accentHighlight,
                            PeeGridTheme.accent,
                            PeeGridTheme.color(for: .level5, scheme: colorScheme)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 108, height: 108)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.68), Color.black.opacity(0.18)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                )
                .shadow(
                    color: PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.30 : 0.38),
                    radius: 18,
                    x: 0,
                    y: 8
                )

            Image(systemName: code == .a01 ? "clock.badge.checkmark.fill" : "calendar.badge.checkmark")
                .font(.system(size: 42, weight: .bold))
                .foregroundStyle(PeeGridTheme.inkOnAccent)
        }
        .accessibilityHidden(true)
    }
}

private struct CelebrationBurstCanvas: View {
    let startDate: Date
    private static let duration: TimeInterval = 2.2
    private static let particles: [Particle] = (0..<28).map { index in
        let seed = Double(index)
        let angle = (seed / 28.0) * (.pi * 2.0) + sin(seed * 2.13) * 0.18
        let speed = 95.0 + abs(cos(seed * 1.77)) * 115.0
        let size = 4.5 + abs(sin(seed * 3.1)) * 5.0
        let spin = (index % 2 == 0 ? 1.0 : -1.0) * (2.5 + abs(sin(seed * 1.9)) * 4.0)
        let isDroplet = index % 3 == 0
        let colorHex: UInt32
        switch index % 4 {
        case 0: colorHex = 0xFFD60A
        case 1: colorHex = 0xFFF4B8
        case 2: colorHex = 0xFFE55C
        default: colorHex = 0xFFB800
        }
        return Particle(angle: angle, speed: speed, size: size, spin: spin, isDroplet: isDroplet, colorHex: colorHex)
    }

    private struct Particle {
        let angle: Double
        let speed: Double
        let size: Double
        let spin: Double
        let isDroplet: Bool
        let colorHex: UInt32
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startDate)
            Canvas { context, size in
                guard elapsed >= 0, elapsed <= Self.duration else { return }
                let progress = elapsed / Self.duration
                let fade = max(0.0, 1.0 - pow(progress, 1.65))
                let origin = CGPoint(x: size.width * 0.5, y: 104)
                let gravity: Double = 140.0

                for p in Self.particles {
                    let drag = 1.0 - progress * 0.35
                    let distance = p.speed * elapsed * drag
                    let gravityOffset = 0.5 * gravity * elapsed * elapsed
                    let dx = cos(p.angle) * distance
                    let dy = sin(p.angle) * distance + gravityOffset
                    let x = origin.x + CGFloat(dx)
                    let y = origin.y + CGFloat(dy)
                    let rotation = Angle(radians: p.spin * elapsed)

                    var pieceContext = context
                    pieceContext.opacity = fade
                    pieceContext.translateBy(x: x, y: y)
                    pieceContext.rotate(by: rotation)

                    let color = Color(hex: p.colorHex)
                    if p.isDroplet {
                        let rect = CGRect(x: -p.size * 0.45, y: -p.size * 0.45, width: p.size * 0.9, height: p.size * 0.9)
                        pieceContext.fill(Path(ellipseIn: rect), with: .color(color))
                    } else {
                        let rect = CGRect(x: -p.size * 0.8, y: -p.size * 0.3, width: p.size * 1.6, height: p.size * 0.6)
                        pieceContext.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
                    }
                }
            }
        }
    }
}
