import SwiftUI

struct ProfilesView: View {
    @ObservedObject var model: Organizer
    @State private var deleting: WorkspaceProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Heading(title: SectionPage.profiles.rawValue) {
                Button { model.prepare(.create) } label: {
                    Label("Save profile", systemImage: "plus")
                }.buttonStyle(ActionStyle(primary: true))
                    .disabled(model.store.loadError != nil)
            }

            if let error = model.store.loadError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.muted).textSelection(.enabled)
            } else if model.store.profiles.isEmpty {
                VStack(spacing: 14) {
                    HStack(spacing: -15) {
                        ForEach([TileAction.left, .topRight, .bottomRight]) { action in
                            TileGlyph(action: action)
                                .frame(width: 56, height: 40).padding(13)
                                .cardSurface()
                                .rotationEffect(.degrees(action == .left ? -9 : action == .topRight ? 0 : 9))
                        }
                    }.padding(.bottom, 6)
                    Text("Save your first layout").font(.title2.bold())
                    Text("Arrange the windows on this desktop, then choose which ones to save. Apply a profile to put open windows back in place.")
                        .multilineTextAlignment(.center).foregroundStyle(Color.muted)
                        .frame(width: 345).lineSpacing(3)
                    Button("Save current layout") { model.prepare(.create) }
                        .buttonStyle(ActionStyle(primary: true)).padding(.top, 5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Apply a layout to open windows on this desktop. Expand a profile to see its windows.")
                    .foregroundStyle(Color.muted)
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(model.store.profiles) { profile in
                            ProfileCard(model: model, profile: profile) { deleting = profile }
                        }
                    }
                }
            }
        }
        .alert("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { profile in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                do { try model.store.delete(id: profile.id) }
                catch { model.inform(error.localizedDescription, warning: true) }
            }
        } message: { _ in
            Text("This removes the saved layout and its shortcut. Your windows will stay where they are.")
        }
    }
}

private struct ProfileCard: View {
    @ObservedObject var model: Organizer
    let profile: WorkspaceProfile
    let delete: () -> Void
    @State private var expanded = false

    private var displays: [UInt32] {
        Array(Set(profile.windows.map(\.displayID))).sorted()
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .foregroundStyle(Color.muted).font(.caption.weight(.semibold)).frame(width: 10)
                        MiniLayout(windows: profile.windows.filter { $0.displayID == displays.first })
                        VStack(alignment: .leading, spacing: 5) {
                            Text(profile.name).font(.system(size: 15, weight: .semibold))
                            let count = profile.windows.count
                            Text("\(count) \(count == 1 ? "window" : "windows")  ·  \(displays.count) \(displays.count == 1 ? "display" : "displays")")
                                .font(.callout).foregroundStyle(Color.muted)
                        }.lineLimit(1)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show or hide saved windows")
                if let shortcut = model.shortcuts.label(for: .profile(profile.id)) {
                    Text(shortcut).foregroundStyle(Color.muted)
                }
                Button("Apply") { model.apply(profile) }.buttonStyle(ActionStyle())
                Menu {
                    Button("Rename…") { model.prepare(.rename(profile)) }
                    Button("Update from desktop…") { model.prepare(.replace(profile)) }
                    Divider()
                    Button("Delete…", role: .destructive, action: delete)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 17))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 24).accessibilityLabel("Options for \(profile.name)")
            }
            if expanded {
                Divider()
                ForEach(Array(profile.windows.enumerated()), id: \.offset) { _, window in
                    HStack(spacing: 10) {
                        AppIcon(bundleID: window.bundleID, size: 23)
                        Text(window.appName).fontWeight(.medium)
                        Text(window.title).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if displays.count > 1, let index = displays.firstIndex(of: window.displayID) {
                            Text("Display \(index + 1)").foregroundStyle(Color.muted)
                        }
                    }
                }
                Divider()
                HStack {
                    Text("Updated \(profile.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(Color.muted).font(.callout)
                    Spacer()
                    Text("Apply shortcut").foregroundStyle(Color.muted).font(.callout)
                    ShortcutRecorder(manager: model.shortcuts, command: .profile(profile.id))
                }
            }
        }
        .padding(16).cardSurface()
    }
}

