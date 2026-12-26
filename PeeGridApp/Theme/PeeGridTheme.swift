import PeeGridCore
import SwiftUI
import UIKit

public enum PeeGridTheme {
    /// Primary brand accent (#FFD60A)
    public static let accent = Color(hex: 0xFFD60A)
    public static let accentPressed = Color(hex: 0xE6BF00)
    public static let inkOnAccent = Color(hex: 0x111111)

    /// Higher-contrast amber tint for selected tab labels/icons on light backgrounds
    public static func tabTint(for scheme: ColorScheme) -> Color {
        scheme == .dark ? accent : Color(hex: 0xA87F00)
    }

    /// Canvas & surfaces with restrained contrast
    public static func background(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0C0C0E) : Color(hex: 0xFAFAFC)
    }

    public static func surface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x17171A) : Color(hex: 0xFFFFFF)
    }

    public static func subtleBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    public static func track(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x2C2C2E) : Color(hex: 0xE5E5EA)
    }

    /// Exact intensity palette from docs/PeeGrid-v1.md
    /// Light: #E5E5EA, #FFF4B8, #FFE55C, #FFD60A, #FFB800, #D98B00
    /// Dark: dark grey empty cell, balanced yellow ramp for legibility
    public static func color(for tier: IntensityTier, scheme: ColorScheme) -> Color {
        switch (tier, scheme) {
        case (.empty, .light):
            return Color(hex: 0xE5E5EA)
        case (.empty, .dark):
            return Color(hex: 0x2C2C2E)
        case (.level1, .light):
            return Color(hex: 0xFFF4B8)
        case (.level1, .dark):
            return Color(hex: 0x5C4D14)
        case (.level2, .light):
            return Color(hex: 0xFFE55C)
        case (.level2, .dark):
            return Color(hex: 0x997D0F)
        case (.level3, _):
            return Color(hex: 0xFFD60A)
        case (.level4, _):
            return Color(hex: 0xFFB800)
        case (.level5, _):
            return Color(hex: 0xD98B00)
        @unknown default:
            return Color(hex: 0xE5E5EA)
        }
    }

    /// Hour summary color ramp (0...60 filled minutes)
    public static func hourColor(filledMinutes: Int, scheme: ColorScheme) -> Color {
        guard filledMinutes > 0 else {
            return color(for: .empty, scheme: scheme)
        }
        let tier: IntensityTier
        switch filledMinutes {
        case 1...5: tier = .level1
        case 6...15: tier = .level2
        case 16...30: tier = .level3
        case 31...50: tier = .level4
        default: tier = .level5
        }
        return color(for: tier, scheme: scheme)
    }

    /// Foreground color ensuring readable contrast on intensity cells
    public static func cellTextColor(for tier: IntensityTier, scheme: ColorScheme) -> Color {
        switch (tier, scheme) {
        case (.empty, .dark), (.level1, .dark), (.level2, .dark):
            return .white.opacity(0.92)
        case (.empty, .light):
            return .secondary
        default:
            return Color(hex: 0x111111)
        }
    }

    public static func hourCellTextColor(filledMinutes: Int, scheme: ColorScheme) -> Color {
        if filledMinutes == 0 {
            return scheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.28)
        }
        if scheme == .dark && filledMinutes <= 15 {
            return Color.white.opacity(0.92)
        }
        return Color(hex: 0x111111)
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

public enum PeeGridFormatting {
    public static let turkishLocale = Locale(identifier: "tr_TR")

    public static let weekdaysFull = [
        "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"
    ]

    public static let weekdaysShort = [
        "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"
    ]

    private static let integerFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = turkishLocale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private static let percentFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = turkishLocale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    public static func integer(_ value: Int) -> String {
        integerFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    public static func percent(_ value: Double) -> String {
        let formatted = percentFormatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        return "%\(formatted)"
    }

    public static func progressSummary(filled: Int, target: Int, percent: Double) -> String {
        "\(integer(filled)) / \(integer(target)) · \(self.percent(percent))"
    }

    public static func time(hour: Int, minute: Int) -> String {
        String(format: "%02d.%02d", hour, minute)
    }

    public static func weekdayFull(_ weekday: Int) -> String {
        guard weekdaysFull.indices.contains(weekday) else { return "" }
        return weekdaysFull[weekday]
    }

    public static func weekdayShort(_ weekday: Int) -> String {
        guard weekdaysShort.indices.contains(weekday) else { return "" }
        return weekdaysShort[weekday]
    }

    public static func dateLabel(year: Int, month: Int, day: Int) -> String {
        let months = [
            "", "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
            "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"
        ]
        guard months.indices.contains(month), month > 0 else {
            return String(format: "%02d.%02d.%04d", day, month, year)
        }
        return "\(day) \(months[month]) \(year)"
    }

    public static func utcOffsetLabel(_ offsetSeconds: Int) -> String {
        let sign = offsetSeconds >= 0 ? "+" : "-"
        let absSeconds = abs(offsetSeconds)
        let hours = absSeconds / 3600
        let minutes = (absSeconds % 3600) / 60
        return String(format: "UTC%@%02d:%02d", sign, hours, minutes)
    }

    public static func currentLocalWeekday(date: Date, timeZone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let gregorianWeekday = calendar.component(.weekday, from: date)
        return (gregorianWeekday + 5) % 7
    }

    public static func currentLocalComponents(date: Date, timeZone: TimeZone = .current) -> (weekday: Int, hour: Int, minute: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let weekday = ((comps.weekday ?? 2) + 5) % 7
        return (weekday, comps.hour ?? 0, comps.minute ?? 0)
    }

    public static func voiceOverMinute(weekday: Int, hour: Int, minute: Int, count: Int) -> String {
        let dayName = weekdayFull(weekday)
        let timeString = time(hour: hour, minute: minute)
        if count == 0 {
            return "\(dayName), \(timeString), boş"
        }
        return "\(dayName), \(timeString), \(integer(count)) kayıt"
    }

    public static func voiceOverHour(weekday: Int, hour: Int, filledMinutes: Int) -> String {
        let dayName = weekdayFull(weekday)
        let start = String(format: "%02d.00", hour)
        return "\(dayName), \(start), \(filledMinutes) dakika dolu"
    }

    public static func achievementTitle(_ code: AchievementCode) -> String {
        switch code {
        case .a01: return "Günün Tamamı"
        case .a02: return "Haftanın Tamamı"
        }
    }

    public static func achievementSubtitle(_ code: AchievementCode) -> String {
        switch code {
        case .a01: return "Around the Clock"
        case .a02: return "The Full Week"
        }
    }

    public static func achievementCelebrationBody(_ code: AchievementCode, isShared: Bool = false) -> String {
        switch (code, isShared) {
        case (.a01, false):
            return "Bir günün her dakikasında işemiş bulunuyorsun. Neyse ki aynı gün değil."
        case (.a01, true):
            return "Aranızda günün her dakikasında işeyen biri çıkmış."
        case (.a02, false):
            return "Tebrikler. Hiçbir şey kazanmadın."
        case (.a02, true):
            return "Tebrikler. Hiçbir şey kazanmadınız."
        }
    }

    public static func achievementCondition(_ code: AchievementCode) -> String {
        switch code {
        case .a01: return "Gün ayrımı olmadan 1.440 farklı saat ve dakika dolsun."
        case .a02: return "Haftanın 10.080 farklı gün ve dakika hücresi dolsun."
        }
    }
}

@MainActor
public enum HapticFeedback {
    public static func recordSuccess() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    public static func warning() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
    }

    public static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    public static func lightImpact() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }
}
