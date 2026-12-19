import SwiftUI

/// Monochrome high-contrast button style with four rounded corners:
/// - Light Mode: pure black background (#000000), pure white foreground (#FFFFFF)
/// - Dark Mode: pure white background (#FFFFFF), pure black foreground (#000000)
/// - Displays an additional tick symbol (`✓ `) before the button title whenever clicked or active.
struct PlovrenButtonStyle: ButtonStyle {
    var isActive: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let background = colorScheme == .dark ? Color.white : Color.black
        let foreground = colorScheme == .dark ? Color.black : Color.white
        let showTick = isActive || configuration.isPressed

        HStack(spacing: 5) {
            if showTick {
                Text("✓")
                    .font(.system(size: 13, weight: .bold))
            }
            configuration.label
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(foreground)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minWidth: 44, minHeight: 32)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(background)
                .opacity(configuration.isPressed ? 0.82 : (isEnabled ? 1.0 : 0.45))
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