private struct MiniLayout: View {
    let windows: [SavedWindow]
    var body: some View {
        Canvas { context, size in
            for window in windows.reversed() {
                let rect = window.normalizedFrame
                    .applying(CGAffineTransform(scaleX: size.width, y: size.height))
                    .intersection(CGRect(origin: .zero, size: size))
                guard rect.width >= 3 && rect.height >= 3 else { continue }
                let path = Path(roundedRect: rect.insetBy(dx: 1.3, dy: 1.3), cornerRadius: 2)
                context.fill(path, with: .color(.highlight))
                context.stroke(path, with: .color(.brand), lineWidth: 1)
            }
        }
        .padding(3).frame(width: 75, height: 48)
        .cardSurface(radius: 6, fill: .canvas)
    }
}

struct ProfileEditor: View {
    @ObservedObject var model: Organizer
    let action: EditorAction
    @State private var name = ""
    @State private var selected = Set<String>()
    @State private var error: String?
    @FocusState private var editing: Bool
    @Environment(\.dismiss) var dismiss

    private var rename: Bool {
        if case .rename = action { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(action.id).font(.title2.bold())
            TextField("Profile name", text: $name).textFieldStyle(.roundedBorder)
                .controlSize(.large).focused($editing)
            if !rename {
                if case .replace = action {
                    Text("Updating replaces the saved windows with the selection below.")
                        .foregroundStyle(Color.muted)
                }
                HStack {
                    SectionTitle("Windows on this desktop")
                    Spacer()
                    Button(selected.count == model.windows.count ? "Deselect all" : "Select all") {
                        selected = selected.count == model.windows.count ? [] : Set(model.windows.map(\.id))
                    }.buttonStyle(.link).disabled(model.windows.isEmpty)
                    RefreshButton {
                        model.refreshWindows(keepingSelection: true)
                        selected.formIntersection(model.windows.map(\.id))
                    }
                }
                windowList
                Text("Mullion saves window titles and positions locally. Applying a profile rearranges open windows. It won’t reopen documents or browser tabs.")
                    .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(action.id) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled((!rename && selected.isEmpty) || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 490)
        .onAppear {
            switch action {
            case .rename(let profile): name = profile.name
            case .replace(let profile):
                name = profile.name
                let matches = profile.placements(windows: model.windows, displays: model.displays)
                selected = Set(matches.map(\.windowID))
            default: selected = Set(model.windows.map(\.id))
            }
            editing = true
        }
    }

    private var windowList: some View {
        ScrollView {
            if model.windows.isEmpty {
                Text("Open a regular window on this desktop and refresh.")
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(model.windows) { window in
                        Toggle(isOn: Binding(get: { selected.contains(window.id) }, set: { value in
                            if value { selected.insert(window.id) } else { selected.remove(window.id) }
                        })) {
                            HStack(spacing: 8) {
                                AppIcon(bundleID: window.bundleID, size: 26)
                                Text(window.appName).fontWeight(.medium)
                                Text(window.title).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted)
                            }
                        }
                    }
                }
            }
        }
        .padding(12).frame(height: min(225, max(78, CGFloat(model.windows.count * 36 + 18))))
        .cardSurface()
    }

    private func save() {
        do {
            switch action {
            case .rename(let profile):
                try model.store.rename(id: profile.id, name: name)
            case .create, .replace:
                var id: UUID?
                if case .replace(let profile) = action { id = profile.id }
                try model.store.save(id: id, name: name, windows: model.windows.filter { selected.contains($0.id) },
                                     displays: model.displays)
            case .access: return
            }
            dismiss()
            model.inform("Saved “\(name)”.")
        } catch { self.error = error.localizedDescription }
    }
}
