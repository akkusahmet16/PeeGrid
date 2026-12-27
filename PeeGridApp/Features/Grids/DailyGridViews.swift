import PeeGridCore
import SwiftUI

struct DailyHourSelection: Identifiable, Equatable {
    let hour: Int
    var id: Int { hour }
}

struct DailyMinuteSelection: Identifiable, Equatable {
    let hour: Int
    let minute: Int
    var id: Int { hour * GridConstants.minutesPerHour + minute }
}

struct DailyGridView: View {
    let snapshot: GridSnapshot

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedHour: DailyHourSelection?

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibleHourList
            } else {
                compactHeatmap
            }
        }
        .sheet(item: $selectedHour) { selection in
            DailyHourPickerSheet(snapshot: snapshot, hour: selection.hour)
        }
    }

    private var compactHeatmap: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                Text("24 saat × 60 dakika birleşik görünüm. Bir saate dokununca 6 × 10 dakika seçicisi açılır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)

                HStack(alignment: .top, spacing: 6) {
                    VStack(spacing: 0) {
                        ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                            Text(String(format: "%02d", hour))
                                .font(.system(size: 10, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 14)
                        }
                    }
                    .accessibilityHidden(true)

                    Canvas { context, size in
                        let rows = CGFloat(GridConstants.hoursPerDay)
                        let cols = CGFloat(GridConstants.minutesPerHour)
                        let cellW = size.width / cols
                        let cellH = size.height / rows
                        let gap: CGFloat = 0.8

                        for hour in 0..<GridConstants.hoursPerDay {
                            for minute in 0..<GridConstants.minutesPerHour {
                                let index = hour * GridConstants.minutesPerHour + minute
                                let count = snapshot.dailyIntensities[index]
                                let tier = snapshot.intensityTier(for: count)
                                let rect = CGRect(
                                    x: CGFloat(minute) * cellW + gap * 0.5,
                                    y: CGFloat(hour) * cellH + gap * 0.5,
                                    width: max(0.5, cellW - gap),
                                    height: max(0.5, cellH - gap)
                                )
                                context.fill(
                                    Path(rect),
                                    with: .color(PeeGridTheme.color(for: tier, scheme: colorScheme))
                                )
                            }
                        }
                    }
                    .frame(height: CGFloat(GridConstants.hoursPerDay) * 14)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let rowHeight: CGFloat = 14
                        let hour = min(GridConstants.hoursPerDay - 1, max(0, Int(location.y / rowHeight)))
                        selectedHour = DailyHourSelection(hour: hour)
                    }
                    .accessibilityRepresentation {
                        VStack(spacing: 0) {
                            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                                let filled = filledMinutesInDailyHour(hour)
                                Button("\(String(format: "%02d.00", hour)), \(filled) dakika dolu") {
                                    selectedHour = DailyHourSelection(hour: hour)
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(PeeGridTheme.surface(for: colorScheme))
                )
                .padding(.horizontal, 16)

                intensityLegend
                    .padding(.horizontal, 16)
            }
            .padding(.vertical, 14)
        }
    }

    private var accessibleHourList: some View {
        List {
            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                let filled = filledMinutesInDailyHour(hour)
                Button {
                    selectedHour = DailyHourSelection(hour: hour)
                } label: {
                    HStack {
                        Text(String(format: "%02d.00 – %02d.59", hour, hour))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                        Spacer()
                        Text("\(filled) / 60")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func filledMinutesInDailyHour(_ hour: Int) -> Int {
        let start = hour * GridConstants.minutesPerHour
        return snapshot.dailyIntensities[start..<(start + GridConstants.minutesPerHour)].count(where: { $0 > 0 })
    }

    private var intensityLegend: some View {
        HStack(spacing: 8) {
            Text("Yoğunluk")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(IntensityTier.allCases, id: \.self) { tier in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                    .frame(width: 14, height: 14)
            }
            Text("0 → 11+")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}

private struct DailyHourPickerSheet: View {
    let snapshot: GridSnapshot
    let hour: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedMinute: DailyMinuteSelection?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 10)

    var body: some View {
        NavigationStack {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    List {
                        ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                            let index = hour * GridConstants.minutesPerHour + minute
                            let count = snapshot.dailyIntensities[index]
                            Button {
                                selectedMinute = DailyMinuteSelection(hour: hour, minute: minute)
                            } label: {
                                HStack {
                                    Text(PeeGridFormatting.time(hour: hour, minute: minute))
                                        .font(.body.weight(.semibold))
                                        .monospacedDigit()
                                    Spacer()
                                    Text(count == 0 ? "Boş" : "\(PeeGridFormatting.integer(count)) kayıt")
                                        .font(.subheadline)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            LazyVGrid(columns: columns, spacing: 4) {
                                ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                                    let index = hour * GridConstants.minutesPerHour + minute
                                    let count = snapshot.dailyIntensities[index]
                                    let tier = snapshot.intensityTier(for: count)

                                    Button {
                                        selectedMinute = DailyMinuteSelection(hour: hour, minute: minute)
                                    } label: {
                                        VStack(spacing: 2) {
                                            Text(String(format: "%02d", minute))
                                                .font(.caption2.weight(.semibold))
                                                .monospacedDigit()
                                            if count > 0 {
                                                Text("\(count)")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .monospacedDigit()
                                            }
                                        }
                                        .foregroundStyle(PeeGridTheme.cellTextColor(for: tier, scheme: colorScheme))
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 36)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(PeeGridFormatting.time(hour: hour, minute: minute)), \(count) kayıt")
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                        .padding(.vertical, 16)
                    }
                }
            }
            .navigationTitle(String(format: "%02d.00 – %02d.59", hour, hour))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                }
            }
            .sheet(item: $selectedMinute) { selection in
                DailyMinuteBreakdownSheet(
                    snapshot: snapshot,
                    hour: selection.hour,
                    minute: selection.minute
                )
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct DailyMinuteBreakdownSheet: View {
    let snapshot: GridSnapshot
    let hour: Int
    let minute: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            List {
                ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                    let weeklyIndex = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
                    let count = snapshot.weeklyIntensities[weeklyIndex]
                    let tier = snapshot.intensityTier(for: count)

                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                            .frame(width: 22, height: 22)

                        Text(PeeGridFormatting.weekdayFull(weekday))
                            .font(.body)

                        Spacer()

                        Text(count == 0 ? "Boş" : "\(PeeGridFormatting.integer(count)) kayıt")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(count == 0 ? .secondary : .primary)
                    }
                }
            }
            .navigationTitle(PeeGridFormatting.time(hour: hour, minute: minute))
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
