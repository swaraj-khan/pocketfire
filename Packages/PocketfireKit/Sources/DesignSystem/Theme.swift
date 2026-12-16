import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Pocketfire's color palette. Warm neutrals with an ember accent.
public enum Palette {
    /// Brand accent. Use for icons, tints and large shapes (3:1 on both backgrounds).
    public static let ember = Color(hex: 0xF2683C)
    /// Darker ember for filled surfaces carrying white text (4.5:1+).
    public static let emberDeep = Color(hex: 0xC2451E)
    public static let amber = Color(hex: 0xF5B25C)

    public static let background = Color.dynamic(light: 0xFAF7F2, dark: 0x141210)
    public static let surface = Color.dynamic(light: 0xFFFFFF, dark: 0x1E1B18)
    public static let surfaceRaised = Color.dynamic(light: 0xF1ECE4, dark: 0x2A2622)
    public static let separator = Color.dynamic(light: 0xE4DDD2, dark: 0x3A342E)

    public static let textPrimary = Color.dynamic(light: 0x1C1917, dark: 0xF5F1EA)
    public static let textSecondary = Color.dynamic(light: 0x6B635A, dark: 0xA59C91)

    public static let success = Color.dynamic(light: 0x2E8A5B, dark: 0x4CC38A)
    public static let warning = Color.dynamic(light: 0xA86F00, dark: 0xE8B341)
    public static let danger = Color.dynamic(light: 0xC0392B, dark: 0xF07167)

    public static let emberGradient = LinearGradient(
        colors: [Color(hex: 0xF5B25C), Color(hex: 0xF2683C), Color(hex: 0xC2451E)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

public enum Metrics {
    public static let cornerRadius: CGFloat = 20
    public static let smallCornerRadius: CGFloat = 12
    public static let padding: CGFloat = 16
}

public extension Font {
    static let pocketfireTitle = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static let pocketfireHeadline = Font.system(.headline, design: .rounded)
    static let pocketfireStat = Font.system(.caption, design: .monospaced)
}

public extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if canImport(UIKit)
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
        #else
        Color(NSColor(name: nil) {
            $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(Color(hex: dark)) : NSColor(Color(hex: light))
        })
        #endif
    }
}

/// Rounded card surface used across lists and detail screens.
public struct CardBackground: ViewModifier {
    public init() {}
    public func body(content: Content) -> some View {
        content
            .padding(Metrics.padding)
            .background(Palette.surface, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
                    .strokeBorder(Palette.separator, lineWidth: 0.5)
            )
    }
}

public extension View {
    func pocketfireCard() -> some View { modifier(CardBackground()) }
}

/// Primary call-to-action button style: filled deep ember with white text.
public struct EmberButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Palette.emberDeep.opacity(isEnabled ? 1 : 0.4), in: .rect(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == EmberButtonStyle {
    static var ember: EmberButtonStyle { EmberButtonStyle() }
}
