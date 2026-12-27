import PeeGridCore
import PeeGridSync
import SwiftUI

struct SharedGridDetailView: View {
    @Bindable var appState: AppState
    let summary: SharedGridSummary

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var detail: SharedGridDetail?
    @State private var isLoading = true
    @State private var showSettings = false
    @State private var breakdownRequest: MinuteBreakdownTarget?
    @State private var breakdown: GridMinuteBreakdown?
    @State private var isLoadingBreakdown = false

    struct MinuteBreakdownTarget: Identifiable, Equatable {
        let weeklyIndex: Int
        var id: Int { weeklyIndex }
        var weekday: Int { weeklyIndex / GridConstants.dailyCellCount }
        var hour: Int { (weeklyIndex % GridConstants.dailyCellCount) / GridConstants.minutesPerHour }
        var minute: Int { weeklyIndex % GridConstants.minutesPerHour }
    }

    var body: some View {
        Group {
            if let detail {
                GridDetailView(
                    title: detail.summary.name,
                    snapshot: detail.snapshot,
                    onInspectWeeklyMinute: { weeklyIndex in
                        breakdownRequest = MinuteBreakdownTarget(weeklyIndex: weeklyIndex)
                        Task { await fetchBreakdown(weeklyIndex: weeklyIndex) }
                    }
                )
            } else if isLoading {
                ProgressView()
                    .tint(PeeGridTheme.accentText(for: colorScheme))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PeeGridTheme.background(for: colorScheme))
            } else {
                ContentUnavailableView(
                    "Tablo yüklenemedi",
                    systemImage: "wifi.slash",
                    description: Text("Bağlantını kontrol edip tekrar dene.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PeeGridTheme.background(for: colorScheme))
            }
        }
        .navigationTitle(detail?.summary.name ?? summary.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Tablo ayarları")
            }
        }
        .task(id: summary.version) {
            await reload()
        }
        .sheet(isPresented: $showSettings) {
            GridSettingsSheet(
                appState: appState,
                summary: detail?.summary ?? summary,
                members: detail?.members ?? [],
                onLeftOrDeleted: {
                    dismiss()
                },
                onUpdated: {
                    Task { await reload() }
                }
            )
        }
        .sheet(item: $breakdownRequest) { target in
            SharedMinuteBreakdownSheet(
                target: target,
                breakdown: breakdown,
                isLoading: isLoadingBreakdown
            )
        }
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        detail = await appState.loadSharedGridDetail(gridID: summary.id)
    }

    private func fetchBreakdown(weeklyIndex: Int) async {
        breakdown = nil
        isLoadingBreakdown = true
        let result = await appState.loadMinuteBreakdown(gridID: summary.id, weeklyIndex: weeklyIndex)
        guard breakdownRequest?.weeklyIndex == weeklyIndex else { return }
        breakdown = result
        isLoadingBreakdown = false
    }
}

private struct SharedMinuteBreakdownSheet: View {
    let target: SharedGridDetailView.MinuteBreakdownTarget
    let breakdown: GridMinuteBreakdown?
    let isLoading: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(PeeGridTheme.accentText(for: colorScheme))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(PeeGridTheme.background(for: colorScheme))
                } else if let breakdown {
                    List {
                        Section {
                            HStack {
                                Text("Toplam yoğunluk")
                                Spacer()
                                Text("\(PeeGridFormatting.integer(breakdown.totalCount)) kayıt")
                                    .font(.headline)
                                    .monospacedDigit()
                            }
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }

                        Section("Katkılar") {
                            if breakdown.contributors.isEmpty && breakdown.retainedFormerMembersCount == 0 {
                                Text("Bu hücre henüz boş.")
                                    .foregroundStyle(.secondary)
                                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                            } else {
                                ForEach(breakdown.contributors) { contributor in
                                    HStack {
                                        Text(contributor.username)
                                        Spacer()
                                        Text("\(PeeGridFormatting.integer(contributor.count)) kayıt")
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                                }
                                if breakdown.retainedFormerMembersCount > 0 {
                                    HStack {
                                        Text("Eski üyeler")
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("\(PeeGridFormatting.integer(breakdown.retainedFormerMembersCount)) kayıt")
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(PeeGridTheme.background(for: colorScheme))
                } else {
                    ContentUnavailableView("Veri alınamadı", systemImage: "exclamationmark.circle")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(PeeGridTheme.background(for: colorScheme))
                }
            }
            .navigationTitle("\(PeeGridFormatting.weekdayShort(target.weekday)) · \(PeeGridFormatting.time(hour: target.hour, minute: target.minute))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
