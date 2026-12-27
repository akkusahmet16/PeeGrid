import PeeGridCore
import SwiftUI

struct ManualEntrySheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    @State private var selectedWallDate: Date
    @State private var selectedTimeZoneID: String
    @State private var selectedUTCOffsetSeconds: Int?
    @State private var showTimeZonePicker = false
    @State private var inlineFeedback: String?

    init(appState: AppState) {
        self.appState = appState
        let zone = TimeZone.current
        var localCal = Calendar(identifier: .gregorian)
        localCal.timeZone = zone
        let nowComps = localCal.dateComponents([.year, .month, .day, .hour, .minute], from: Date())
        let utcDate = Self.utcCalendar.date(from: nowComps) ?? Date()
        _selectedWallDate = State(initialValue: utcDate)
        _selectedTimeZoneID = State(initialValue: zone.identifier)
    }

    private var selectedTimeZone: TimeZone {
        TimeZone(identifier: selectedTimeZoneID) ?? .current
    }

    private var pickedComponents: (year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        let comps = Self.utcCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: selectedWallDate)
        return (
            comps.year ?? 2026,
            comps.month ?? 1,
            comps.day ?? 1,
            comps.hour ?? 0,
            comps.minute ?? 0
        )
    }

    private var wallTimeResolution: LocalWallTimeResolution {
        let c = pickedComponents
        return TimeResolver.resolveLocalWallTime(
            year: c.year,
            month: c.month,
            day: c.day,
            hour: c.hour,
            minute: c.minute,
            timeZone: selectedTimeZone,
            now: Date()
        )
    }

    private var canSave: Bool {
        switch wallTimeResolution {
        case .unique:
            return true
        case .ambiguous(let candidates):
            guard let chosen = selectedUTCOffsetSeconds else { return false }
            return candidates.contains(where: { $0.utcOffsetSeconds == chosen })
        case .nonexistent, .inFuture, .invalidDate:
            return false
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tarih ve saat") {
                    DatePicker(
                        "Tarih",
                        selection: $selectedWallDate,
                        displayedComponents: [.date]
                    )
                    .environment(\.calendar, Self.utcCalendar)
                    .environment(\.timeZone, .gmt)
                    .environment(\.locale, PeeGridFormatting.turkishLocale)
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))

                    DatePicker(
                        "Saat",
                        selection: $selectedWallDate,
                        displayedComponents: [.hourAndMinute]
                    )
                    .environment(\.calendar, Self.utcCalendar)
                    .environment(\.timeZone, .gmt)
                    .environment(\.locale, PeeGridFormatting.turkishLocale)
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }

                Section("Saat dilimi") {
                    Button {
                        showTimeZonePicker = true
                    } label: {
                        HStack {
                            Text("Bölge")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(selectedTimeZoneID)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }

                Section {
                    resolutionBanner
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }

                if let inlineFeedback {
                    Section {
                        Label(inlineFeedback, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.orange)
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme))
            .navigationTitle("Geçmiş kayıt ekle")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: selectedWallDate) { _, _ in
                selectedUTCOffsetSeconds = nil
                inlineFeedback = nil
            }
            .onChange(of: selectedTimeZoneID) { _, _ in
                selectedUTCOffsetSeconds = nil
                inlineFeedback = nil
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        saveEntry()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave || appState.isSaving)
                }
            }
            .sheet(isPresented: $showTimeZonePicker) {
                TimeZonePickerSheet(selectedIdentifier: $selectedTimeZoneID)
            }
        }
    }

    @ViewBuilder
    private var resolutionBanner: some View {
        switch wallTimeResolution {
        case .unique(let candidate):
            let c = pickedComponents
            let dayLabel = PeeGridFormatting.dateLabel(year: c.year, month: c.month, day: c.day)
            let timeLabel = PeeGridFormatting.time(hour: c.hour, minute: c.minute)
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(dayLabel) · \(timeLabel)")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                    Text("\(selectedTimeZoneID) (\(PeeGridFormatting.utcOffsetLabel(candidate.utcOffsetSeconds)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
            }

        case .ambiguous(let candidates):
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    "Yaz saati dönüşünde bu saat iki kez yaşandı. UTC farkını seç.",
                    systemImage: "clock.badge.questionmark"
                )
                .font(.footnote.weight(.medium))
                .foregroundStyle(.orange)

                Picker("UTC farkı", selection: $selectedUTCOffsetSeconds) {
                    Text("Seçiniz")
                        .tag(Int?.none)
                    ForEach(candidates, id: \.utcOffsetSeconds) { candidate in
                        Text(PeeGridFormatting.utcOffsetLabel(candidate.utcOffsetSeconds))
                            .tag(Optional(candidate.utcOffsetSeconds))
                    }
                }
                .pickerStyle(.menu)
            }

        case .nonexistent:
            Label(
                "Yaz saati geçişinde bu saat yaşanmadı. Başka bir dakika seç.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.footnote.weight(.medium))
            .foregroundStyle(.red)

        case .inFuture:
            Label(
                "Gelecek bir tarih veya saat eklenemez.",
                systemImage: "exclamationmark.circle.fill"
            )
            .font(.footnote.weight(.medium))
            .foregroundStyle(.red)

        case .invalidDate:
            Label(
                "Geçersiz takvim tarihi.",
                systemImage: "exclamationmark.circle.fill"
            )
            .font(.footnote.weight(.medium))
            .foregroundStyle(.red)
        }
    }

    private func saveEntry() {
        let c = pickedComponents
        let offsetToSend: Int?
        switch wallTimeResolution {
        case .ambiguous:
            offsetToSend = selectedUTCOffsetSeconds
        case .unique:
            offsetToSend = nil
        case .nonexistent, .inFuture, .invalidDate:
            return
        }

        let outcome = appState.addManualLog(
            year: c.year,
            month: c.month,
            day: c.day,
            hour: c.hour,
            minute: c.minute,
            timeZone: selectedTimeZone,
            selectedUTCOffsetSeconds: offsetToSend,
            now: Date()
        )
        switch outcome {
        case .saved:
            inlineFeedback = nil
            dismiss()
        case .duplicate(let existing):
            let date = PeeGridFormatting.dateLabel(
                year: existing.localYear,
                month: existing.localMonth,
                day: existing.localDay
            )
            let time = PeeGridFormatting.time(hour: existing.localHour, minute: existing.localMinute)
            inlineFeedback = "Bu dakika zaten kayıtlı: \(date) \(time) (\(existing.timeZoneIdentifier))."
        case .failed(let message):
            inlineFeedback = message
        }
    }
}

private struct TimeZonePickerSheet: View {
    @Binding var selectedIdentifier: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""

    private static let priorityZones = [
        "Europe/Istanbul",
        "Europe/Berlin",
        "Europe/London",
        "Europe/Paris",
        "Europe/Amsterdam",
        "America/New_York",
        "America/Los_Angeles",
        "Asia/Tokyo",
        "UTC"
    ]

    private var filteredIdentifiers: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let extras = all.filter { !Self.priorityZones.contains($0) }
            return Self.priorityZones.filter { all.contains($0) } + extras
        }
        return all.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List(filteredIdentifiers, id: \.self) { identifier in
                Button {
                    selectedIdentifier = identifier
                    dismiss()
                } label: {
                    HStack {
                        Text(identifier)
                            .foregroundStyle(.primary)
                        Spacer()
                        if identifier == selectedIdentifier {
                            Image(systemName: "checkmark")
                                .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                                .fontWeight(.semibold)
                        }
                    }
                }
                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
            }
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme))
            .searchable(text: $query, prompt: "Saat dilimi ara")
            .navigationTitle("Saat dilimi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                }
            }
        }
    }
}
