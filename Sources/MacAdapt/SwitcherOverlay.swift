import AppKit
import SwiftUI

/// How the switcher draws its windows.
enum SwitcherStyle {
    /// Titles only. Used when window previews are off or not permitted.
    case list
    /// Cards with a picture of each window.
    case grid
}

final class SwitcherModel: ObservableObject {
    @Published var style: SwitcherStyle = .list
    @Published var scope: SwitchScope = .currentApp
    @Published var heading = ""
    @Published var headingIcon: NSImage?
    @Published var items: [SwitcherItem] = []
    @Published var icons: [pid_t: NSImage] = [:]
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var grid: GridLayout?
    @Published var selected = 0

    var selectedItem: SwitcherItem? {
        items.indices.contains(selected) ? items[selected] : nil
    }
}

/// Picks the list or the grid, inside the shared frosted panel shape.
struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    let onPick: (Int) -> Void

    var body: some View {
        Group {
            if model.style == .grid, let grid = model.grid {
                SwitcherGridView(model: model, grid: grid, onPick: onPick)
            } else {
                SwitcherListView(model: model, onPick: onPick)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }
}

// MARK: - Grid

/// Window pictures in rows, each card shaped like its window.
struct SwitcherGridView: View {
    @ObservedObject var model: SwitcherModel
    let grid: GridLayout
    let onPick: (Int) -> Void

    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: GridLayout.gap) {
                        ForEach(Array(grid.rows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: GridLayout.gap) {
                                ForEach(row, id: \.self) { index in
                                    if model.items.indices.contains(index) {
                                        card(model.items[index]).id(index)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, GridLayout.outer)
                    .padding(.bottom, GridLayout.bottomGap)
                    .frame(maxWidth: .infinity)
                }
                .frame(height: GridLayout.outer + grid.gridHeight + GridLayout.bottomGap)
                .onChange(of: model.selected) { selected in
                    proxy.scrollTo(selected)
                }
                .onAppear { proxy.scrollTo(model.selected) }
            }
            Divider().opacity(0.5)
            footer
        }
        .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.9), value: model.selected)
    }

    private func card(_ item: SwitcherItem) -> some View {
        let isSelected = item.id == model.selected
        let width = grid.thumbWidths.indices.contains(item.id) ? grid.thumbWidths[item.id] : grid.thumbHeight * 1.5
        return VStack(alignment: .leading, spacing: GridLayout.labelGap) {
            picture(item, width: width)
            HStack(spacing: 6) {
                if model.scope == .allApps, let icon = model.icons[item.pid] {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                }
                Text(item.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.82)))
            .frame(width: width, height: GridLayout.labelHeight, alignment: .leading)
        }
        .padding(GridLayout.cardPadding)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentColor)
                    .matchedGeometryEffect(id: "selection", in: selection)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onPick(item.id) }
    }

    private func picture(_ item: SwitcherItem, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            // Shown until the picture arrives, and for windows that can't be pictured.
            ZStack {
                Color.black.opacity(0.3)
                if let icon = model.icons[item.pid] {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 40, height: 40)
                }
            }
            if let id = item.windowID, let image = model.thumbnails[id] {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    // Keep the top-left of the window: the title bar and toolbar are what people recognise.
                    .frame(width: width, height: grid.thumbHeight, alignment: .topLeading)
                    .clipped()
            }
            if let tag = item.tag {
                Text(tag)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.black.opacity(0.6)))
                    .padding(6)
            }
        }
        .frame(width: width, height: grid.thumbHeight)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
    }

    /// Card titles get cut off, so the selected window is spelled out in full here.
    private var footer: some View {
        HStack(spacing: 8) {
            if let item = model.selectedItem {
                if let icon = model.icons[item.pid] {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                }
                Text(item.appName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                if item.title != item.appName {
                    Text(item.title)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 16)
            KeyHint(key: "⇧", action: "back")
            KeyHint(key: "esc", action: "cancel")
        }
        .padding(.horizontal, GridLayout.outer + GridLayout.cardPadding)
        .frame(height: GridLayout.footerHeight)
    }
}

private struct KeyHint: View {
    let key: String
    let action: String

    var body: some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.1)))
            Text(action)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}

// MARK: - List

