import PeeGridCore
import SwiftUI

struct WeeklyMinuteSelection: Identifiable, Equatable, Hashable {
    let weekday: Int
    let hour: Int
    let minute: Int

    var id: Int { weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute }
}

struct WeeklyHourSelection: Identifiable, Equatable, Hashable {
    let hour: Int
    let minute: Int
    let weekday: Int?

    var id: Int { hour * GridConstants.minutesPerHour + minute }
}

enum DayPeriod: Int, CaseIterable, Identifiable, Hashable {
    case night = 0
    case morning = 1
    case afternoon = 2
    case evening = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .night: return "Gece"
        case .morning: return "Sabah"
        case .afternoon: return "Öğlen"
        case .evening: return "Akşam"
        }
    }

    var rangeLabel: String {
        switch self {
        case .night: return "00–05"
        case .morning: return "06–11"
        case .afternoon: return "12–17"
        case .evening: return "18–23"
        }
    }

    var iconName: String {
        switch self {
        case .night: return "moon.stars.fill"
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "sunset.fill"
        }
    }

    var hours: Range<Int> {
        let start = rawValue * 6
        return start..<(start + 6)
    }

    static func containing(hour: Int) -> DayPeriod {
        let clamped = min(GridConstants.hoursPerDay - 1, max(0, hour))
        return DayPeriod(rawValue: clamped / 6) ?? .night
    }
}

private enum WeeklyGalleryRoute: Identifiable, Hashable {
    case period(DayPeriod)
    case hour(WeeklyHourSelection)

    var id: String {
        switch self {
        case .period(let period):
            return "period:\(period.rawValue)"
        case .hour(let selection):
            return "hour:\(selection.id):\(selection.weekday ?? -1)"
        }
    }
}

// MARK: - Level 1: 2x2 Week Period Gallery

struct WeeklyGridView: View {
    let snapshot: GridSnapshot
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var route: WeeklyGalleryRoute?

    private let gridColumns = [
        GridItem(.flexible(), spacing: PeeGridSpacing.s),
        GridItem(.flexible(), spacing: PeeGridSpacing.s)
    ]

    private var nowComponents: (weekday: Int, hour: Int, minute: Int) {
        PeeGridFormatting.currentLocalComponents(date: Date())
    }

    var body: some View {
        let now = nowComponents
        let currentPeriod = DayPeriod.containing(hour: now.hour)

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessiblePeriodList(currentPeriod: currentPeriod)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                        LazyVGrid(columns: gridColumns, spacing: PeeGridSpacing.s) {
                            ForEach(DayPeriod.allCases) { period in
                                DayPeriodGalleryCard(
                                    period: period,
                                    snapshot: snapshot,
                                    isCurrentPeriod: period == currentPeriod,
                                    currentWeekday: now.weekday,
                                    currentHour: now.hour
                                ) {
                                    route = .period(period)
                                }
                            }
                        }

                        IntensityLegendView()
                            .peeGridCard(cornerRadius: PeeGridRadius.tray, padding: PeeGridSpacing.sm)
                    }
                    .padding(.horizontal, PeeGridSpacing.m)
                    .padding(.top, PeeGridSpacing.s)
                    .padding(.bottom, PeeGridSpacing.m)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: route)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Şimdi") {
                    let current = PeeGridFormatting.currentLocalComponents(date: Date())
                    route = .hour(
                        WeeklyHourSelection(
                            hour: current.hour,
                            minute: current.minute,
                            weekday: current.weekday
                        )
                    )
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
            }
        }
        .navigationDestination(item: $route) { target in
            switch target {
            case .period(let period):
                WeeklyPeriodDetailView(
                    snapshot: snapshot,
                    initialPeriod: period,
                    onInspectWeeklyMinute: onInspectWeeklyMinute
                )
            case .hour(let selection):
                WeeklyHourGalleryView(
                    snapshot: snapshot,
                    initialHour: selection.hour,
                    initialMinute: selection.minute,
                    initialWeekday: selection.weekday,
                    onInspectWeeklyMinute: onInspectWeeklyMinute
                )
            }
        }
    }

    private func accessiblePeriodList(currentPeriod: DayPeriod) -> some View {
        List {
            ForEach(DayPeriod.allCases) { period in
                let filled = periodFilledMinutes(period)
                Button {
                    route = .period(period)
                } label: {
                    HStack(spacing: PeeGridSpacing.sm) {
                        Image(systemName: period.iconName)
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))

                        VStack(alignment: .leading, spacing: PeeGridSpacing.xxs) {
                            HStack(spacing: PeeGridSpacing.s) {
                                Text(period.title)
                                    .font(.body.bold())
                                if period == currentPeriod {
                                    Circle()
                                        .fill(PeeGridTheme.accent)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            Text(period.rangeLabel)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text("\(PeeGridFormatting.integer(filled)) / 2.520")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)

                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                }
                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
            }
        }
        .scrollContentBackground(.hidden)
        .background(PeeGridTheme.background(for: colorScheme))
    }

    private func periodFilledMinutes(_ period: DayPeriod) -> Int {
        var total = 0
        for hour in period.hours {
            for weekday in 0..<GridConstants.daysPerWeek {
                total += snapshot.hourSummary(weekday: weekday, hour: hour)?.filledMinutes ?? 0
            }
        }
        return total
    }
}

