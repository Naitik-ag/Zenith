import IslandCore
import SwiftUI

/// Native design tokens from PLAN.md §5. Everything in the island's content reads from here.
public enum IslandTokens {
    public enum Color {
        public static let base = SwiftUI.Color.black
        public static let primary = SwiftUI.Color.white
        public static let secondary = SwiftUI.Color.white.opacity(0.6)
        public static let tertiary = SwiftUI.Color.white.opacity(0.16)
        /// Dimmed text that still meets 4.5:1 on black (white 50%).
        public static let tertiaryText = SwiftUI.Color.white.opacity(0.5)
        public static let separator = SwiftUI.Color.white.opacity(0.12)
        /// Card fill on black; solid, so Reduce Transparency needs no special case in M1.
        public static let card = SwiftUI.Color(white: 0.11)
        /// The user's accent (Settings › Appearance), or the macOS accent colour.
        @MainActor public static var accent: SwiftUI.Color {
            ZenithPreferences.shared.accentTint.map { SwiftUI.Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue) } ?? .accentColor
        }
    }

    public enum Font {
        public static let compact = SwiftUI.Font.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()
        /// The live value on the primary card (countdowns, percentages): SF Pro Rounded, tabular.
        public static let hero = SwiftUI.Font.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit()
        public static let peek = SwiftUI.Font.system(size: 15, weight: .semibold)
        /// The idle panel's large date (light, tight tracking per §5.4).
        public static let dayNumber = SwiftUI.Font.system(size: 46, weight: .light)
        /// Month grid day numbers.
        public static let grid = SwiftUI.Font.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit()
        /// Titles in peeks and the minimal panel (the 17pt title is too loud at panel heights ≤ 140pt).
        public static let peekTitle = SwiftUI.Font.system(size: 14, weight: .semibold)
        public static let title = SwiftUI.Font.system(size: 17, weight: .semibold)
        public static let body = SwiftUI.Font.system(size: 13)
        public static let caption = SwiftUI.Font.system(size: 11, weight: .medium)
        /// File names under tray tiles.
        public static let tileLabel = SwiftUI.Font.system(size: 11, weight: .medium)
    }

    public enum Space {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
    }

    /// SF Symbol sizes.
    public enum Glyph {
        public static let small = SwiftUI.Font.system(size: 12, weight: .semibold)
        public static let hud = SwiftUI.Font.system(size: 13, weight: .semibold)
        public static let peek = SwiftUI.Font.system(size: 14, weight: .semibold)
        public static let card = SwiftUI.Font.system(size: 20, weight: .semibold)
        public static let transportSkip = SwiftUI.Font.system(size: 14, weight: .semibold)
        public static let transportPlay = SwiftUI.Font.system(size: 20, weight: .semibold)
        /// Calendar and tray marks among the page dots.
        public static let dot = SwiftUI.Font.system(size: 9, weight: .bold)
    }

    /// Scrubber fill: light grey chrome (the artwork carries the colour).
    public static let scrubFill = ActivityTint(red: 0.86, green: 0.86, blue: 0.88)

    /// Corner radii for panel content.
    public enum Radius {
        public static let tile: CGFloat = 10
        public static let zone: CGFloat = 14
    }

    /// A page dot's diameter.
    public static let dotSize: CGFloat = 5

    /// Minimum hit target in the panel (§10).
    public static let hitTarget: CGFloat = 28
}
