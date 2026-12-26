import PeeGridCore
import SwiftUI

extension AchievementCode: @retroactive Identifiable {
    public var id: String { rawValue }
}

struct CelebrationSheet: View {
    let code: AchievementCode
    let isShared: Bool
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .fill(PeeGridTheme.accent.opacity(0.18))
                        .frame(width: 96, height: 96)

                    Image(systemName: code == .a01 ? "clock.badge.checkmark.fill" : "calendar.badge.checkmark")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(PeeGridTheme.accent)
                }
                .padding(.top, 28)

                VStack(spacing: 10) {
                    Text(PeeGridFormatting.achievementTitle(code))
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)

                    Text(PeeGridFormatting.achievementSubtitle(code))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)

                    Text(PeeGridFormatting.achievementCelebrationBody(code, isShared: isShared))
                        .font(.body)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onDismiss) {
                Text("Tamam")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(PeeGridTheme.accent)
                    )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(PeeGridTheme.background(for: colorScheme))
        }
        .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}
