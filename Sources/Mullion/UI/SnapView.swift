import SwiftUI

extension TileAction {
    static let groups: [(String, [TileAction])] = [
        ("Halves", [.left, .right, .top, .bottom]),
        ("Quarters", [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        ("Thirds", [.leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds]),
        ("Window", [.maximize, .center, .restore, .previousDisplay, .nextDisplay])
    ]

    var shortTitle: String {
        switch self {
        case .left, .leftThird: "Left"
        case .right, .rightThird: "Right"
        case .top: "Top"
        case .bottom: "Bottom"
        case .centerThird: "Center"
        case .leftTwoThirds: "Left ⅔"
        case .rightTwoThirds: "Right ⅔"
        case .previousDisplay: "Previous"
        case .nextDisplay: "Next"
        default: title
        }
    }
}

struct SnapView: View {
    @ObservedObject var model: Organizer
    @State private var showLayout = false
    @State private var choosingWindow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Heading(title: SectionPage.snap.rawValue) {
                Button { model.prepare(.create) } label: {
                    Label("Save profile", systemImage: "square.stack.badge.plus")
                }.buttonStyle(ActionStyle())
                Button {
                    if model.trusted {
                        model.refreshWindows(keepingSelection: true)
                        showLayout = true
                    } else { model.editor = .access }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "square.grid.2x2")
                        Text("Arrange all")
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                }
                .buttonStyle(ActionStyle(primary: true))
                .popover(isPresented: $showLayout, arrowEdge: .bottom) { layoutMenu }
            }
            if model.trusted { targetPicker } else { AccessBanner(model: model) }
            tileGrid
            HStack(spacing: 10) {
                Toggle("Snap at screen edges", isOn: $model.edgeSnapping)
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Drag a window to an edge or corner to snap it. Hold Option to bypass.")
                Spacer()
                Text("Window gap").font(.system(size: 12))
                GapPicker(model: model)
            }
            .foregroundStyle(Color.muted)
            .padding(.top, 12)
            .overlay(alignment: .top) { Divider() }
        }
    }

    private var tileGrid: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 396
            let height = floor(min(100, max(50, (geometry.size.height - (compact ? 128 : 151)) / 4)))
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 12 : 17) {
                    ForEach(TileAction.groups, id: \.0) { title, actions in
                        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                            SectionTitle(title).frame(height: 17)
                            HStack(spacing: 10) {
                                ForEach(actions) { action in
                                    SnapButton(action: action, shortcut: model.shortcuts.label(for: .tile(action)),
                                               issue: model.shortcuts.issue(for: .tile(action)), height: height) {
                                        model.tile(action)
                                    }
                                    .disabled((action == .nextDisplay || action == .previousDisplay)
                                              && model.displays.count < 2)
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private var targetPicker: some View {
        HStack(spacing: 14) {
            Button {
                model.refreshWindows(keepingSelection: true)
                choosingWindow = true
            } label: {
                HStack(spacing: 11) {
                    if let window = model.target {
                        AppIcon(bundleID: window.bundleID, size: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(window.appName).font(.system(size: 14, weight: .semibold))
                            Text(window.title.isEmpty ? "Untitled window" : window.title)
                                .foregroundStyle(Color.muted).font(.system(size: 12)).truncationMode(.middle)
                        }
                    } else {
                        Image(systemName: "macwindow").font(.title2)
                        Text("Open a window on this desktop, then refresh.")
                            .foregroundStyle(Color.muted)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.medium))
                    Spacer()
                }
                .lineLimit(1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $choosingWindow, arrowEdge: .bottom) {
                WindowPicker(model: model, choosing: $choosingWindow)
            }
            .help("Choose a window to snap")
            if let display = model.displays.first(where: { $0.id == model.target?.displayID }) {
                Label(display.name, systemImage: "display").font(.callout)
                    .lineLimit(1).foregroundStyle(Color.muted)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
            Divider().frame(height: 25)
            RefreshButton { model.refreshWindows(keepingSelection: true) }
        }
        .padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 65)
        .cardSurface()
    }

    private var layoutMenu: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Arrange visible windows")
            Text(model.windows.isEmpty ? "No regular windows on this desktop." :
                    "Tile \(model.windows.count) \(model.windows.count == 1 ? "window" : "windows") across the available space on each display.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                ForEach(Arrangement.allCases) { layout in
                    Button {
                        showLayout = false
                        model.arrange(layout)
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: layout.icon).font(.system(size: 19)).foregroundStyle(Color.brand)
                            Text(layout.rawValue).font(.callout)
                        }.frame(width: 68, height: 58).contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.windows.isEmpty)
                }
            }
            if let key = model.shortcuts.label(for: .arrangeAll) {
                Text("Grid shortcut   \(key)").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(17).frame(width: 310)
    }
}

private struct WindowPicker: View {
    @ObservedObject var model: Organizer
    @Binding var choosing: Bool
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var hovered: String?

