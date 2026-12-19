import SwiftUI

/// Monochrome high-contrast button style with four rounded corners:
/// - Light Mode: pure black fill (#000000), pure white title (#FFFFFF)
/// - Dark Mode: pure white fill (#FFFFFF), pure black title (#000000)
/// - Displays an additional tick prefix (`✓ `) before the button title whenever clicked or active.
///
/// No opacity is ever applied (opacity over a monochrome background renders as grey):
/// - Pressed: the fill and title colours swap, with a solid outline.
/// - Disabled: outlined with a dashed border, so the state is not conveyed by colour alone.
struct PlovrenButtonStyle: ButtonStyle {
    var isActive: Bool = false

    /// Prefix shown before the title whenever the button is clicked or active.
    static let tickPrefix = "✓ "
    static let cornerRadius: CGFloat = 10

    static func showsTick(isActive: Bool, isPressed: Bool) -> Bool {
        isActive || isPressed
    }

    /// `true` when the button is drawn as a solid fill (enabled and not pressed).
    static func isSolidFill(isEnabled: Bool, isPressed: Bool) -> Bool {
        isEnabled && !isPressed
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark
        let ink = PlovrenTheme.foreground(isDark: isDark)
        let paper = PlovrenTheme.background(isDark: isDark)
        let solid = Self.isSolidFill(isEnabled: isEnabled, isPressed: configuration.isPressed)
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)

        HStack(spacing: 0) {
            if Self.showsTick(isActive: isActive, isPressed: configuration.isPressed) {
                // The selected state is exposed through the accessibility trait below instead.
                Text(Self.tickPrefix)
                    .accessibilityHidden(true)
            }
            configuration.label
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(solid ? paper : ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minWidth: 44, minHeight: 32)
        .background(shape.fill(solid ? ink : paper))
        .overlay(
            shape.strokeBorder(
                ink,
                style: StrokeStyle(lineWidth: 1.5, dash: isEnabled ? [] : [4, 3])
            )
        )
        .contentShape(shape)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