/// Titles only: the fallback when previews are off or not permitted.
struct SwitcherListView: View {
    @ObservedObject var model: SwitcherModel
    let onPick: (Int) -> Void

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
            if model.scope == .allApps, item.appName != item.title {
                Text(item.appName)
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
        .contentShape(Rectangle())
        .onTapGesture { onPick(item.id) }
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

/// Lets a click land on a card even though the panel never becomes the key window.
private final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Panel

/// Owns the overlay panel. All calls on the main thread.
final class SwitcherOverlay {
    /// A single quick tap should just switch, without anything flashing up.
    /// The switcher appears on the second press, or once the modifier has been held this long.
    private static let showDelay: TimeInterval = 0.18

    /// Called when a window is clicked.
    var onPick: ((Int) -> Void)?

    private let model = SwitcherModel()
    private var panel: NSPanel?
    private var pendingShow: DispatchWorkItem?
    private var isVisible = false

    func update(_ snapshot: SwitcherSnapshot) {
        if model.scope != snapshot.scope { model.scope = snapshot.scope }
        if model.heading != snapshot.heading { model.heading = snapshot.heading }
        if model.items != snapshot.items { load(snapshot) }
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

    func hide() {
        pendingShow?.cancel()
        pendingShow = nil
        panel?.orderOut(nil)
        isVisible = false
        Thumbnails.shared.stop()
    }

    /// Where an arrow key should move the selection, or nil if nowhere.
    func target(for move: SwitcherMove) -> Int? {
        let count = model.items.count
        guard count > 0 else { return nil }
        if model.style == .grid, let grid = model.grid {
            return grid.target(from: model.selected, move: move, count: count)
        }
        switch move {
        case .up, .left: return (model.selected - 1 + count) % count
        case .down, .right: return (model.selected + 1) % count
        }
    }

    /// Builds the panel and draws a throwaway list off screen, so SwiftUI's
    /// one-time setup cost is paid at launch instead of on the first shortcut.
    func prewarm() {
        guard panel == nil else { return }
        model.scope = .allApps
        model.heading = " "
        model.items = (0..<3).map {
            SwitcherItem(id: $0, title: " ", minimized: $0 == 2, tag: $0 == 2 ? " " : nil, pid: 0, appName: " ", windowID: nil, aspect: 1.5)
        }
        let panel = makePanel()
        self.panel = panel
        let size = NSSize(width: SwitcherListView.width(for: .allApps), height: SwitcherListView.height(forRows: 3, scope: .allApps))
        panel.setFrame(NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: size), display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.contentView?.display()
        model.items = []
    }

    // MARK: - Internals

    /// A new set of windows: icons, style, layout and pictures.
    private func load(_ snapshot: SwitcherSnapshot) {
        model.items = snapshot.items
        model.headingIcon = snapshot.headingPid.flatMap { IconCache.shared.icon(for: $0) }
        var icons: [pid_t: NSImage] = [:]
        for pid in Set(snapshot.items.map(\.pid)) {
            icons[pid] = IconCache.shared.icon(for: pid)
        }
        model.icons = icons

        guard Settings.previewsEnabled, Thumbnails.hasAccess else {
            model.style = .list
            model.grid = nil
            model.thumbnails = [:]
            return
        }

        model.style = .grid
        model.grid = GridLayout.make(aspects: snapshot.items.map(\.aspect), area: screenArea().size)

        // Show last time's pictures at once, then replace each with a fresh one.
        let ids = snapshot.items.compactMap(\.windowID)
        model.thumbnails = Thumbnails.shared.cached(ids)
        Thumbnails.shared.refresh(ids) { [weak self] id, image in
            self?.model.thumbnails[id] = image
        }
    }

    private func present() {
        pendingShow?.cancel()
        pendingShow = nil
        if panel == nil { panel = makePanel() }
        layout()
        panel?.orderFrontRegardless()
        isVisible = true
    }

    /// The display with keyboard focus: where the user is working.
    private func screenArea() -> NSRect {
        (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func layout() {
        guard let panel else { return }
        let size: NSSize
        if model.style == .grid, let grid = model.grid {
            size = grid.panelSize
        } else {
            size = NSSize(
                width: SwitcherListView.width(for: model.scope),
                height: SwitcherListView.height(forRows: model.items.count, scope: model.scope)
            )
        }
        let area = screenArea()
        let origin = NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        let frame = NSRect(origin: origin, size: size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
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
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.contentView = ClickThroughHostingView(
            rootView: SwitcherView(model: model, onPick: { [weak self] index in self?.onPick?(index) })
        )
        return panel
    }
}
