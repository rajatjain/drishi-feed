import SwiftUI

enum BasketInterfaceStyle: String, CaseIterable, Identifiable {
    case classic, liquidGlass

    var id: Self { self }
    var label: String { self == .classic ? "Classic" : "Liquid Glass" }

    static var supportsLiquidGlass: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    func usesGlass(reduceTransparency: Bool, increasedContrast: Bool) -> Bool {
        self == .liquidGlass && Self.supportsLiquidGlass && !reduceTransparency && !increasedContrast
    }
}

private struct BasketInterfaceStyleKey: EnvironmentKey {
    static let defaultValue = BasketInterfaceStyle.classic
}

private struct LibraryHasWindowToolbarKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var libraryHasWindowToolbar: Bool {
        get { self[LibraryHasWindowToolbarKey.self] }
        set { self[LibraryHasWindowToolbarKey.self] = newValue }
    }

    var usesBasketGlass: Bool {
        basketInterfaceStyle.usesGlass(reduceTransparency: accessibilityReduceTransparency,
                                       increasedContrast: colorSchemeContrast == .increased)
    }

    var basketInterfaceStyle: BasketInterfaceStyle {
        get { self[BasketInterfaceStyleKey.self] }
        set { self[BasketInterfaceStyleKey.self] = newValue }
    }
}

/// Navigation uses sidebar vibrancy; control surfaces use native Liquid Glass.
/// Keep article text, PDF pages, and library rows on their existing solid surfaces.
struct BasketChrome: ViewModifier {
    enum Role { case sidebar, toolbar, floating }

    @Environment(\.usesBasketGlass) private var usesGlass
    let role: Role
    let fallback: Color
    var radius: CGFloat = 0

    func body(content: Content) -> some View {
        content.background {
            surface.allowsHitTesting(false)
        }
    }

    @ViewBuilder private var surface: some View {
        if #available(macOS 26, *), usesGlass {
            if role == .sidebar {
                Rectangle().fill(.regularMaterial)
            } else {
                Color.clear.glassEffect(.regular, in: .rect(cornerRadius: radius))
            }
        } else {
            RoundedRectangle(cornerRadius: radius).fill(fallback)
        }
    }
}

extension View {
    func basketChrome(_ role: BasketChrome.Role, fallback: Color = .clear, radius: CGFloat = 0) -> some View {
        modifier(BasketChrome(role: role, fallback: fallback, radius: radius))
    }
}

/// Split panes share the window's toolbar surface. Focus mode draws its own.
private struct LibraryToolbarBackground: ViewModifier {
    @Environment(\.libraryHasWindowToolbar) private var shared
    @Environment(\.basketStyle) private var style

    func body(content: Content) -> some View {
        if shared {
            content
        } else {
            content.basketChrome(.toolbar, fallback: style.color(style.palette.sidebar))
        }
    }
}

extension View {
    func libraryToolbarBackground() -> some View {
        modifier(LibraryToolbarBackground())
    }
}
