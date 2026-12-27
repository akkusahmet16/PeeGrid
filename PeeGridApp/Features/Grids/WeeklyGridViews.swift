import PeeGridCore
import SwiftUI

struct WeeklyMinuteSelection: Identifiable, Equatable {
    let weekday: Int
    let hour: Int
    let minute: Int

    var id: Int { weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute }
}

struct WeeklyHourSelection: Identifiable, Equatable {
    let hour: Int
    let minute: Int
    let weekday: Int?

    var id: Int { hour * GridConstants.minutesPerHour + minute }
}

struct WeeklyGridView: View {
    let snapshot: GridSnapshot
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedHour: WeeklyHourSelection?

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if dynamicTypeSize.isAccessibilitySize {
                    accessibleHourList
                } else {
                    stickyDayHeader
                    Divider()
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 4) {
                            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                                hourRow(hour: hour)
                                    .id(hour)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Şimdi") {
                        let now = PeeGridFormatting.currentLocalComponents(date: Date())
                        if reduceMotion {
                            proxy.scrollTo(now.hour, anchor: .center)
                        } else {
                            withAnimation {
                                proxy.scrollTo(now.hour, anchor: .center)
                            }
                        }
                        selectedHour = WeeklyHourSelection(
                            hour: now.hour,
                            minute: now.minute,
                            weekday: now.weekday
                        )
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .sheet(item: $selectedHour) { selection in
                WeeklyHourDetailSheet(
                    snapshot: snapshot,
                    initialHour: selection.hour,
                    initialMinute: selection.minute,
                    highlightedWeekday: selection.weekday,
                    onInspectWeeklyMinute: onInspectWeeklyMinute
                )
            }
        }
    }

    private var stickyDayHeader: some View {
        HStack(spacing: 4) {
            Text("Saat")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .leading)

            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                Text(PeeGridFormatting.weekdayShort(weekday))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(PeeGridTheme.surface(for: colorScheme))
    }

    private func hourRow(hour: Int) -> some View {
        HStack(spacing: 4) {
            Text(String(format: "%02d", hour))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .leading)

            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                let summary = snapshot.hourSummary(weekday: weekday, hour: hour)
                let filled = summary?.filledMinutes ?? 0
                Button {
                    selectedHour = WeeklyHourSelection(hour: hour, minute: 0, weekday: weekday)
                } label: {
                    Text(filled == 0 ? "0" : "\(filled)")
                        .font(.caption2.weight(filled > 0 ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(PeeGridTheme.hourCellTextColor(filledMinutes: filled, scheme: colorScheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(PeeGridTheme.hourColor(filledMinutes: filled, scheme: colorScheme))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PeeGridFormatting.voiceOverHour(weekday: weekday, hour: hour, filledMinutes: filled))
                .accessibilityHint("60 dakikalık ayrıntıyı açar")
            }
        }
    }

    private var accessibleHourList: some View {
        List {
            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                let totalFilled = (0..<GridConstants.daysPerWeek).reduce(0) { sum, day in
                    sum + (snapshot.hourSummary(weekday: day, hour: hour)?.filledMinutes ?? 0)
                }
                Button {
                    selectedHour = WeeklyHourSelection(hour: hour, minute: 0, weekday: nil)
                } label: {
                    HStack {
                        Text(String(format: "%02d.00 – %02d.59", hour, hour))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                        Spacer()
                        Text("\(totalFilled) / 420")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .id(hour)
            }
        }
        .listStyle(.plain)
    }
}

struct WeeklyHourDetailSheet: View {
    let snapshot: GridSnapshot
    let initialHour: Int
    let initialMinute: Int
    let highlightedWeekday: Int?
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedMinute: WeeklyMinuteSelection?

    private var initialRowID: Int {
        initialHour * GridConstants.minutesPerHour + initialMinute
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    if dynamicTypeSize.isAccessibilitySize {
                        accessibleMinuteList
                    } else {
                        headerRow
                        Divider()
                        ScrollView(.vertical) {
                            LazyVStack(spacing: 3, pinnedViews: [.sectionHeaders]) {
                                ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                                    Section {
                                        ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                                            minuteRow(hour: hour, minute: minute)
                                                .id(hour * GridConstants.minutesPerHour + minute)
                                        }
                                    } header: {
                                        Text(String(format: "%02d.00", hour))
                                            .font(.caption.weight(.bold))
                                            .monospacedDigit()
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(PeeGridTheme.background(for: colorScheme))
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 16)
                        }
                    }
                }
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(initialRowID, anchor: .center)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Kapat") {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Şimdi") {
                            let now = PeeGridFormatting.currentLocalComponents(date: Date())
                            let targetID = now.hour * GridConstants.minutesPerHour + now.minute
                            if reduceMotion {
                                proxy.scrollTo(targetID, anchor: .center)
                            } else {
                                withAnimation {
                                    proxy.scrollTo(targetID, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Dakika ayrıntısı")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selectedMinute) { selection in
                let index = selection.weekday * GridConstants.dailyCellCount + selection.hour * GridConstants.minutesPerHour + selection.minute
                let count = snapshot.weeklyIntensities[index]
                MinuteReadOnlySheet(
                    weekday: selection.weekday,
                    hour: selection.hour,
                    minute: selection.minute,
                    count: count
                )
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 4) {
            Text("Dk")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)

            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                Text(PeeGridFormatting.weekdayShort(weekday))
                    .font(.caption2.weight(highlightedWeekday == weekday ? .bold : .semibold))
                    .foregroundStyle(highlightedWeekday == weekday ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(PeeGridTheme.surface(for: colorScheme))
    }

    private func minuteRow(hour: Int, minute: Int) -> some View {
        let isHighlightedMinute = hour == initialHour && minute == initialMinute
        return HStack(spacing: 4) {
            Text(PeeGridFormatting.time(hour: hour, minute: minute))
                .font(.caption2.weight(isHighlightedMinute ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isHighlightedMinute ? .primary : .secondary)
                .frame(width: 44, alignment: .leading)

            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                let index = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
                let count = snapshot.weeklyIntensities[index]
                let tier = snapshot.intensityTier(for: count)
                let isTargetCell = isHighlightedMinute && highlightedWeekday == weekday

                Button {
                    let weeklyIndex = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
                    if let onInspectWeeklyMinute {
                        onInspectWeeklyMinute(weeklyIndex)
                    } else {
                        selectedMinute = WeeklyMinuteSelection(weekday: weekday, hour: hour, minute: minute)
                    }
                } label: {
                    Text(count > 0 ? "\(count)" : "")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(PeeGridTheme.cellTextColor(for: tier, scheme: colorScheme))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(isTargetCell ? Color.primary : Color.clear, lineWidth: 1.5)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PeeGridFormatting.voiceOverMinute(weekday: weekday, hour: hour, minute: minute, count: count))
            }
        }
    }

    private var accessibleMinuteList: some View {
        List {
            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                Section(String(format: "%02d.00", hour)) {
                    ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                        let totalForMinute = snapshot.dailyIntensities[hour * GridConstants.minutesPerHour + minute]
                        Button {
                            selectedMinute = WeeklyMinuteSelection(
                                weekday: highlightedWeekday ?? 0,
                                hour: hour,
                                minute: minute
                            )
                        } label: {
                            HStack {
                                Text(PeeGridFormatting.time(hour: hour, minute: minute))
                                    .font(.body.weight(.semibold))
                                    .monospacedDigit()
                                Spacer()
                                Text(totalForMinute == 0 ? "Boş" : "\(PeeGridFormatting.integer(totalForMinute)) kayıt")
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .id(hour * GridConstants.minutesPerHour + minute)
                    }
                }
            }
        }
        .listStyle(.plain)
    }
}

private struct MinuteReadOnlySheet: View {
    let weekday: Int
    let hour: Int
    let minute: Int
    let count: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tier = GridEngine.intensityTier(for: count)
        ScrollView {
            VStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                    .frame(width: 56, height: 56)
                    .overlay(
                        Text("\(count)")
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(PeeGridTheme.cellTextColor(for: tier, scheme: colorScheme))
                    )

                Text("\(PeeGridFormatting.weekdayFull(weekday)) · \(PeeGridFormatting.time(hour: hour, minute: minute))")
                    .font(.headline)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)

                Text(count == 0 ? "Bu hücre henüz boş." : "\(PeeGridFormatting.integer(count)) geçerli kayıt var.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button("Kapat") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(PeeGridTheme.accent)
                .foregroundStyle(PeeGridTheme.inkOnAccent)
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(PeeGridTheme.background(for: colorScheme))
        .presentationDetents([.medium, .large])
    }
}
