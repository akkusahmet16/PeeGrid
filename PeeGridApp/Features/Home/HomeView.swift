import PeeGridCore
import SwiftUI

struct HomeView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isShowingManualEntry = false
    @State private var isShowingTargets = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                PeeGridTheme.background(for: colorScheme)
                    .ignoresSafeArea()

                GeometryReader { proxy in
                    let isCompactHeight = proxy.size.height < 650 && !dynamicTypeSize.isAccessibilitySize
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            headerClock(isCompact: isCompactHeight)
                                .padding(.top, dynamicTypeSize.isAccessibilitySize ? 16 : (isCompactHeight ? 4 : 24))

                            Spacer(minLength: isCompactHeight ? 6 : 24)

                            targetRow
                                .padding(.bottom, isCompactHeight ? 8 : 18)

                            primaryRecordButton(isCompact: isCompactHeight)
                                .padding(.bottom, isCompactHeight ? 6 : 18)

                            manualEntryButton(isCompact: isCompactHeight)

                            Spacer(minLength: isCompactHeight ? 8 : 28)

                            progressFooter(isCompact: isCompactHeight)
                        }
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                        .padding(.horizontal, 20)
                        .padding(.bottom, appState.undoBanner != nil || appState.statusNotice != nil ? (isCompactHeight ? 72 : 80) : (isCompactHeight ? 20 : 20))
                    }
                }

                VStack(spacing: 8) {
                    if let notice = appState.statusNotice {
                        noticeToast(notice)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    if let banner = appState.undoBanner {
                        undoToast(banner)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: appState.undoBanner)
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: appState.statusNotice)
            .toolbar(.hidden, for: .navigationBar)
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

    private func headerClock(isCompact: Bool) -> some View {
        TimelineView(.everyMinute) { context in
            let current = PeeGridFormatting.currentLocalComponents(date: context.date)
            VStack(spacing: isCompact ? 2 : 6) {
                Text(PeeGridFormatting.weekdayFull(current.weekday).uppercased(with: PeeGridFormatting.turkishLocale))
                    .font(.caption.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(.secondary)

                Text(PeeGridFormatting.time(hour: current.hour, minute: current.minute))
                    .font(.system(size: isCompact ? 44 : 56, weight: .semibold, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(PeeGridFormatting.weekdayFull(current.weekday)), \(PeeGridFormatting.time(hour: current.hour, minute: current.minute))")
        }
    }

    private var targetRow: some View {
        Button {
            isShowingTargets = true
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(PeeGridTheme.accent)
                    .frame(width: 8, height: 8)

                Text(appState.targetSummaryLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)

                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(PeeGridTheme.surface(for: colorScheme))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(PeeGridTheme.subtleBorder(for: colorScheme), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hedef tablo: \(appState.targetSummaryLabel)")
        .accessibilityHint("Hedef tabloları görmek için dokun")
    }

    private func primaryRecordButton(isCompact: Bool) -> some View {
        Button {
            appState.tapIsedim()
        } label: {
            Text("İşedim")
                .font(isCompact ? .title2.weight(.bold) : .title.weight(.bold))
                .foregroundStyle(PeeGridTheme.inkOnAccent)
                .frame(width: isCompact ? 156 : 212, height: isCompact ? 156 : 212)
                .background(
                    Circle()
                        .fill(PeeGridTheme.accent)
                        .shadow(
                            color: colorScheme == .dark ? PeeGridTheme.accent.opacity(0.18) : PeeGridTheme.accent.opacity(0.32),
                            radius: isCompact ? 16 : 22,
                            x: 0,
                            y: isCompact ? 6 : 10
                        )
                )
        }
        .buttonStyle(PrimaryTapButtonStyle(reduceMotion: reduceMotion))
        .disabled(appState.isSaving)
        .accessibilityLabel("İşedim")
        .accessibilityHint("Şimdiki yerel dakikayı kişisel tablona kaydeder")
    }

    private func manualEntryButton(isCompact: Bool) -> some View {
        Button {
            isShowingManualEntry = true
        } label: {
            Label("Geçmiş kayıt ekle", systemImage: "clock.arrow.circlepath")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.vertical, isCompact ? 4 : 8)
                .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
    }

    private func progressFooter(isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 8 : 14) {
            VStack(spacing: isCompact ? 10 : 14) {
                ProgressRowView(
                    title: "Günün Tamamı",
                    filled: appState.snapshot.dailyFilledCount,
                    target: GridConstants.dailyCellCount,
                    percent: appState.snapshot.dailyProgressPercent,
                    isComplete: appState.snapshot.dailyAchievement.isActive,
                    isCompact: isCompact
                )

                Divider()
                    .opacity(0.5)

                ProgressRowView(
                    title: "Haftanın Tamamı",
                    filled: appState.snapshot.weeklyFilledCount,
                    target: GridConstants.weeklyCellCount,
                    percent: appState.snapshot.weeklyProgressPercent,
                    isComplete: appState.snapshot.weeklyAchievement.isActive,
                    isCompact: isCompact
                )
            }
            .padding(isCompact ? 12 : 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(PeeGridTheme.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(PeeGridTheme.subtleBorder(for: colorScheme), lineWidth: 1)
            )

            lastLogLine
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
        }
    }

    private var lastLogLine: some View {
        Group {
            if let last = appState.lastActiveEvent {
                let day = PeeGridFormatting.weekdayShort(last.localWeekday)
                let time = PeeGridFormatting.time(hour: last.localHour, minute: last.localMinute)
                Text("Son kayıt: \(day) \(time)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text("İlk dakikanı boya")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func undoToast(_ banner: UndoBannerState) -> some View {
        HStack(spacing: 12) {
            Text("\(banner.timeLabel) kaydedildi")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)

            Spacer(minLength: 8)

            Button("Geri al") {
                appState.undoLatest()
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(colorScheme == .dark ? Color(hex: 0x111111) : PeeGridTheme.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(colorScheme == .dark ? PeeGridTheme.accent : Color.white.opacity(0.14))
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: 0xF2F2F7) : Color(hex: 0x1C1C1E))
        )
        .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 4)
        .accessibilityElement(children: .contain)
    }

    private func noticeToast(_ message: String) -> some View {
        Text(message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark ? Color(hex: 0xF2F2F7) : Color(hex: 0x1C1C1E))
            )
            .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 4)
    }
}

struct PrimaryTapButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.96 : 1.0))
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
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
        VStack(alignment: .leading, spacing: isCompact ? 5 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    if isComplete {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(PeeGridTheme.accent)
                            .accessibilityLabel("Tamamlandı")
                    }
                }

                Spacer(minLength: 4)

                Text(PeeGridFormatting.percent(percent))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }

            GeometryReader { geometry in
                let fraction = target > 0 ? min(1.0, max(0.0, Double(filled) / Double(target))) : 0.0
                let minVisibleWidth: CGFloat = filled > 0 ? 4 : 0
                let barWidth = max(minVisibleWidth, geometry.size.width * fraction)

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(PeeGridTheme.track(for: colorScheme))

                    if filled > 0 {
                        Capsule(style: .continuous)
                            .fill(PeeGridTheme.accent)
                            .frame(width: min(geometry.size.width, barWidth))
                    }
                }
            }
            .frame(height: 6)

            Text("\(PeeGridFormatting.integer(filled)) / \(PeeGridFormatting.integer(target)) dakika")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(PeeGridFormatting.integer(filled)) bölü \(PeeGridFormatting.integer(target)), \(PeeGridFormatting.percent(percent))")
    }
}
