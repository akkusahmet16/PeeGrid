import PeeGridCore
import SwiftUI

struct ProfileTabView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            List {
                Section("Başarımlar") {
                    achievementRow(
                        code: .a01,
                        status: appState.snapshot.dailyAchievement,
                        filled: appState.snapshot.dailyFilledCount,
                        target: GridConstants.dailyCellCount,
                        percent: appState.snapshot.dailyProgressPercent
                    )
                    achievementRow(
                        code: .a02,
                        status: appState.snapshot.weeklyAchievement,
                        filled: appState.snapshot.weeklyFilledCount,
                        target: GridConstants.weeklyCellCount,
                        percent: appState.snapshot.weeklyProgressPercent
                    )
                }

                Section {
                    if appState.recentActiveEvents.isEmpty {
                        Text("Henüz kayıt yok.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.recentActiveEvents) { event in
                            historyRow(event)
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { appState.recentActiveEvents[$0].id }
                            appState.deleteLogs(ids: ids)
                        }
                    }
                } header: {
                    HStack {
                        Text("Kayıt geçmişi")
                        Spacer()
                        Text("\(PeeGridFormatting.integer(appState.snapshot.totalValidCount)) kayıt")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Hesap ve gizlilik") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Yerel kişisel mod")
                            .font(.subheadline.weight(.semibold))
                        Text("Kayıtların yalnızca bu cihazda saklanır. Konum izni istenmez. Arkadaş eklemek ve ortak tablo açmak sonraki sürümde Apple ile giriş ile gelecek.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Profil")
        }
    }

    private func achievementRow(
        code: AchievementCode,
        status: AchievementStatus,
        filled: Int,
        target: Int,
        percent: Double
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(status.isActive ? PeeGridTheme.accent : PeeGridTheme.track(for: colorScheme))
                    .frame(width: 40, height: 40)

                Image(systemName: code == .a01 ? "clock.fill" : "calendar")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(status.isActive ? PeeGridTheme.inkOnAccent : .secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(PeeGridFormatting.achievementTitle(code))
                        .font(.subheadline.weight(.semibold))

                    if status.isActive {
                        Text("Aktif")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(PeeGridTheme.inkOnAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(PeeGridTheme.accent))
                    } else if status.hasEverCompleted {
                        Text("Pasif")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(PeeGridTheme.track(for: colorScheme)))
                    }
                }

                Text(PeeGridFormatting.achievementCondition(code))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(PeeGridFormatting.progressSummary(filled: filled, target: target, percent: percent))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func historyRow(_ event: GridEvent) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(PeeGridFormatting.weekdayShort(event.localWeekday)) · \(PeeGridFormatting.time(hour: event.localHour, minute: event.localMinute))")
                        .font(.body.weight(.semibold))
                        .monospacedDigit()

                    if event.isManual {
                        Text("Elle")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(PeeGridTheme.track(for: colorScheme)))
                    }
                }

                Text(PeeGridFormatting.dateLabel(year: event.localYear, month: event.localMonth, day: event.localDay))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if event.timeZoneIdentifier != TimeZone.current.identifier {
                Text(event.timeZoneIdentifier.split(separator: "/").last.map(String.init) ?? event.timeZoneIdentifier)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
