import PeeGridCore
import SwiftUI

struct DailyHourSelection: Identifiable, Equatable, Hashable {
    let hour: Int
    var id: Int { hour }
}

struct DailyMinuteSelection: Identifiable, Equatable, Hashable {
    let hour: Int
    let minute: Int
    var id: Int { hour * GridConstants.minutesPerHour + minute }
}

struct DailyGridView: View {
    let snapshot: GridSnapshot

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedHour: DailyHourSelection?

    private var currentHour: Int {
        PeeGridFormatting.currentLocalComponents(date: Date()).hour
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibleHourList
            } else {
                compactHeatmap
            }
        }
        .sensoryFeedback(.selection, trigger: selectedHour)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Şimdi") {
                    selectedHour = DailyHourSelection(hour: currentHour)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
            }
        }
        .navigationDestination(item: $selectedHour) { selection in
            DailyHourGalleryView(snapshot: snapshot, initialHour: selection.hour)
        }
    }

    private var compactHeatmap: some View {
        let nowHour = currentHour
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                Text("24 saat × 60 dakika haritası. Bir saate dokunarak 60 dakikalık galeriye in.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, PeeGridSpacing.m)

                VStack(spacing: PeeGridSpacing.xs) {
                    minuteScaleHeader

                    HStack(alignment: .top, spacing: PeeGridSpacing.s) {
                        VStack(spacing: 0) {
                            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                                HStack(spacing: PeeGridSpacing.xxs) {
                                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                                        .fill(hour == nowHour ? PeeGridTheme.accent : Color.clear)
                                        .frame(width: 2.5, height: 9)

                                    Text(String(format: "%02d", hour))
                                        .font(.system(size: 11, weight: hour == nowHour ? .bold : .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(hour == nowHour ? PeeGridTheme.accentText(for: colorScheme) : .secondary)
                                }
                                .frame(width: 28, height: 13, alignment: .trailing)
                            }
                        }
                        .accessibilityHidden(true)

                        Canvas { context, size in
                            let rows = CGFloat(GridConstants.hoursPerDay)
                            let cols = CGFloat(GridConstants.minutesPerHour)
                            let cellW = size.width / cols
                            let cellH = size.height / rows
                            let gap: CGFloat = 1.0

                            // Subtle row wash for the current hour
                            let currentRowRect = CGRect(
                                x: 0,
                                y: CGFloat(nowHour) * cellH,
                                width: size.width,
                                height: cellH
                            )
                            context.fill(
                                Path(roundedRect: currentRowRect, cornerRadius: 2),
                                with: .color(PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.08 : 0.12))
                            )

                            for hour in 0..<GridConstants.hoursPerDay {
                                for minute in 0..<GridConstants.minutesPerHour {
                                    let index = hour * GridConstants.minutesPerHour + minute
                                    let count = snapshot.dailyIntensities[index]
                                    let tier = snapshot.intensityTier(for: count)
                                    let rect = CGRect(
                                        x: CGFloat(minute) * cellW + gap * 0.5,
                                        y: CGFloat(hour) * cellH + gap * 0.5,
                                        width: max(0.75, cellW - gap),
                                        height: max(0.75, cellH - gap)
                                    )
                                    context.fill(
                                        Path(roundedRect: rect, cornerRadius: 1.5),
                                        with: .color(PeeGridTheme.color(for: tier, scheme: colorScheme))
                                    )
                                }
                            }
                        }
                        .frame(height: CGFloat(GridConstants.hoursPerDay) * 13)
                        .contentShape(.rect)
                        .onTapGesture { location in
                            let rowHeight: CGFloat = 13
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
                }
                .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.sm)
                .padding(.horizontal, PeeGridSpacing.m)

                IntensityLegendView()
                    .peeGridCard(cornerRadius: PeeGridRadius.tray, padding: PeeGridSpacing.sm)
                    .padding(.horizontal, PeeGridSpacing.m)
            }
            .padding(.top, PeeGridSpacing.s)
            .padding(.bottom, PeeGridSpacing.m)
        }
    }

    private var minuteScaleHeader: some View {
        HStack(spacing: PeeGridSpacing.s) {
            Spacer()
                .frame(width: 28)

            HStack {
                Text("00")
                Spacer()
                Text("15")
                Spacer()
                Text("30")
                Spacer()
                Text("45")
                Spacer()
                Text("59")
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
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
                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
            }
        }
        .scrollContentBackground(.hidden)
        .background(PeeGridTheme.background(for: colorScheme))
    }

    private func filledMinutesInDailyHour(_ hour: Int) -> Int {
        let start = hour * GridConstants.minutesPerHour
        return snapshot.dailyIntensities[start..<(start + GridConstants.minutesPerHour)].count(where: { $0 > 0 })
    }
}

