// Design tokens. Owner: P1. Feature code uses only these values: no hex colors,
// raw font names or magic spacing numbers outside DesignSystem/.
//
// Source: Figma file 579, page "v4 · Hi-fi prototype" (node 50:2). Checked in P1-00
// against Home (52:35), Plan · Scene (53:302) and Take review (54:518), including the
// sheets inside them. Where the older "Design system" page (51:2) disagrees, v4 wins.
// Each value notes the Figma layer it was read from.

import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum DS {
    enum Palette {
        static let ink = Color(hex: 0x0E0E10)         // text, primary buttons
        static let graphite = Color(hex: 0x3F3F46)    // secondary text: "Later", metric labels
        static let mute = Color(hex: 0x8A8A93)        // captions, placeholders
        static let line = Color(hex: 0xECECEF)        // dividers, borders, progress track on Home
        static let mist = Color(hex: 0xF4F4F6)        // fields, icon buttons, secondary buttons, segmented control
        static let paper = Color(hex: 0xFFFFFF)       // screen background
        static let signal = Color(hex: 0xFF5A1F)      // accent, REC, glow, CTA · New, numbered markers
        static let signalSoft = Color(hex: 0xFFEFE7)  // Clipboard suggestion background
        static let night = Color(hex: 0x141416)       // Hero card on Home, 3D plan card
        static let track = Color(hex: 0xE4E4E7)       // score bar track on Take review
        static let grabber = Color(hex: 0xD4D4D8)     // sheet grabber
    }

    enum Typography {
        // Brand fonts are Sora (display) and Inter (text). P1-02 adds the font
        // files and lists them under UIAppFonts in Config/Info.plist. Until then
        // SwiftUI falls back to the system font.
        static let wordmark = Font.custom("Sora-ExtraBold", size: 30, relativeTo: .largeTitle)  // "mimicam" on Home
        static let display = Font.custom("Sora-Bold", size: 34, relativeTo: .largeTitle)        // Display · 34 Bold (Design system page)
        static let hero = Font.custom("Sora-Bold", size: 24, relativeTo: .title)                // "Mimic a shot" hero, "This shoot" sheet
        static let title = Font.custom("Sora-Bold", size: 22, relativeTo: .title2)              // sheet headers: "Mimic a shot", "Share"
        static let section = Font.custom("Inter-SemiBold", size: 20, relativeTo: .title3)       // "Continue", "Person 2"
        static let navTitle = Font.custom("Inter-SemiBold", size: 17, relativeTo: .headline)    // "Shot 3", "Take 2"
        static let button = Font.custom("Inter-SemiBold", size: 16, relativeTo: .body)          // Button label
        static let body = Font.custom("Inter-Regular", size: 16, relativeTo: .body)             // Body · 16 Regular
        static let label = Font.custom("Inter-Medium", size: 13, relativeTo: .subheadline)      // Label · 13 Medium
        static let caption = Font.custom("Inter-SemiBold", size: 11, relativeTo: .caption2)     // CAPTION · 11 SEMI BOLD, uppercase
    }

    /// Letter spacing in points, used with `.tracking(_:)`.
    enum Tracking {
        static let wordmark: CGFloat = -1.2   // -4% of 30
        static let sora: CGFloat = -0.03      // multiply by font size: Sora titles are -3%
        static let section: CGFloat = -0.2    // "Continue"
        static let caption: CGFloat = 0.66    // "YOUR GEAR", +6% of 11
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        /// Screen side margin in every v4 frame (393 pt wide, content 345 pt).
        static let screen: CGFloat = 24
        static let l: CGFloat = 32
    }

    enum Radius {
        static let thumb: CGFloat = 10     // shot switcher thumbnails, camera view
        static let segment: CGFloat = 12   // selected segment, sheet row icons
        static let chip: CGFloat = 17      // 34 pt icon button (sheet close)
        static let field: CGFloat = 16     // Link field, segmented control track
        static let card: CGFloat = 20      // recent project thumbs, gear tiles
        static let panel: CGFloat = 24     // 3D plan card, score card
        static let hero: CGFloat = 28      // Hero card on Home
        static let sheet: CGFloat = 34     // bottom sheet top corners
    }

    enum Size {
        /// Buttons are 345 x 54, fully rounded.
        static let buttonHeight: CGFloat = 54
        static let iconButton: CGFloat = 34   // sheet close button
        static let navButton: CGFloat = 40    // back / more / share in the nav bar
        static let navBarHeight: CGFloat = 48
        static let tabBarHeight: CGFloat = 83
        static let icon: CGFloat = 24
    }
}