private struct DayPeriodGalleryCard: View {
    let period: DayPeriod
    let snapshot: GridSnapshot
    let isCurrentPeriod: Bool
    let currentWeekday: Int
    let currentHour: Int
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private static let dayInitials = ["P", "S", "Ç", "P", "C", "C", "P"]

    private var periodFilled: Int {
        var total = 0
        for hour in period.hours {
            for weekday in 0..<GridConstants.daysPerWeek {
                total += snapshot.hourSummary(weekday: weekday, hour: hour)?.filledMinutes ?? 0
            }
        }
        return total
    }

    var body: some View {
        let filledCount = periodFilled
        Button(action: action) {
            VStack(alignment: .leading, spacing: PeeGridSpacing.xs) {
                HStack(spacing: PeeGridSpacing.xs) {
                    Image(systemName: period.iconName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                        .accessibilityHidden(true)

                    Text(period.title)
                        .font(.headline.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: PeeGridSpacing.xxs)

                    if isCurrentPeriod {
                        Circle()
                            .fill(PeeGridTheme.accent)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }

                    Text(period.rangeLabel)
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: PeeGridSpacing.xxs) {
                    Canvas { context, size in
                        let rows = 6
                        let cols = GridConstants.daysPerWeek
                        let gap: CGFloat = 2.5
                        let cellW = (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
                        let cellH = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
                        let startHour = period.hours.lowerBound

                        for rowIndex in 0..<rows {
                            let hour = startHour + rowIndex
                            for weekday in 0..<cols {
                                let filled = snapshot.hourSummary(weekday: weekday, hour: hour)?.filledMinutes ?? 0
                                let rect = CGRect(
                                    x: CGFloat(weekday) * (cellW + gap),
                                    y: CGFloat(rowIndex) * (cellH + gap),
                                    width: max(1, cellW),
                                    height: max(1, cellH)
                                )
                                let path = Path(roundedRect: rect, cornerRadius: 2.5)
                                context.fill(path, with: .color(PeeGridTheme.hourColor(filledMinutes: filled, scheme: colorScheme)))

                                let isNowCell = hour == currentHour && weekday == currentWeekday
                                if isNowCell {
                                    let strokeColor = colorScheme == .dark ? PeeGridTheme.accent : Color.primary
                                    context.stroke(path, with: .color(strokeColor), lineWidth: 1.25)
                                } else if differentiateWithoutColor && filled > 0 {
                                    context.stroke(path, with: .color(Color.primary.opacity(0.35)), lineWidth: 0.75)
                                }
                            }
                        }
                    }
                    .frame(height: 50)
                    .accessibilityHidden(true)

                    HStack(spacing: 2.5) {
                        ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                            Text(Self.dayInitials[weekday])
                                .font(.system(size: 10, weight: weekday == currentWeekday && isCurrentPeriod ? .bold : .medium))
                                .foregroundStyle(weekday == currentWeekday && isCurrentPeriod ? .primary : .secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                }

                HStack(spacing: PeeGridSpacing.xs) {
                    Text("\(PeeGridFormatting.integer(filledCount)) / 2.520 dk")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Spacer(minLength: PeeGridSpacing.xxs)

                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(period.title), \(period.rangeLabel), \(PeeGridFormatting.integer(filledCount)) bölü 2.520 dakika dolu")
        .accessibilityHint("Bu 6 saatlik dönemin ayrıntısını açar")
    }
}

// MARK: - Level 2: 6-Hour Period Detail

struct WeeklyPeriodDetailView: View {
    let snapshot: GridSnapshot
    let initialPeriod: DayPeriod
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Namespace private var periodNamespace

    @State private var activePeriod: DayPeriod
    @State private var selectedHour: WeeklyHourSelection?

    init(
        snapshot: GridSnapshot,
        initialPeriod: DayPeriod,
        onInspectWeeklyMinute: ((Int) -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.initialPeriod = initialPeriod
        self.onInspectWeeklyMinute = onInspectWeeklyMinute
        _activePeriod = State(initialValue: initialPeriod)
    }

    private var nowComponents: (weekday: Int, hour: Int, minute: Int) {
        PeeGridFormatting.currentLocalComponents(date: Date())
    }

    var body: some View {
        let now = nowComponents
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 0) {
                    periodSwitcherTray
                        .padding(.horizontal, PeeGridSpacing.m)
                        .padding(.vertical, PeeGridSpacing.s)

                    List {
                        ForEach(activePeriod.hours, id: \.self) { hour in
                            let totalFilled = (0..<GridConstants.daysPerWeek).reduce(0) { sum, day in
                                sum + (snapshot.hourSummary(weekday: day, hour: hour)?.filledMinutes ?? 0)
                            }
                            Button {
                                selectedHour = WeeklyHourSelection(hour: hour, minute: 0, weekday: now.weekday)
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
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: PeeGridSpacing.m) {
                        periodSwitcherTray

                        VStack(spacing: PeeGridSpacing.s) {
                            weekdayHeader(currentWeekday: now.weekday)

                            Rectangle()
                                .fill(PeeGridTheme.subtleBorder(for: colorScheme))
                                .frame(height: 0.5)

                            VStack(spacing: PeeGridSpacing.xs) {
                                ForEach(activePeriod.hours, id: \.self) { hour in
                                    hourRow(hour: hour, currentWeekday: now.weekday, currentHour: now.hour)
                                }
                            }
                        }
                        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.sm)

                        IntensityLegendView()
                            .peeGridCard(cornerRadius: PeeGridRadius.tray, padding: PeeGridSpacing.sm)
                    }
                    .padding(.horizontal, PeeGridSpacing.m)
                    .padding(.vertical, PeeGridSpacing.sm)
                }
            }
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .navigationTitle("\(activePeriod.title) · \(activePeriod.rangeLabel)")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: activePeriod)
        .sensoryFeedback(.selection, trigger: selectedHour)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Şimdi") {
                    let current = PeeGridFormatting.currentLocalComponents(date: Date())
                    selectedHour = WeeklyHourSelection(
                        hour: current.hour,
                        minute: current.minute,
                        weekday: current.weekday
                    )
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
            }
        }
        .navigationDestination(item: $selectedHour) { selection in
            WeeklyHourGalleryView(
                snapshot: snapshot,
                initialHour: selection.hour,
                initialMinute: selection.minute,
                initialWeekday: selection.weekday,
                onInspectWeeklyMinute: onInspectWeeklyMinute
            )
        }
    }

    private var periodSwitcherTray: some View {
        HStack(spacing: PeeGridSpacing.xs) {
            ForEach(DayPeriod.allCases) { period in
                let isSelected = period == activePeriod
                Button {
                    guard activePeriod != period else { return }
                    if reduceMotion {
                        activePeriod = period
                    } else {
                        withAnimation(PeeGridMotion.snappyState) {
                            activePeriod = period
                        }
                    }
                } label: {
                    Text(period.rangeLabel)
                        .font(.caption.weight(isSelected ? .bold : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 38)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(PeeGridTheme.surface(for: colorScheme))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(PeeGridTheme.accent, lineWidth: 1.25)
                                    )
                                    .shadow(
                                        color: PeeGridTheme.cardShadow(for: colorScheme),
                                        radius: 4,
                                        x: 0,
                                        y: 2
                                    )
                                    .matchedGeometryEffect(id: "activePeriod", in: periodNamespace)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))
                .accessibilityLabel("\(period.title), \(period.rangeLabel)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(PeeGridSpacing.xs)
        .background(
            RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                .strokeBorder(PeeGridTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
        )
    }

    private func weekdayHeader(currentWeekday: Int) -> some View {
        HStack(spacing: PeeGridSpacing.xs) {
            Text("Saat")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)

            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                let isToday = weekday == currentWeekday
                VStack(spacing: PeeGridSpacing.xxs) {
                    Text(PeeGridFormatting.weekdayShort(weekday))
                        .font(.caption.weight(isToday ? .bold : .semibold))
                        .foregroundStyle(isToday ? .primary : .secondary)

                    Circle()
                        .fill(isToday ? PeeGridTheme.accent : Color.clear)
                        .frame(width: 4, height: 4)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func hourRow(hour: Int, currentWeekday: Int, currentHour: Int) -> some View {
        let isCurrentHour = hour == currentHour
        return HStack(spacing: PeeGridSpacing.xs) {
            Text(String(format: "%02d", hour))
                .font(.caption.weight(isCurrentHour ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isCurrentHour ? PeeGridTheme.accentText(for: colorScheme) : .secondary)
                .frame(width: 34, alignment: .leading)

            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                let summary = snapshot.hourSummary(weekday: weekday, hour: hour)
                let filled = summary?.filledMinutes ?? 0
                let isNowCell = isCurrentHour && weekday == currentWeekday

                Button {
                    selectedHour = WeeklyHourSelection(hour: hour, minute: 0, weekday: weekday)
                } label: {
                    Text(filled == 0 ? "0" : "\(filled)")
                        .font(.subheadline.weight(filled > 0 ? .semibold : .regular))
                        .monospacedDigit()
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                        .foregroundStyle(PeeGridTheme.hourCellTextColor(filledMinutes: filled, scheme: colorScheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: PeeGridRadius.cellLarge, style: .continuous)
                                .fill(PeeGridTheme.hourColor(filledMinutes: filled, scheme: colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: PeeGridRadius.cellLarge, style: .continuous)
                                .strokeBorder(
                                    isNowCell
                                        ? (colorScheme == .dark ? PeeGridTheme.accent : Color.primary)
                                        : (differentiateWithoutColor && filled > 0
                                            ? Color.primary.opacity(0.45)
                                            : Color.clear),
                                    lineWidth: isNowCell ? 1.5 : (differentiateWithoutColor && filled > 0 ? 0.75 : 0)
                                )
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
                .accessibilityLabel(PeeGridFormatting.voiceOverHour(weekday: weekday, hour: hour, filledMinutes: filled))
                .accessibilityHint("60 dakikalık galeriyi açar")
            }
        }
    }
}

// MARK: - Level 3: Swipeable Hour & 6x10 Minute Gallery

struct WeeklyHourGalleryView: View {
    let snapshot: GridSnapshot
    let initialHour: Int
    let initialMinute: Int
    let initialWeekday: Int?
    var onInspectWeeklyMinute: ((Int) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Namespace private var dayNamespace

    @State private var selectedWeekday: Int
    @State private var selectedHour: Int
    @State private var highlightedTarget: (weekday: Int, hour: Int, minute: Int)?
    @State private var selectedMinute: WeeklyMinuteSelection?

    private let minuteColumns = Array(repeating: GridItem(.flexible(), spacing: PeeGridSpacing.xs), count: 10)

    init(
        snapshot: GridSnapshot,
        initialHour: Int,
        initialMinute: Int,
        initialWeekday: Int?,
        onInspectWeeklyMinute: ((Int) -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.initialHour = initialHour
        self.initialMinute = initialMinute
        self.initialWeekday = initialWeekday
        self.onInspectWeeklyMinute = onInspectWeeklyMinute

        let now = PeeGridFormatting.currentLocalComponents(date: Date())
        let resolvedWeekday = initialWeekday ?? now.weekday
        let resolvedHour = min(GridConstants.hoursPerDay - 1, max(0, initialHour))
        _selectedWeekday = State(initialValue: resolvedWeekday)
        _selectedHour = State(initialValue: resolvedHour)
        _highlightedTarget = State(initialValue: initialMinute > 0 ? (resolvedWeekday, resolvedHour, initialMinute) : nil)
    }

    private var currentComponents: (weekday: Int, hour: Int, minute: Int) {
        PeeGridFormatting.currentLocalComponents(date: Date())
    }

    var body: some View {
        let now = currentComponents
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibleView(now: now)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: PeeGridSpacing.s) {
                        daySwitcherTray
                            .padding(.horizontal, PeeGridSpacing.m)

                        hourStepperHeader
                            .padding(.horizontal, PeeGridSpacing.m)

                        TabView(selection: $selectedHour) {
                            ForEach(0..<GridConstants.hoursPerDay, id: \.self) { hour in
                                minuteGridCard(hour: hour, weekday: selectedWeekday)
                                    .padding(.horizontal, PeeGridSpacing.m)
                                    .padding(.vertical, PeeGridSpacing.s)
                                    .tag(hour)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(height: 292)

                        HourFilmstripView(
                            selectedHour: selectedHour,
                            filledMinutesForHour: { hour in
                                snapshot.hourSummary(weekday: selectedWeekday, hour: hour)?.filledMinutes ?? 0
                            },
                            currentHour: selectedWeekday == now.weekday ? now.hour : nil
                        ) { hour in
                            setHour(hour)
                        }

                        Text("Saatler arası kaydır veya aşağıdan seç · Dakikaya dokun")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, PeeGridSpacing.m)
                            .padding(.top, PeeGridSpacing.xxs)
                    }
                    .padding(.vertical, PeeGridSpacing.s)
                }
            }
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .navigationTitle(PeeGridFormatting.weekdayFull(selectedWeekday))
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selectedWeekday)
        .sensoryFeedback(.selection, trigger: selectedHour)
        .sensoryFeedback(.selection, trigger: selectedMinute)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Şimdi") {
                    let current = PeeGridFormatting.currentLocalComponents(date: Date())
                    setWeekday(current.weekday)
                    setHour(current.hour)
                    highlightedTarget = (current.weekday, current.hour, current.minute)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
            }
        }
        .sheet(item: $selectedMinute) { selection in
            let index = selection.weekday * GridConstants.dailyCellCount + selection.hour * GridConstants.minutesPerHour + selection.minute
            let count = snapshot.weeklyIntensities[index]
            MinuteReadOnlySheet(
                snapshot: snapshot,
                weekday: selection.weekday,
                hour: selection.hour,
                minute: selection.minute,
                count: count
            )
        }
    }

    private var daySwitcherTray: some View {
        HStack(spacing: PeeGridSpacing.xs) {
            ForEach(0..<GridConstants.daysPerWeek, id: \.self) { weekday in
                let isSelected = weekday == selectedWeekday
                let hasEntries = (snapshot.hourSummary(weekday: weekday, hour: selectedHour)?.filledMinutes ?? 0) > 0

                Button {
                    setWeekday(weekday)
                } label: {
                    VStack(spacing: PeeGridSpacing.xxs) {
                        Text(PeeGridFormatting.weekdayShort(weekday))
                            .font(.caption.weight(isSelected ? .bold : .semibold))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Circle()
                            .fill(hasEntries ? PeeGridTheme.accent : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 40)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(PeeGridTheme.surface(for: colorScheme))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(PeeGridTheme.accent, lineWidth: 1.25)
                                )
                                .shadow(
                                    color: PeeGridTheme.cardShadow(for: colorScheme),
                                    radius: 4,
                                    x: 0,
                                    y: 2
                                )
                                .matchedGeometryEffect(id: "activeWeekday", in: dayNamespace)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.95))
                .accessibilityLabel(PeeGridFormatting.weekdayFull(weekday))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(PeeGridSpacing.xs)
        .background(
            RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                .strokeBorder(PeeGridTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
        )
    }

    private var hourStepperHeader: some View {
        let filled = snapshot.hourSummary(weekday: selectedWeekday, hour: selectedHour)?.filledMinutes ?? 0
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

    private func minuteGridCard(hour: Int, weekday: Int) -> some View {
        LazyVGrid(columns: minuteColumns, spacing: PeeGridSpacing.xs) {
            ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                let index = weekday * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
                let count = snapshot.weeklyIntensities[index]
                let tier = snapshot.intensityTier(for: count)
                let isHighlighted = highlightedTarget.map {
                    $0.weekday == weekday && $0.hour == hour && $0.minute == minute
                } ?? false

                Button {
                    if let onInspectWeeklyMinute {
                        onInspectWeeklyMinute(index)
                    } else {
                        selectedMinute = WeeklyMinuteSelection(weekday: weekday, hour: hour, minute: minute)
                    }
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
                                isHighlighted
                                    ? Color.primary
                                    : (differentiateWithoutColor && count > 0
                                        ? Color.primary.opacity(0.45)
                                        : Color.clear),
                                lineWidth: isHighlighted ? 1.5 : (differentiateWithoutColor && count > 0 ? 0.75 : 0)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(isHighlighted ? PeeGridTheme.accent : Color.clear, lineWidth: 1)
                            .padding(-1.5)
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.92))
                .accessibilityLabel(PeeGridFormatting.voiceOverMinute(weekday: weekday, hour: hour, minute: minute, count: count))
            }
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.sm)
    }

    private func accessibleView(now: (weekday: Int, hour: Int, minute: Int)) -> some View {
        VStack(spacing: 0) {
            daySwitcherTray
                .padding(.horizontal, PeeGridSpacing.m)
                .padding(.top, PeeGridSpacing.s)

            hourStepperHeader
                .padding(.horizontal, PeeGridSpacing.m)
                .padding(.vertical, PeeGridSpacing.xs)

            List {
                ForEach(0..<GridConstants.minutesPerHour, id: \.self) { minute in
                    let index = selectedWeekday * GridConstants.dailyCellCount + selectedHour * GridConstants.minutesPerHour + minute
                    let count = snapshot.weeklyIntensities[index]
                    Button {
                        if let onInspectWeeklyMinute {
                            onInspectWeeklyMinute(index)
                        } else {
                            selectedMinute = WeeklyMinuteSelection(weekday: selectedWeekday, hour: selectedHour, minute: minute)
                        }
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

    private func setWeekday(_ weekday: Int) {
        guard weekday != selectedWeekday else { return }
        if reduceMotion {
            selectedWeekday = weekday
        } else {
            withAnimation(PeeGridMotion.snappyState) {
                selectedWeekday = weekday
            }
        }
    }
}

// MARK: - Level 4: Minute Inspection Sheet

private struct MinuteReadOnlySheet: View {
    let snapshot: GridSnapshot
    let weekday: Int
    let hour: Int
    let minute: Int
    let count: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let tier = GridEngine.intensityTier(for: count)
        ScrollView {
            VStack(spacing: PeeGridSpacing.l) {
                ZStack {
                    RoundedRectangle(cornerRadius: PeeGridRadius.tray, style: .continuous)
                        .fill(PeeGridTheme.color(for: tier, scheme: colorScheme))
                        .frame(width: 68, height: 68)
                        .overlay(
                            RoundedRectangle(cornerRadius: PeeGridRadius.tray, style: .continuous)
                                .strokeBorder(PeeGridTheme.specularRimGradient(for: colorScheme), lineWidth: 1)
                        )
                        .shadow(
                            color: PeeGridTheme.cardShadow(for: colorScheme),
                            radius: 10,
                            x: 0,
                            y: 4
                        )

                    Text("\(count)")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .foregroundStyle(PeeGridTheme.cellTextColor(for: tier, scheme: colorScheme))
                }
                .padding(.top, PeeGridSpacing.s)

                VStack(spacing: PeeGridSpacing.s) {
                    Text("\(PeeGridFormatting.weekdayFull(weekday)) · \(PeeGridFormatting.time(hour: hour, minute: minute))")
                        .font(.headline.bold())
                        .monospacedDigit()
                        .multilineTextAlignment(.center)

                    Text(count == 0 ? "Bu hücre henüz boş." : "\(PeeGridFormatting.integer(count)) geçerli kayıt var.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.m)

                VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                    Text("Haftanın diğer günleri · \(PeeGridFormatting.time(hour: hour, minute: minute))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    HStack(spacing: PeeGridSpacing.xs) {
                        ForEach(0..<GridConstants.daysPerWeek, id: \.self) { day in
                            let index = day * GridConstants.dailyCellCount + hour * GridConstants.minutesPerHour + minute
                            let dayCount = snapshot.weeklyIntensities[index]
                            let dayTier = snapshot.intensityTier(for: dayCount)
                            let isCurrent = day == weekday

                            VStack(spacing: PeeGridSpacing.xs) {
                                Text(PeeGridFormatting.weekdayShort(day))
                                    .font(.caption.weight(isCurrent ? .bold : .medium))
                                    .foregroundStyle(isCurrent ? .primary : .secondary)

                                RoundedRectangle(cornerRadius: PeeGridRadius.cell, style: .continuous)
                                    .fill(PeeGridTheme.color(for: dayTier, scheme: colorScheme))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 32)
                                    .overlay(
                                        Text(dayCount > 0 ? "\(dayCount)" : "0")
                                            .font(.caption.weight(dayCount > 0 ? .bold : .regular))
                                            .monospacedDigit()
                                            .foregroundStyle(PeeGridTheme.cellTextColor(for: dayTier, scheme: colorScheme))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: PeeGridRadius.cell, style: .continuous)
                                            .strokeBorder(
                                                isCurrent
                                                    ? PeeGridTheme.accent
                                                    : (differentiateWithoutColor && dayCount > 0
                                                        ? Color.primary.opacity(0.45)
                                                        : PeeGridTheme.subtleBorder(for: colorScheme)),
                                                lineWidth: isCurrent ? 1.5 : 0.75
                                            )
                                    )
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(PeeGridFormatting.voiceOverMinute(weekday: day, hour: hour, minute: minute, count: dayCount))
                        }
                    }
                }
                .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.sm)

                Button {
                    dismiss()
                } label: {
                    Text("Kapat")
                        .font(.headline.bold())
                        .foregroundStyle(PeeGridTheme.inkOnAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                                .fill(PeeGridTheme.accent)
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.97))
            }
            .padding(PeeGridSpacing.l)
            .frame(maxWidth: .infinity)
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}
