import CoreText
import SwiftUI
import UIKit

/// Bundled fonts (docs/design-notes.md): Bricolage Grotesque for headings and big labels, Inter for body text, both
/// SIL Open Font License 1.1 (the licence texts sit beside the files in `Resources/Fonts`). Every size scales with
/// Dynamic Type through `Font.custom(_:size:relativeTo:)`.
///
/// Both files are variable fonts. iOS lists their named instances as separate faces, so a weight is picked by face name
/// (`Inter-Regular_SemiBold`), not by `.weight()`.
enum Typography {
    static let files = ["BricolageGrotesque-Variable", "Inter-Variable"]

    /// Registers the bundled font files for this process (the app has no UIAppFonts entry: the generated Info.plist
    /// cannot hold an array). Runs once, the first time any font here is used.
    static let registered: Bool = {
        var ok = true
        for name in files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { ok = false; continue }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                // 105 = already registered, which is fine.
                let code = error.map { CFErrorGetCode($0.takeRetainedValue()) } ?? 0
                if code != 105 { ok = false }
            }
        }
        return ok
    }()

    /// The PostScript name of the named instance for a weight.
    static func inter(weight: Font.Weight) -> String { "Inter-Regular" + suffix(weight) }
    static func bricolage(weight: Font.Weight) -> String { "BricolageGrotesque-96ptExtraBold" + (weight == .bold ? "_Bold" : suffix(weight, regular: "_Regular")) }

    private static func suffix(_ weight: Font.Weight, regular: String = "") -> String {
        switch weight {
        case .ultraLight, .thin: "_Thin"
        case .light: "_Light"
        case .medium: "_Medium"
        case .semibold: "_SemiBold"
        case .bold: "_Bold"
        case .heavy: "_ExtraBold"
        case .black: "_Black"
        default: regular
        }
    }

    /// The Dynamic Type style a design size scales like, so a 34 pt heading grows as a large title and a 13 pt note as a
    /// footnote.
    static func textStyle(forSize size: CGFloat) -> Font.TextStyle {
        switch size {
        case 32...: .largeTitle
        case 26..<32: .title
        case 21..<26: .title2
        case 19..<21: .title3
        case 17..<19: .headline
        case 16..<17: .callout
        case 15..<16: .subheadline
        case 13..<15: .footnote
        case 12..<13: .caption
        default: .caption2
        }
    }
}

extension Font {
    /// Inter at a design size in points, scaled by Dynamic Type.
    static func inter(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        _ = Typography.registered
        return .custom(Typography.inter(weight: weight), size: size, relativeTo: Typography.textStyle(forSize: size))
    }

    /// Bricolage Grotesque at a design size in points, scaled by Dynamic Type.
    static func bricolage(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        _ = Typography.registered
        return .custom(Typography.bricolage(weight: weight), size: size, relativeTo: Typography.textStyle(forSize: size))
    }
}

/// Sizes an SF Symbol glyph in points, scaled by Dynamic Type (a fixed `.system(size:)` does not scale).
private struct ScaledSymbol: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight

    init(size: CGFloat, weight: Font.Weight) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: Typography.textStyle(forSize: size))
        self.weight = weight
    }

    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight)) }
}

extension View {
    func scaledSymbol(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(ScaledSymbol(size: size, weight: weight))
    }
}
