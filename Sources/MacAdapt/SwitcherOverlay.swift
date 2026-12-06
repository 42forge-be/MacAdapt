import AppKit
import SwiftUI

final class SwitcherModel: ObservableObject {
    @Published var scope: SwitchScope = .currentApp
    @Published var heading = ""
    @Published var headingIcon: NSImage?
    @Published var items: [SwitcherItem] = []
    @Published var icons: [pid_t: NSImage] = [:]
    @Published var selected = 0
}

/// The window list shown while the shortcut's modifier is held.
struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    static let headerHeight: CGFloat = 46
    static let rowHeight: CGFloat = 34
    static let rowSpacing: CGFloat = 2
    static let listPadding: CGFloat = 8

    /// The all-apps list has more to show per row and usually more rows.
    static func width(for scope: SwitchScope) -> CGFloat { scope == .allApps ? 620 : 460 }
    static func maxVisibleRows(for scope: SwitchScope) -> Int { scope == .allApps ? 12 : 9 }

    static func height(forRows count: Int, scope: SwitchScope) -> CGFloat {
        let rows = CGFloat(min(max(count, 1), maxVisibleRows(for: scope)))
        return headerHeight + 1 + rows * rowHeight + (rows - 1) * rowSpacing + listPadding * 2
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.6)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: Self.rowSpacing) {
                        ForEach(model.items) { item in
                            row(item).id(item.id)
                        }
                    }
                    .padding(Self.listPadding)
                }
                // No anchor: scroll only as far as needed to keep the selection
                // in view, so a short list never shifts at all.
                .onChange(of: model.selected) { selected in
                    proxy.scrollTo(selected)
                }
                .onAppear { proxy.scrollTo(model.selected) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let icon = model.headingIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            Text(model.heading)
                .font(.headline)
                .lineLimit(1)
            Spacer()
            Text("\(model.selected + 1) of \(model.items.count)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .frame(height: Self.headerHeight)
    }

    private func row(_ item: SwitcherItem) -> some View {
        let isSelected = item.id == model.selected
        let secondary = isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary)
        return HStack(spacing: 10) {
            if model.scope == .allApps, let icon = model.icons[item.pid] {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .opacity(item.tag == nil ? 1 : 0.6)
            } else {
                Image(systemName: item.minimized ? "arrow.down.forward.square" : "macwindow")
                    .frame(width: 22)
                    .foregroundStyle(secondary)
            }
            Text(item.title)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if let appName = item.appName, appName != item.title {
                Text(appName)
                    .font(.callout)
                    .lineLimit(1)
                    .foregroundStyle(secondary)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
            if let tag = item.tag {
                Text(tag)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.1))
                    )
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Owns the overlay panel. All calls on the main thread.
final class SwitcherOverlay {
    /// A single quick tap should just switch, without a list flashing up.
    /// The list appears on the second press, or once the modifier has been held this long.
    private static let showDelay: TimeInterval = 0.18

    private let model = SwitcherModel()
    private var panel: NSPanel?
    private var pendingShow: DispatchWorkItem?
    private var isVisible = false

    func update(_ snapshot: SwitcherSnapshot) {
        if model.scope != snapshot.scope { model.scope = snapshot.scope }
        if model.heading != snapshot.heading { model.heading = snapshot.heading }
        if model.items != snapshot.items {
            model.items = snapshot.items
            model.headingIcon = snapshot.headingPid.flatMap { IconCache.shared.icon(for: $0) }
            var icons: [pid_t: NSImage] = [:]
            if snapshot.scope == .allApps {
                for pid in Set(snapshot.items.map(\.pid)) {
                    icons[pid] = IconCache.shared.icon(for: pid)
                }
            }
            model.icons = icons
        }
        model.selected = snapshot.selected

        if isVisible {
            layout()
        } else if snapshot.presses >= 2 {
            present()
        } else if pendingShow == nil {
            let work = DispatchWorkItem { [weak self] in self?.present() }
            pendingShow = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.showDelay, execute: work)
        }
    }

    /// Builds the panel and draws a throwaway list off screen, so SwiftUI's
    /// one-time setup cost is paid at launch instead of on the first shortcut.
    func prewarm() {
        guard panel == nil else { return }
        model.scope = .allApps
        model.heading = " "
        model.items = (0..<3).map { SwitcherItem(id: $0, title: " ", minimized: $0 == 2, tag: $0 == 2 ? " " : nil, pid: 0, appName: " ") }
        let panel = makePanel()
        self.panel = panel
        let size = NSSize(width: SwitcherView.width(for: .allApps), height: SwitcherView.height(forRows: 3, scope: .allApps))
        panel.setFrame(NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: size), display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.contentView?.display()
        model.items = []
    }

    func hide() {
        pendingShow?.cancel()
        pendingShow = nil
        panel?.orderOut(nil)
        isVisible = false
    }

    private func present() {
        pendingShow?.cancel()
        pendingShow = nil
        if panel == nil { panel = makePanel() }
        layout()
        panel?.orderFrontRegardless()
        isVisible = true
    }

    private func layout() {
        guard let panel else { return }
        let size = NSSize(
            width: SwitcherView.width(for: model.scope),
            height: SwitcherView.height(forRows: model.items.count, scope: model.scope)
        )
        // NSScreen.main is the display with keyboard focus: where the user is working.
        guard let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let origin = NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: SwitcherView(model: model))
        return panel
    }
}
