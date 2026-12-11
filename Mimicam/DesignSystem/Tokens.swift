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
        static let faint = Color(hex: 0xA1A1AA)       // inactive tab icons (Tab bar 51:286)
        static let barFill = Color(hex: 0xFFFFFF, opacity: 0.94) // tab bar background over a blur
        static let inkFaded = Color(hex: 0x0E0E10, opacity: 0.28) // middle "mi" of the wordmark
        static let paperMuted = Color(hex: 0xFFFFFF, opacity: 0.6) // subtitle on the Hero card
        static let nightScrim = Color(hex: 0x141416, opacity: 0.96) // bottom of the Hero card scrim
        static let paperFaded = Color(hex: 0xFFFFFF, opacity: 0.38) // middle "mi" of the wordmark on Welcome
        static let signalGlow = Color(hex: 0xFF5A1F, opacity: 0.28) // Welcome glow center
        static let scrim = Color(hex: 0x000000, opacity: 0.42)      // pills over photos: "Push in", "Shot 3 · 3.0s"
        static let scrimSoft = Color(hex: 0x000000, opacity: 0.38)  // play button over the reference
        static let scrimDeep = Color(hex: 0x000000, opacity: 0.7)   // bottom of the Trending shot card scrim
        static let paperSoft = Color(hex: 0xFFFFFF, opacity: 0.7)   // "12.4k" on a Trending shot card
        static let hint = Color(hex: 0x6B6B73)                      // "Tap what you own…" in the My gear sheet
    }

    /// Drop shadows, read from the Figma effect on each layer.
    enum Shadow {
        /// Selected segment: y 1, blur 4, black 8%.
        static let segment = (color: Color.black.opacity(0.08), radius: CGFloat(2), y: CGFloat(1))
        /// Center + in the tab bar: y 6, blur 16, Signal 35%.
        static let shoot = (color: Color(hex: 0xFF5A1F, opacity: 0.35), radius: CGFloat(8), y: CGFloat(6))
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
        static let rowTitle = Font.custom("Inter-Medium", size: 15, relativeTo: .subheadline)   // Checklist row title
        static let detail = Font.custom("Inter-Regular", size: 13, relativeTo: .footnote)       // Checklist row detail
        static let chip = Font.custom("Inter-Medium", size: 13, relativeTo: .subheadline)       // Chip label
        static let segment = Font.custom("Inter-SemiBold", size: 14, relativeTo: .subheadline)  // selected segment
        static let segmentOff = Font.custom("Inter-Medium", size: 14, relativeTo: .subheadline) // unselected segment
        static let tile = Font.custom("Inter-Medium", size: 12, relativeTo: .caption)           // Gear tile label
        static let marker = Font.custom("Inter-Bold", size: 12, relativeTo: .caption)           // Checklist row number
        static let cardTitle = Font.custom("Inter-SemiBold", size: 15, relativeTo: .subheadline) // "Candle unboxing" on Home and in the sheet
        static let subtitle = Font.custom("Inter-Regular", size: 14, relativeTo: .subheadline)  // "Turn any video into a shot plan"
        static let action = Font.custom("Inter-SemiBold", size: 14, relativeTo: .subheadline)   // "Paste"
        static let micro = Font.custom("Inter-Medium", size: 11, relativeTo: .caption2)         // "From clipboard"
        static let wordmarkLarge = Font.custom("Sora-ExtraBold", size: 46, relativeTo: .largeTitle) // "mimicam" on Welcome
        static let onboardingTitle = Font.custom("Sora-Bold", size: 28, relativeTo: .title)     // "Find a shot you love"
        static let tagline = Font.custom("Inter-Regular", size: 17, relativeTo: .body)          // "See it. Mimic it."
        static let projectTitle = Font.custom("Inter-SemiBold", size: 16, relativeTo: .body)   // "Candle unboxing" in My shots
        static let meta = Font.custom("Inter-SemiBold", size: 12, relativeTo: .caption)        // "Shot 3 · 3.0s" on the reference
        static let score = Font.custom("Inter-Bold", size: 14, relativeTo: .subheadline)       // take score "86"
        static let searchField = Font.custom("Inter-Medium", size: 16, relativeTo: .body)      // search field text
        static let name = Font.custom("Inter-SemiBold", size: 18, relativeTo: .headline)       // "Alex Rivera" on Profile
        static let rowLabel = Font.custom("Inter-Medium", size: 16, relativeTo: .body)         // "Notifications" on Profile
    }

    /// Letter spacing in points, used with `.tracking(_:)`.
    enum Tracking {
        static let wordmark: CGFloat = -1.2   // -4% of 30
        static let wordmarkLarge: CGFloat = -1.84 // -4% of 46
        static let sora: CGFloat = -0.03      // multiply by font size: Sora titles are -3%
        static let section: CGFloat = -0.2    // "Continue"
        static let caption: CGFloat = 0.66    // "YOUR GEAR", +6% of 11
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let xsPlus: CGFloat = 6    // tile badge inset
        static let s: CGFloat = 8
        static let sPlus: CGFloat = 10    // sheet top padding
        static let sm: CGFloat = 12       // checklist row vertical padding
        static let row: CGFloat = 14      // checklist row gap, chip side padding
        static let badgeX: CGFloat = 9    // project badge side padding
        static let badgeY: CGFloat = 5    // project badge top / bottom padding
        static let cardGap: CGFloat = 15  // gap between the two recent projects
        static let home: CGFloat = 18     // gap between Home sections
        static let card: CGFloat = 20     // text inset inside the Hero card
        /// Sheet bottom padding from the screen edge, home indicator included.
        static let sheetBottom: CGFloat = 42
        /// Onboarding: Skip to visual, visual to dots, dots to title.
        static let onboardingGap: CGFloat = 32
        static let onboardingTitleGap: CGFloat = 20
        static let onboardingBodyGap: CGFloat = 7
        /// Welcome: app icon top below the safe area (262 - 54), icon to wordmark, wordmark to tagline.
        static let welcomeTop: CGFloat = 208
        static let welcomeIconGap: CGFloat = 30
        static let taglineInset: CGFloat = 7
        /// My shots: shot grid column gap (rows use `row`).
        static let gridGap: CGFloat = 13
        /// Score pill top / bottom padding on Shot detail.
        static let scoreY: CGFloat = 7
        /// Search field top / bottom padding.
        static let fieldY: CGFloat = 11
        /// Profile: gap between sections.
        static let profile: CGFloat = 20
        static let m: CGFloat = 16
        /// Screen side margin in every v4 frame (393 pt wide, content 345 pt).
        static let screen: CGFloat = 24
        static let l: CGFloat = 32
    }

    /// Shots not filmed yet in a project's filmstrip.
    enum Opacity {
        static let unfilmed: Double = 0.38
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
        static let appIcon: CGFloat = 28.75 // 128 pt app icon on Welcome
        static let progress: CGFloat = 2   // project progress bar
        static let badge: CGFloat = 11     // "3/5" / "Edit ready" badge
        static let suggestion: CGFloat = 14 // Clipboard suggestion, upload icon box
        static let row: CGFloat = 18       // Upload a video row
        static let pill: CGFloat = 14      // move pill on a shot tile, meta pill on the reference
        static let reference: CGFloat = 26 // reference video on Shot detail
    }

    enum Size {
        /// Buttons are 345 x 54, fully rounded.
        static let buttonHeight: CGFloat = 54
        static let iconButton: CGFloat = 34   // sheet close button
        static let navButton: CGFloat = 40    // back / more / share in the nav bar
        static let navBarHeight: CGFloat = 48
        static let tabBarHeight: CGFloat = 83
        /// Tab bar above the home indicator: 83 - 34.
        static let tabBarContent: CGFloat = 49
        /// Center + in the tab bar: 56 circle whose top sits 6 pt above the bar.
        static let shootButton: CGFloat = 56
        static let shootRise: CGFloat = 6
        static let activeDot: CGFloat = 4
        static let activeDotGap: CGFloat = 5  // icon bottom to dot top
        static let tabIconTop: CGFloat = 12   // bar top to tab icon top
        static let icon: CGFloat = 24
        static let iconSmall: CGFloat = 16    // inside the 34 pt icon button
        static let iconNav: CGFloat = 20      // inside the 40 pt nav button
        static let iconTile: CGFloat = 28     // gear tile icon
        static let marker: CGFloat = 26       // checklist row number and check
        static let chipHeight: CGFloat = 34
        static let segmentHeight: CGFloat = 36
        static let tileWidth: CGFloat = 108
        static let tileHeight: CGFloat = 92
        static let tileBadge: CGFloat = 20
        static let tileBadgeIcon: CGFloat = 13
        static let tileBorder: CGFloat = 2
        static let grabber = CGSize(width: 36, height: 5)
        static let hairline: CGFloat = 1
        static let fieldBorder: CGFloat = 1.5      // Link field with a link in it
        static let heroHeight: CGFloat = 236
        static let heroCTA: CGFloat = 56
        static let heroCTAIcon: CGFloat = 27
        /// 3D scene illustration on the Hero card: size and offset from the card's top-left.
        static let heroScene = CGRect(x: 123.92, y: -74, width: 239.085, height: 249.48)
        static let recentThumbHeight: CGFloat = 168
        static let progressHeight: CGFloat = 3
        static let iconLink: CGFloat = 20          // link and chevron icons
        static let iconUpload: CGFloat = 22
        static let iconClear: CGFloat = 14
        static let iconCheckSmall: CGFloat = 12
        static let clearButton: CGFloat = 30
        static let uploadIcon: CGFloat = 48
        static let detectedThumb = CGSize(width: 48, height: 64)
        static let onboardingVisualHeight: CGFloat = 404
        static let welcomeIcon: CGFloat = 128
        static let dot: CGFloat = 6
        static let dotActive: CGFloat = 20
        /// Welcome glow: an ellipse 280.7 x 1065 centered at 61% of the screen height.
        static let welcomeGlow = CGSize(width: 280.7, height: 1065)
        static let welcomeGlowCenterY: CGFloat = 0.6
        static let filmstripHeight: CGFloat = 80  // project row on My shots
        static let shotTileHeight: CGFloat = 196  // shot grid tile
        static let referenceHeight: CGFloat = 300 // Shot detail
        static let iconField: CGFloat = 18        // search icon inside the search field
        static let trendingCard = CGSize(width: 150, height: 236) // Discover carousel
        static let iconShoot: CGFloat = 17        // video icon in the Signal circle on a Trending card
        static let videoThumb = CGSize(width: 52, height: 70)     // Mimic a video row
        static let rowAction: CGFloat = 36        // ink + button on a Mimic a video row
        static let videoHeight: CGFloat = 360     // Video detail
        static let avatar: CGFloat = 64           // Profile
        static let profileTileHeight: CGFloat = 80 // My gear tile on Profile
        static let rowIcon: CGFloat = 40          // icon box on a Profile row
        static let gearIcon: CGFloat = 26         // gear icon in a gear tile
        static let gearSheetHeight: CGFloat = 514 // My gear sheet, home indicator included
        static let profileSheetHeight: CGFloat = 440 // Edit profile sheet (DESIGN-GAP, not in Figma)
        // Plan (53:302, 53:722) and Gear check (53:120)
        static let planCardHeight: CGFloat = 220  // 3D plan card, 345 x 220
        static let planReference = CGSize(width: 52, height: 92) // reference frame in the card's bottom-right corner
        static let shotSwitcherHeight: CGFloat = 52 // shot switcher thumbnails, 62 x 52
        static let playButton: CGFloat = 52       // play / pause on the Move tab
        static let scrubberKnob: CGFloat = 18     // scrubber knob on the Move tab
        static let removeSheetHeight: CGFloat = 200 // Keep / Remove sheet
        static let gearCheckSheetHeight: CGFloat = 647 // Gear check sheet, home indicator included
    }
}
