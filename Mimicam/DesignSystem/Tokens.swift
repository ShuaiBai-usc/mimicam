// Design tokens. Owner: P1. Feature code uses only these values: no hex colors,
// raw font names or magic spacing numbers outside DesignSystem/.
//
// Source: Figma file 579, page "Design system", section "Design system · v4" (node 51:2).
// That page predates the mimicam rebrand. P1-00 checks every value below
// against the v4 frames (page "v4 · Hi-fi prototype") and the brand page
// ("mimicam · Brand trial", node 137:2) and updates this file. Until then
// treat colors marked VERIFY as provisional.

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
        static let graphite = Color(hex: 0x3F3F46)    // secondary text
        static let mute = Color(hex: 0x8A8A93)        // captions, placeholders
        static let line = Color(hex: 0xECECEF)        // dividers, borders
        static let mist = Color(hex: 0xF4F4F6)        // grouped backgrounds, fields
        static let paper = Color(hex: 0xFFFFFF)       // screen background
        static let signal = Color(hex: 0xFF5A1F)      // VERIFY against sunset palette: accent, REC, glow
        static let signalSoft = Color(hex: 0xFFEFE7)  // VERIFY: accent tint backgrounds
    }

    enum Typography {
        // Brand fonts are Sora (display) and Inter (text). P1-02 adds the font
        // files and lists them under UIAppFonts in Config/Info.plist. Until then
        // SwiftUI falls back to the system font.
        static let display = Font.custom("Sora-Bold", size: 34, relativeTo: .largeTitle)     // Display · 34 Bold
        static let title = Font.custom("Sora-SemiBold", size: 22, relativeTo: .title2)       // Title · 22 Semi Bold
        static let body = Font.custom("Inter-Regular", size: 16, relativeTo: .body)          // Body · 16 Regular
        static let label = Font.custom("Inter-Medium", size: 13, relativeTo: .subheadline)   // Label · 13 Medium
        static let caption = Font.custom("Inter-SemiBold", size: 11, relativeTo: .caption2)  // CAPTION · 11 SEMI BOLD, uppercase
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
        static let chip: CGFloat = 17      // VERIFY
        static let field: CGFloat = 14     // VERIFY
        static let card: CGFloat = 20      // VERIFY
        static let sheet: CGFloat = 28     // VERIFY
    }

    enum Size {
        /// Buttons on the Design system page are 345 x 54.
        static let buttonHeight: CGFloat = 54
        static let iconButton: CGFloat = 34
        static let tabBarHeight: CGFloat = 83
        static let icon: CGFloat = 24
    }
}