struct DailyHourGalleryView: View {
    let snapshot: GridSnapshot
    let initialHour: Int

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    @State private var selectedHour: Int
    @State private var selectedMinute: DailyMinuteSelection?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: PeeGridSpacing.xs), count: 10)

    init(snapshot: GridSnapshot, initialHour: Int) {
        self.snapshot = snapshot
        self.initialHour = initialHour
        _selectedHour = State(initialValue: min(GridConstants.hoursPerDay - 1, max(0, initialHour)))
    }

    private var currentHour: Int {
        PeeGridFormatting.currentLocalComponents(date: Date()).hour
    }

    private func filledMinutesInDailyHour(_ hour: Int) -> Int {
        let start = hour * GridConstants.minutesPerHour
        return snapshot.dailyIntensities[start..<(start + GridConstants.minutesPerHour)].count(where: { $0 > 0 })
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 0) {
                    hourStepperHeader
                        .padding(.horizontal, PeeGridSpacing.m)
                        .padding(.vertical, PeeGridSpacing.s)

                    List {
                        ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                            let index = selectedHour * GridConstants.minutesPerHour + minute
                            let count = snapshot.dailyIntensities[index]
                            Button {
                                selectedMinute = DailyMinuteSelection(hour: selectedHour, minute: minute)
                            } label: {
                                HStack {
                                    Text(PeeGridFormatting.time(hour: selectedHour, minute: minute))
                                        .font(.body.weight(.semibold))
                                        .monospacedDigit()
                                    Spacer()
                                    Text(count == 0 ? "Boş" : "\(PeeGridFormatting.integer(count)) kayıt")
                                        .font(.subheadline)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: PeeGridSpacing.s) {
                        hourStepperHeader
                            .padding(.horizontal, PeeGridSpacing.m)

                        TabView(selection: $selectedHour) {
                            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                                minuteGridCard(hour: hour)
                                    .padding(.horizontal, PeeGridSpacing.m)
                                    .padding(.vertical, PeeGridSpacing.s)
                                    .tag(hour)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(height: 292)

                        HourFilmstripView(
                            selectedHour: selectedHour,
                            filledMinutesForHour: filledMinutesInDailyHour,
                            currentHour: currentHour
                        ) { hour in
                            setHour(hour)
                        }

                        IntensityLegendView()
                            .peeGridCard(cornerRadius: PeeGridRadius.tray, padding: PeeGridSpacing.sm)
                            .padding(.horizontal, PeeGridSpacing.m)
                    }
                    .padding(.vertical, PeeGridSpacing.s)
                }
            }
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .navigationTitle("Günün Tamamı")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selectedHour)
        .sensoryFeedback(.selection, trigger: selectedMinute)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Şimdi") {
                    setHour(currentHour)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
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

    private var hourStepperHeader: some View {
        let filled = filledMinutesInDailyHour(selectedHour)
        return HStack(spacing: PeeGridSpacing.s) {
            Button {
                setHour(max(0, selectedHour - 1))
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.bold())
                    .foregroundStyle(selectedHour > 0 ? .primary : .tertiary)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                    )
                    .contentShape(.circle)
            }
            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
            .disabled(selectedHour == 0)
            .accessibilityLabel("Önceki saat")

            Spacer(minLength: PeeGridSpacing.xs)

            VStack(spacing: PeeGridSpacing.xxs) {
                Text(String(format: "%02d.00 – %02d.59", selectedHour, selectedHour))
                    .font(.headline.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())

                Text("\(filled) / 60 dk dolu")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: PeeGridSpacing.xs)

            Button {
                setHour(min(GridConstants.hoursPerDay - 1, selectedHour + 1))
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.bold())
                    .foregroundStyle(selectedHour < GridConstants.hoursPerDay - 1 ? .primary : .tertiary)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                    )
                    .contentShape(.circle)
            }
            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
            .disabled(selectedHour == GridConstants.hoursPerDay - 1)
            .accessibilityLabel("Sonraki saat")
        }
    }

    private func minuteGridCard(hour: Int) -> some View {
        LazyVGrid(columns: columns, spacing: PeeGridSpacing.xs) {
            ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                let index = hour * GridConstants.minutesPerHour + minute
                let count = snapshot.dailyIntensities[index]
                let tier = snapshot.intensityTier(for: count)

                Button {
                    selectedMinute = DailyMinuteSelection(hour: hour, minute: minute)
                } label: {
                    VStack(spacing: 1) {
                        Text(String(format: "%02d", minute))
                            .font(.system(size: 11, weight: count > 0 ? .bold : .medium))
                            .monospacedDigit()
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 10, weight: .bold))
                                .monospacedDigit()
                                .minimumScaleFactor(0.75)
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(PeeGridTheme.cellTextColor(for: tier, scheme: colorScheme))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                differentiateWithoutColor && count > 0
                                    ? Color.primary.opacity(0.45)
                                    : Color.clear,
                                lineWidth: differentiateWithoutColor && count > 0 ? 0.75 : 0
                            )
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.92))
                .accessibilityLabel("\(PeeGridFormatting.time(hour: hour, minute: minute)), \(count) kayıt")
            }
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.sm)
    }

    private func setHour(_ hour: Int) {
        let clamped = min(GridConstants.hoursPerDay - 1, max(0, hour))
        guard clamped != selectedHour else { return }
        if reduceMotion {
            selectedHour = clamped
        } else {
            withAnimation(PeeGridMotion.snappyState) {
                selectedHour = clamped
            }
        }
    }
}

