import SwiftUI

struct OrganizerView: View {
    @ObservedObject var model: Organizer

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color.edge).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                switch model.page {
                case .snap: SnapView(model: model)
                case .profiles: ProfilesView(model: model)
                case .cleanup: CleanupView(model: model, cleanup: model.cleanup)
                case .shortcuts: ShortcutsView(model: model)
                case .settings: SettingsView(model: model)
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 39)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .bottom) {
                if let notice = model.notice {
                    Feedback(notice: notice)
                        .id(notice.id)
                        .padding(20)
                        .onTapGesture { model.notice = nil }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .background(Color.canvas)
        .ignoresSafeArea()
        .foregroundStyle(Color.ink)
        .tint(Color.brand)
        .sheet(item: $model.editor) { editor in
            if case .access = editor {
                AccessSheet(model: model)
            } else {
                ProfileEditor(model: model, action: editor)
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                BrandMark()
                Text("Mullion").font(.system(size: 20, weight: .bold)).tracking(-0.4)
            }
            .padding(.leading, 9)
            .padding(.bottom, 26)

            ForEach(SectionPage.allCases) { page in
                if page == .shortcuts {
                    Divider().padding(.vertical, 11).padding(.horizontal, 8)
                }
                SidebarItem(page: page, active: page == model.page, count: badge(page)) {
                    model.page = page
                    model.notice = nil
                    if page == .snap { model.refreshWindows() }
                }
            }
            Spacer()
            if !model.undo.isEmpty {
                Button { model.undoArrangement() } label: {
                    Label("Undo arrangement", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
                .padding(.leading, 9)
                .padding(.bottom, 8)
            }
            Divider().padding(.horizontal, 8).padding(.bottom, 8)
            Button { model.editor = .access } label: {
                HStack(spacing: 9) {
                    Circle().fill(model.trusted ? Color.brand : .orange)
                        .frame(width: 7, height: 7)
                    Text(model.trusted ? "Access granted" : "Setup required").lineLimit(1)
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.muted)
                .padding(.vertical, 7).padding(.horizontal, 10)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.top, 43).padding(.horizontal, 13).padding(.bottom, 16)
        .frame(width: 197)
        .background(Color.rail)
    }

    private func badge(_ page: SectionPage) -> Int {
        switch page {
        case .profiles: model.store.profiles.count
        case .shortcuts: model.shortcuts.issueCount
        default: 0
        }
    }
}

private struct SidebarItem: View {
    let page: SectionPage
    let active: Bool
    let count: Int
    let onSelect: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Image(systemName: page.icon)
                    .font(.system(size: 15, weight: .medium)).frame(width: 19)
                Text(page.rawValue).font(.system(size: 13.5, weight: active ? .semibold : .medium))
                Spacer()
                if count > 0 {
                    Text("\(count)").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(page == .shortcuts ? Color.orange : Color.muted)
                }
            }
            .foregroundStyle(active ? Color.brand : Color.ink)
            .padding(.horizontal, 10).frame(height: 36)
            .background(active ? Color.highlight : hovered ? .primary.opacity(0.05) : .clear,
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct AccessSheet: View {
    @ObservedObject var model: Organizer
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                BrandMark()
                Text(model.trusted ? "Window access is on" : "Allow window control")
                    .font(.title2.bold())
            }
            Text("Mullion uses macOS Accessibility to read window titles and move and resize windows. You can use Clean up without this permission.")
            if !model.trusted {
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Open Privacy & Security → Accessibility.")
                    Text("2. Turn on the switch next to Mullion.")
                    Text("3. Return here. Mullion checks access automatically.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15).cardSurface()
                VStack(alignment: .leading, spacing: 6) {
                    Label("Already enabled?", systemImage: "arrow.clockwise")
                        .font(.headline).foregroundStyle(Color.brand)
                    Text("If the switch is on and you still see **Setup required**, try restarting your Mac and reopening Mullion. The sidebar will show **Access granted** once macOS confirms permission.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(fill: Color.highlight.opacity(0.6), stroke: Color.brand.opacity(0.18))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Missing from the list or still waiting? Check that Accessibility lists this copy of Mullion. An older build can have the same name.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Reveal Mullion in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.buttonStyle(.link)
                }.font(.callout)
            } else {
                Text("You can turn access off in System Settings → Privacy & Security → Accessibility.")
            }
            Text("Saved profiles include window titles. They stay on this Mac under your user account.")
                .font(.callout).foregroundStyle(Color.muted)
            HStack {
                Spacer()
                Button(model.trusted ? "Done" : "Later") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !model.trusted {
                    Button("Open System Settings") { model.openAccessibilitySettings() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(width: 455)
    }
}
