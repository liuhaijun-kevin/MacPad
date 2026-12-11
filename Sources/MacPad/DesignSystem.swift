import SwiftUI
import AppKit

// MARK: - Soft Airy Modern macOS Palette (inspired by clean floating-card apps)

enum SoftTheme {
    static func chromeBg(_ isDark: Bool) -> Color {
        isDark ? Color(red: 0.082, green: 0.090, blue: 0.106) : Color(red: 0.961, green: 0.965, blue: 0.973)
    }

    static func canvasBg(_ isDark: Bool) -> Color {
        isDark ? Color(red: 0.106, green: 0.118, blue: 0.141) : Color.white
    }

    static func elevatedBg(_ isDark: Bool) -> Color {
        isDark ? Color(red: 0.145, green: 0.160, blue: 0.188) : Color.white
    }

    static func hairline(_ isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    static func hoverFill(_ isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.048)
    }

    static func activePillFill(_ isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.068)
    }

    static func subtlePillFill(_ isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.042)
    }

    static func inkPrimaryBg(_ isDark: Bool) -> Color {
        isDark ? Color.white : Color(red: 0.11, green: 0.125, blue: 0.155)
    }

    static func inkPrimaryFg(_ isDark: Bool) -> Color {
        isDark ? Color(red: 0.09, green: 0.10, blue: 0.12) : Color.white
    }
}

// MARK: - Window Appearance Helper (Unified Seamless Titlebar)

struct WindowChromeConfigurator: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            configure(window: v.window)
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(window: nsView.window)
        }
    }

    private func configure(window: NSWindow?) {
        guard let win = window else { return }
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask.insert(.fullSizeContentView)
        win.isMovableByWindowBackground = true
        win.backgroundColor = isDark
            ? NSColor(calibratedRed: 0.082, green: 0.090, blue: 0.106, alpha: 1.0)
            : NSColor(calibratedRed: 0.961, green: 0.965, blue: 0.973, alpha: 1.0)
    }
}

// MARK: - Soft Ghost / Pill Interactive Buttons

struct SoftGhostButton: View {
    let icon: String?
    let title: String?
    let isActive: Bool
    let isDark: Bool
    let helpText: String
    let action: () -> Void

    @State private var hovered = false

    init(
        icon: String? = nil,
        title: String? = nil,
        isActive: Bool = false,
        isDark: Bool = false,
        help: String = "",
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.isActive = isActive
        self.isDark = isDark
        self.helpText = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .medium))
                }
                if let title = title {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .foregroundColor(isActive ? .accentColor : .primary.opacity(0.78))
            .padding(.horizontal, title == nil ? 7 : 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        isActive
                            ? Color.accentColor.opacity(isDark ? 0.18 : 0.11)
                            : (hovered ? SoftTheme.hoverFill(isDark) : Color.clear)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

struct SoftPillButton: View {
    let icon: String?
    let title: String
    let prominent: Bool
    let isDark: Bool
    let action: () -> Void

    @State private var hovered = false

    init(
        icon: String? = nil,
        title: String,
        prominent: Bool = false,
        isDark: Bool = false,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.prominent = prominent
        self.isDark = isDark
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(prominent ? SoftTheme.inkPrimaryFg(isDark) : .primary.opacity(0.84))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        prominent
                            ? SoftTheme.inkPrimaryBg(isDark).opacity(hovered ? 0.88 : 1.0)
                            : (hovered ? SoftTheme.activePillFill(isDark) : SoftTheme.subtlePillFill(isDark))
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct SoftMenuLabel: View {
    let icon: String?
    let title: String?
    let isDark: Bool
    let showChevron: Bool

    @State private var hovered = false

    init(icon: String? = nil, title: String? = nil, isDark: Bool, showChevron: Bool = false) {
        self.icon = icon
        self.title = title
        self.isDark = isDark
        self.showChevron = showChevron
    }

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
            }
            if let title = title {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .opacity(0.55)
            }
        }
        .foregroundColor(.primary.opacity(0.80))
        .padding(.horizontal, title == nil ? 7 : 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(hovered ? SoftTheme.hoverFill(isDark) : Color.clear)
        )
        .onHover { hovered = $0 }
    }
}

struct SoftSegmentedPill<T: Hashable & Identifiable>: View {
    let items: [T]
    let selection: T
    let titleOf: (T) -> String
    let isDark: Bool
    let onSelect: (T) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let active = (item == selection)
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        onSelect(item)
                    }
                } label: {
                    Text(titleOf(item))
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundColor(active ? .primary : .secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(active ? SoftTheme.elevatedBg(isDark) : Color.clear)
                                .shadow(color: active ? Color.black.opacity(isDark ? 0.28 : 0.08) : .clear, radius: 3, x: 0, y: 1)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(SoftTheme.subtlePillFill(isDark))
        )
    }
}

struct SoftPillToggle: View {
    let label: String
    @Binding var isOn: Bool
    let isDark: Bool
    let helpText: String

    @State private var hovered = false

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(isOn ? .accentColor : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(
                            isOn
                                ? Color.accentColor.opacity(isDark ? 0.22 : 0.13)
                                : (hovered ? SoftTheme.hoverFill(isDark) : SoftTheme.subtlePillFill(isDark))
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}
