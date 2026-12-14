import SwiftUI
import AppKit

/// StoryDock semantic colour tokens. The ONLY file allowed to contain colour literals.
/// Every token adapts to the system appearance (light/dark). Values come from
/// `branding/STORYDOCK_BRANDING.md`; status colours are derived for WCAG AA contrast on `surface`/`background`.
enum Theme {
    // MARK: Layout
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 8

    // MARK: Brand and surfaces
    /// Story Indigo (light) / lavender (dark): primary actions, brand.
    static let action = adaptive(light: 0x5146C9, dark: 0xA8A0FF)
    /// Text on top of `action`.
    static let onAction = adaptive(light: 0xFFFFFF, dark: 0x22243A)
    /// Soft Mint: decorative accent and success backgrounds. Always pair with `onAccent` text.
    static let accent = adaptive(light: 0xA8F0D0, dark: 0xA8F0D0)
    /// Dark text for use on `accent` backgrounds.
    static let onAccent = adaptive(light: 0x22243A, dark: 0x22243A)
    static let background = adaptive(light: 0xF4F5F9, dark: 0x22243A)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x30324A)
    static let text = adaptive(light: 0x22243A, dark: 0xF4F5F9)
    static let muted = adaptive(light: 0x65677D, dark: 0xB8B9CC)
    /// Subtle hairline for cards (decorative).
    static let border = adaptive(light: 0xDCDDE8, dark: 0x4A4C66)
    /// Border of interactive controls: >= 3:1 against both `surface` and `background` (WCAG 1.4.11).
    static let controlBorder = adaptive(light: 0x8A8CA3, dark: 0x7C7E99)
    /// Pressed fill of primary buttons: keeps >= 4.5:1 with `onAction`.
    static let actionPressed = adaptive(light: 0x4338B0, dark: 0x9890F0)

    // MARK: Status (always shown together with an icon and a text label)
    static let success = adaptive(light: 0x1B7048, dark: 0x7FE0B0)
    static let info = adaptive(light: 0x5146C9, dark: 0xA8A0FF)
    static let warning = adaptive(light: 0x8A5300, dark: 0xFFC266)
    static let danger = adaptive(light: 0xB3261E, dark: 0xFF8A80)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: - Styles

/// Explicit keyboard-focus ring: 2 pt `action` outline (>= 3:1 on surface and background).
/// The system focus effect stays enabled; this overlay guarantees a visible indicator with custom styles.
private struct FocusRing: ViewModifier {
    let focused: Bool
    func body(content: Content) -> some View {
        content.overlay(
            RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .inset(by: -2)
                .strokeBorder(Theme.action, lineWidth: 2)
                .opacity(focused ? 1 : 0)
        )
    }
}

/// Filled brand button for the primary action of a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onAction)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(configuration.isPressed ? Theme.actionPressed : Theme.action,
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .modifier(FocusRing(focused: isFocused))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .focusEffectDisabled(false)
    }
}

/// Outlined button for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Theme.surface.opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .strokeBorder(Theme.controlBorder))
            .modifier(FocusRing(focused: isFocused))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .focusEffectDisabled(false)
    }
}

private struct FieldStyle: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .strokeBorder(Theme.controlBorder))
            .modifier(FocusRing(focused: focused))
    }
}

extension View {
    /// Card container: surface fill, 12 pt radius, hairline border.
    func cardStyle() -> some View {
        background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.border))
    }

    /// Text field look using tokens, the control radius and a visible focus ring.
    func fieldStyle() -> some View {
        modifier(FieldStyle())
    }
}

/// Inline error message: icon plus text, never colour only.
/// `text` is shown as is: pass an already localized string (`AppError.messaggio`, `String(localized:)`).
struct ErrorLabel: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.octagon.fill")
            .foregroundStyle(Theme.danger)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
