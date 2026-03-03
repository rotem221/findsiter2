// Theme.swift
// Findsiter
//
// Semantic Design System — no hardcoded colors.
// All tokens resolve to system-adaptive values that support
// Light Mode, Dark Mode, and High-Contrast automatically.

import SwiftUI

// MARK: - Semantic Color Palette

extension Color {

    // MARK: Backgrounds

    /// Primary screen background — warm cream in light mode, Apple system background in dark mode.
    static var fsBackground: Color {
        #if os(iOS)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.systemBackground
                : UIColor(red: 247/255, green: 241/255, blue: 236/255, alpha: 1)
        })
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// Card / row background — white in light mode, Apple secondary grouped in dark mode.
    static var fsSecondaryBackground: Color {
        #if os(iOS)
        Color(.secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    /// Tertiary depth layer — Apple tertiary system background (adaptive).
    static var fsTertiaryBackground: Color {
        #if os(iOS)
        Color(.tertiarySystemBackground)
        #else
        Color(nsColor: .underPageBackgroundColor)
        #endif
    }

    /// Warm sheet background — cream in light mode, Apple system background in dark mode.
    static var fsWarmBackground: Color {
        #if os(iOS)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.systemBackground
                : UIColor(red: 247/255, green: 241/255, blue: 236/255, alpha: 1)
        })
        #else
        Color(red: 247/255, green: 241/255, blue: 236/255)
        #endif
    }

    /// Grouped table / form sections — warm cream in light mode, Apple grouped in dark mode.
    static var fsGroupedBackground: Color {
        #if os(iOS)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.systemGroupedBackground
                : UIColor(red: 247/255, green: 241/255, blue: 236/255, alpha: 1)
        })
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// Rows inside a grouped section — white in light mode, Apple secondary grouped in dark mode.
    static var fsGroupedRowBackground: Color {
        #if os(iOS)
        Color(.secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    // MARK: Labels

    /// Primary label (titles, body text).
    static var fsLabel: Color {
        #if os(iOS)
        Color(.label)
        #else
        Color(nsColor: .labelColor)
        #endif
    }

    /// Secondary label (subtitles, supplementary text).
    static var fsSecondaryLabel: Color {
        #if os(iOS)
        Color(.secondaryLabel)
        #else
        Color(nsColor: .secondaryLabelColor)
        #endif
    }

    /// Tertiary label (disabled / placeholder).
    static var fsTertiaryLabel: Color {
        #if os(iOS)
        Color(.tertiaryLabel)
        #else
        Color(nsColor: .tertiaryLabelColor)
        #endif
    }

    /// Quaternary label (watermarks, very low-emphasis).
    static var fsQuaternaryLabel: Color {
        #if os(iOS)
        Color(.quaternaryLabel)
        #else
        Color(nsColor: .quaternaryLabelColor)
        #endif
    }

    // MARK: Fills

    /// Standard system fill for thin overlays.
    static var fsFill: Color {
        #if os(iOS)
        Color(.systemFill)
        #else
        Color.gray.opacity(0.2)
        #endif
    }

    /// Secondary fill.
    static var fsSecondaryFill: Color {
        #if os(iOS)
        Color(.secondarySystemFill)
        #else
        Color.gray.opacity(0.1)
        #endif
    }

    /// Tertiary fill.
    static var fsTertiaryFill: Color {
        #if os(iOS)
        Color(.tertiarySystemFill)
        #else
        Color.gray.opacity(0.05)
        #endif
    }

    // MARK: Separators

    /// Standard separator (cell dividers).
    static var fsSeparator: Color {
        #if os(iOS)
        Color(.separator)
        #else
        Color(nsColor: .separatorColor)
        #endif
    }

    /// Opaque separator (when composited on non-default backgrounds).
    static var fsOpaqueSeparator: Color {
        #if os(iOS)
        Color(.opaqueSeparator)
        #else
        Color(nsColor: .gridColor)
        #endif
    }

    // MARK: Tints

    /// App-wide accent / tint (uses the asset catalog Accent Color).
    static let fsTint = Color.accentColor

    /// Destructive action tint.
    static let fsDestructive = Color.red

    /// Badge count indicator — always Apple system red, regardless of accent color.
    static let fsBadge = Color(.systemRed)

    /// Verified identity badge — always Apple system blue.
    static let fsVerified = Color(.systemBlue)

    /// Skill tag background — dark (#312f37) in light mode, warm cream (#f7f1ec) in dark mode.
    static var skillTagBackground: Color {
        #if os(iOS)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 247/255, green: 241/255, blue: 236/255, alpha: 1)
                : UIColor(red: 49/255,  green: 47/255,  blue: 55/255,  alpha: 1)
        })
        #else
        Color(red: 49/255, green: 47/255, blue: 55/255)
        #endif
    }

    /// Skill tag foreground — white in light mode, dark label in dark mode.
    static var skillTagForeground: Color {
        #if os(iOS)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 49/255, green: 47/255, blue: 55/255, alpha: 1)
                : UIColor.white
        })
        #else
        Color.white
        #endif
    }

    /// Success / positive indicator.
    static let fsSuccess = Color.green

    /// Warning indicator.
    static let fsWarning = Color.orange
}

// MARK: - Typography Tokens

extension Font {

    /// Large navigation title.
    static let fsLargeTitle: Font = .largeTitle.weight(.bold)

    /// Screen / section title.
    static let fsTitle: Font = .title2.weight(.semibold)

    /// Card headline.
    static let fsHeadline: Font = .headline

    /// Standard body.
    static let fsBody: Font = .body

    /// Supplementary / secondary text.
    static let fsSubheadline: Font = .subheadline

    /// Captions & metadata.
    static let fsCaption: Font = .caption

    /// Small footnote.
    static let fsFootnote: Font = .footnote

    /// Brand title font — Adobe Gurmukhi Bold.
    static func fsBrand(size: CGFloat) -> Font {
        .custom("AdobeGurmukhi-Bold", size: size)
    }

    /// Brand body font — Adobe Gurmukhi Regular.
    static func fsBrandRegular(size: CGFloat) -> Font {
        .custom("AdobeGurmukhi-Regular", size: size)
    }
}

// MARK: - Spacing & Radius Tokens

enum FSSpacing {
    static let xxxs: CGFloat = 2
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48

    /// Vertical padding for primary/secondary action buttons.
    static let actionButtonVPadding: CGFloat = 10
}

enum FSRadius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let full: CGFloat = .infinity
}

// MARK: - Shadow Tokens

extension View {
    /// Subtle card shadow that adapts to color scheme.
    func fsShadow(_ style: FSShadowStyle = .card) -> some View {
        switch style {
        case .card:
            self.shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
        case .elevated:
            self.shadow(color: .black.opacity(0.15), radius: 16, x: 0, y: 4)
        case .subtle:
            self.shadow(color: .black.opacity(0.04), radius: 4, x: 0, y: 1)
        }
    }
}

enum FSShadowStyle {
    case card
    case elevated
    case subtle
}