    private var matches: [DesktopWindow] {
        model.windows.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
            || $0.appName.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 10) {
            TextField("Search apps and windows", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { if let first = matches.first { choose(first) } }
                .onAppear { focused = true }
            ScrollView {
                LazyVStack(spacing: 2) {
                    if matches.isEmpty { Text("No matching windows").foregroundStyle(.secondary).padding() }
                    ForEach(matches) { window in
                        Button { choose(window) } label: {
                            HStack(spacing: 10) {
                                AppIcon(bundleID: window.bundleID)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(window.appName).fontWeight(.medium)
                                    Text(window.title.isEmpty ? "Untitled window" : window.title)
                                        .font(.callout).foregroundStyle(Color.muted).truncationMode(.middle)
                                }
                                Spacer()
                                if window.id == model.selection {
                                    Image(systemName: "checkmark").foregroundStyle(Color.brand)
                                }
                            }
                            .lineLimit(1).padding(.horizontal, 10).frame(height: 46)
                            .background(hovered == window.id ? Color.highlight : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovered = $0 ? window.id : nil }
                    }
                }
            }
            .frame(height: CGFloat(min(max(1, model.windows.count), 6) * 48))
        }
        .padding(12).frame(width: 390)
    }

    private func choose(_ window: DesktopWindow) {
        model.selection = window.id
        choosing = false
    }
}

struct GapPicker: View {
    @ObservedObject var model: Organizer
    var body: some View {
        Picker("Window gap", selection: $model.gap) {
            ForEach([0, 2, 4, 6, 8, 10, 12, 16, 20, 24], id: \.self) { gap in
                Text(gap == 0 ? "None" : "\(gap) pt").tag(gap)
            }
        }.labelsHidden().frame(width: 78)
    }
}

struct AccessBanner: View {
    @ObservedObject var model: Organizer

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.open.display")
                .font(.system(size: 23, weight: .medium)).foregroundStyle(Color.brand)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    Text("Allow window control").font(.system(size: 14, weight: .semibold))
                    Button("Already enabled?") { model.prepare(.access) }
                        .buttonStyle(.link).font(.system(size: 12, weight: .medium))
                        .help("What to do if the switch is on but Mullion still needs access")
                }
                Text("Turn on Accessibility for Mullion to move and resize windows.")
                    .font(.system(size: 12)).foregroundStyle(Color.muted)
            }
            Spacer()
            Button { model.openAccessibilitySettings() } label: {
                HStack(spacing: 6) {
                    Text("Open Settings")
                    Image(systemName: "arrow.up.right").font(.caption.bold())
                }
            }.buttonStyle(ActionStyle())
        }
        .padding(.horizontal, 15).frame(height: 65)
        .cardSurface(fill: Color.highlight.opacity(0.6), stroke: Color.brand.opacity(0.18))
    }
}

private struct SnapButton: View {
    let action: TileAction
    let shortcut: String?
    let issue: String?
    let height: CGFloat
    let onTap: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 9) {
                TileGlyph(action: action).frame(width: 38, height: 29)
                VStack(alignment: .leading, spacing: 3) {
                    Text(action.shortTitle)
                        .font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.87)
                    if let shortcut {
                        HStack(spacing: 3) {
                            Text(shortcut).tracking(1.3).lineLimit(1).minimumScaleFactor(0.7)
                            if issue != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                        }
                        .foregroundStyle(Color.muted)
                        .font(.system(size: 12, weight: .medium))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 11).padding(.trailing, 2)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .cardSurface(radius: 11, fill: hovering && enabled ? .highlight.opacity(0.45) : .card,
                         stroke: hovering && enabled ? .brand : .edge)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.52)
        .onHover { hovering = $0 }
        .accessibilityLabel(action.title)
        .accessibilityHint(shortcut ?? "")
        .help(!enabled ? "Connect another display" : issue ?? action.title)
    }
}

struct TileGlyph: View {
    let action: TileAction

    var body: some View {
        switch action {
        case .previousDisplay, .nextDisplay, .restore:
            ZStack {
                RoundedRectangle(cornerRadius: 5).strokeBorder(Color.muted.opacity(0.65), lineWidth: 1.4)
                Image(systemName: action == .restore ? "arrow.uturn.backward" :
                        action == .nextDisplay ? "arrow.right" : "arrow.left")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.brand)
            }
        default:
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                let outline = Path(roundedRect: bounds.insetBy(dx: 0.7, dy: 0.7), cornerRadius: 4)
                context.fill(outline, with: .color(.muted.opacity(0.045)))
                context.stroke(outline, with: .color(.muted.opacity(0.65)), lineWidth: 1.4)
                let area = bounds.insetBy(dx: 3.5, dy: 3.5)
                let center = bounds.insetBy(dx: size.width * 0.22, dy: size.height * 0.22)
                guard let tile = WindowGeometry.tiled(action, in: area, current: center, gap: 0) else { return }
                let fill = Path(roundedRect: tile, cornerRadius: 1.7)
                context.fill(fill, with: .linearGradient(
                    Gradient(colors: [.brand.opacity(0.68), .brand]),
                    startPoint: CGPoint(x: tile.minX, y: tile.minY),
                    endPoint: CGPoint(x: tile.maxX, y: tile.maxY)))
            }
        }
    }
}
