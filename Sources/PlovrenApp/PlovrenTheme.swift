import AppKit
import SwiftUI

/// Single source of truth for Plovren's pure-monochrome palette.
///
/// - Light Mode: pure white (#FFFFFF) window/card backgrounds with pure black (#000000) text.
/// - Dark Mode: pure black (#000000) window/card backgrounds with pure white (#FFFFFF) text.
///
/// Colours are defined as explicit sRGB components (never semantic system colours, tints, or
/// opacity blends), so no grey can appear and the contrast ratio is always 21:1.
enum PlovrenTheme {
    /// Explicit sRGB components, exposed so the palette can be regression-tested.
    struct Components: Equatable {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double

        static let pureBlack = Components(red: 0, green: 0, blue: 0, alpha: 1)
        static let pureWhite = Components(red: 1, green: 1, blue: 1, alpha: 1)

        var color: Color {
            Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
        }

        var nsColor: NSColor {
            NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }
    }

    static func backgroundComponents(isDark: Bool) -> Components {
        isDark ? .pureBlack : .pureWhite
    }

    static func foregroundComponents(isDark: Bool) -> Components {
        isDark ? .pureWhite : .pureBlack
    }

    static func background(isDark: Bool) -> Color {
        backgroundComponents(isDark: isDark).color
    }

    static func foreground(isDark: Bool) -> Color {
        foregroundComponents(isDark: isDark).color
    }

    /// Window background that follows the window's effective appearance.
    static var dynamicWindowBackground: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return backgroundComponents(isDark: isDark).nsColor
        }
    }

    /// Removes the grey system title bar: the title bar becomes transparent over the pure window
    /// background and the (system-coloured) title text is hidden. The window keeps its title for the
    /// Window menu, Mission Control, and assistive technologies.
    @MainActor
    static func applyMonochromeChrome(to window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = dynamicWindowBackground
    }
}
