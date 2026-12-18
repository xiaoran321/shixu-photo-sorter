import AppKit
import SwiftUI

private struct ShixuSnapshotRenderingKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// Used only by the offscreen documentation renderer. ImageRenderer does
    /// not draw the contents of a ScrollView, so the renderer swaps in a plain
    /// clipped container while keeping the exact same row views and styles.
    var shixuSnapshotRendering: Bool {
        get { self[ShixuSnapshotRenderingKey.self] }
        set { self[ShixuSnapshotRenderingKey.self] = newValue }
    }
}

struct ShixuScrollView<Content: View>: View {
    @Environment(\.shixuSnapshotRendering) private var isSnapshotRendering
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if isSnapshotRendering {
            GeometryReader { proxy in
                content
                    .frame(
                        width: proxy.size.width,
                        height: proxy.size.height,
                        alignment: .top
                    )
                    .clipped()
            }
        } else {
            ScrollView(.vertical) {
                content
            }
        }
    }
}

extension Color {
    static let brandOrange = Color(red: 0.92, green: 0.34, blue: 0.16)
    static let brandTangerine = Color(red: 1.00, green: 0.58, blue: 0.27)
    static let brandTeal = Color(red: 0.13, green: 0.48, blue: 0.50)
    static let brandBlue = Color(red: 0.19, green: 0.42, blue: 0.64)
}

extension LinearGradient {
    static var brand: LinearGradient {
        LinearGradient(
            colors: [.brandTangerine, .brandOrange],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Local SwiftUI state. This is intentionally an ObservableObject rather than
/// an `@State` property so the package can be built with Command Line Tools,
/// whose bundled SDK does not include the optional SwiftUIMacros plug-in.
final class ViewState<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

extension View {
    func shixuCard(cornerRadius: CGFloat = 18) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.075), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.045), radius: 14, x: 0, y: 7)
    }
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    Color.brandOrange.opacity(0.10),
                    Color.clear,
                    Color.brandTeal.opacity(0.07)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color.white.opacity(0.18), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 38)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient.brand)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
            )
            .shadow(
                color: Color.brandOrange.opacity(isEnabled ? 0.24 : 0),
                radius: 7,
                x: 0,
                y: 4
            )
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PlainPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.58 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

struct SoftButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var minHeight: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.primary.opacity(0.86))
            .padding(.horizontal, 12)
            .frame(minHeight: minHeight)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.105 : 0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

struct BrandMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient.brand)
            Image(systemName: "clock.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: 6, height: 6)
                .offset(x: 12, y: -12)
        }
        .frame(width: 40, height: 40)
        .shadow(color: Color.brandOrange.opacity(0.26), radius: 7, x: 0, y: 4)
        .accessibilityHidden(true)
    }
}

struct TinyBadge: View {
    let icon: String
    let text: String

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
    }
}

extension URL {
    var shixuAbbreviatedPath: String {
        let path = standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