private struct DailyMinuteBreakdownSheet: View {
    let snapshot: GridSnapshot
    let hour: Int
    let minute: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var maxDayCount: Int {
        (0..<GridConstants.daysPerWeek).reduce(1) { currentMax, weekday in
            let index = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
            return max(currentMax, snapshot.weeklyIntensities[index])
        }
    }

    var body: some View {
        let peak = maxDayCount
        NavigationStack {
            List {
                ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                    let weeklyIndex = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
                    let count = snapshot.weeklyIntensities[weeklyIndex]
                    let tier = snapshot.intensityTier(for: count)

                    VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                        HStack(spacing: PeeGridSpacing.sm) {
                            RoundedRectangle(cornerRadius: PeeGridRadius.cell, style: .continuous)
                                .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                                .frame(width: 24, height: 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: PeeGridRadius.cell, style: .continuous)
                                        .strokeBorder(PeeGridTheme.subtleBorder(for: colorScheme), lineWidth: 0.5)
                                )

                            Text(PeeGridFormatting.weekdayFull(weekday))
                                .font(.body.weight(count > 0 ? .semibold : .regular))

                            Spacer()

                            Text(count == 0 ? "Boş" : "\(PeeGridFormatting.integer(count)) kayıt")
                                .font(.subheadline.weight(count > 0 ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(count == 0 ? .secondary : .primary)
                        }

                        if count > 0 {
                            PrecisionProgressBar(filled: count, target: peak, height: 4)
                        }
                    }
                    .padding(.vertical, PeeGridSpacing.xxs)
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }
            }
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme))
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
