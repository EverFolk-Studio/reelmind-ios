import SwiftUI
import UIKit

/// Modern Neo-Brutalist design system for ReelMind with adaptive Light/Dark support.
public enum NeoBrutalTheme {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    public static let canvas = adaptive(
        light: UIColor(red: 247 / 255, green: 246 / 255, blue: 240 / 255, alpha: 1),
        dark: UIColor(red: 17 / 255, green: 17 / 255, blue: 19 / 255, alpha: 1)
    )
    public static let card = adaptive(
        light: .white,
        dark: UIColor(red: 28 / 255, green: 28 / 255, blue: 31 / 255, alpha: 1)
    )
    public static let ink = adaptive(
        light: UIColor(red: 10 / 255, green: 10 / 255, blue: 10 / 255, alpha: 1),
        dark: UIColor(red: 244 / 255, green: 244 / 255, blue: 245 / 255, alpha: 1)
    )
    public static let muted = adaptive(
        light: UIColor(red: 82 / 255, green: 82 / 255, blue: 91 / 255, alpha: 1),
        dark: UIColor(red: 161 / 255, green: 161 / 255, blue: 170 / 255, alpha: 1)
    )
    public static let shadow = adaptive(
        light: UIColor(red: 10 / 255, green: 10 / 255, blue: 10 / 255, alpha: 1),
        dark: UIColor(red: 63 / 255, green: 63 / 255, blue: 70 / 255, alpha: 1)
    )
    public static let lime = Color(red: 132 / 255, green: 204 / 255, blue: 22 / 255)      // #84CC16
    public static let yellow = Color(red: 250 / 255, green: 204 / 255, blue: 21 / 255)    // #FACC15
}

public struct NeoBrutalCardModifier: ViewModifier {
    let background: Color
    let cornerRadius: CGFloat
    let shadowOffset: CGFloat

    public init(
        background: Color = NeoBrutalTheme.card,
        cornerRadius: CGFloat = 14,
        shadowOffset: CGFloat = 4
    ) {
        self.background = background
        self.cornerRadius = cornerRadius
        self.shadowOffset = shadowOffset
    }

    public func body(content: Content) -> some View {
        content
            .background(background, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(NeoBrutalTheme.ink, lineWidth: 2)
            )
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(NeoBrutalTheme.ink)
                    .offset(x: shadowOffset, y: shadowOffset)
            )
    }
}

public struct NeoBrutalPillModifier: ViewModifier {
    let background: Color
    let shadowOffset: CGFloat

    public init(background: Color, shadowOffset: CGFloat = 2) {
        self.background = background
        self.shadowOffset = shadowOffset
    }

    public func body(content: Content) -> some View {
        content
            .background(background, in: Capsule())
            .overlay(Capsule().stroke(NeoBrutalTheme.ink, lineWidth: 1.5))
            .background(
                Capsule()
                    .fill(NeoBrutalTheme.ink)
                    .offset(x: shadowOffset, y: shadowOffset)
            )
    }
}

public extension View {
    func neoBrutalCard(
        background: Color = NeoBrutalTheme.card,
        cornerRadius: CGFloat = 14,
        shadowOffset: CGFloat = 4
    ) -> some View {
        modifier(NeoBrutalCardModifier(background: background, cornerRadius: cornerRadius, shadowOffset: shadowOffset))
    }

    func neoBrutalPill(background: Color, shadowOffset: CGFloat = 2) -> some View {
        modifier(NeoBrutalPillModifier(background: background, shadowOffset: shadowOffset))
    }
}
