import SwiftUI
import ServiceManagement

struct ShortcutsView: View {
    @ObservedObject var model: Organizer
    @State private var reset = false
    @State private var query = ""

    private var groups: [(String, [ShortcutCommand])] {
        var values: [(String, [ShortcutCommand])] = [
            ("Desktop", [.showOrganizer, .arrangeAll, .undoArrangement, .hideOthers])
        ]
        values += TileAction.groups.map { ($0.0, $0.1.map(ShortcutCommand.tile)) }
        values.append(("Profiles", model.store.profiles.map { .profile($0.id) }))
        return values.map { name, commands in
            (name, commands.filter { command in
                query.isEmpty || name.localizedCaseInsensitiveContains(query)
                    || title(command).localizedCaseInsensitiveContains(query)
            })
        }.filter { !$0.1.isEmpty }
    }

    private func title(_ command: ShortcutCommand) -> String {
        if case .profile(let id) = command {
            return model.store.profiles.first { $0.id == id }?.name ?? "Profile"
        }
        return command.shortcutName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Heading(title: SectionPage.shortcuts.rawValue) {
                TextField("Search actions", text: $query)
                    .textFieldStyle(.roundedBorder).frame(width: 170)
                Button("Reset all…") { reset = true }.buttonStyle(ActionStyle())
            }
            Text("Click a shortcut to change or clear it. Shortcuts work while Mullion is running.")
                .foregroundStyle(Color.muted)
            if model.shortcuts.issueCount > 0 {
                Label("Some shortcuts are unavailable. Choose a different combination for each warning.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    if groups.isEmpty { Text("No matching actions.").foregroundStyle(Color.muted) }
                    ForEach(groups, id: \.0) { group, commands in
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(group)
                            VStack(spacing: 0) {
                                ForEach(commands, id: \.self) { command in
                                    HStack(spacing: 12) {
                                        if case .tile(let action) = command {
                                            TileGlyph(action: action).frame(width: 28, height: 22)
                                        }
                                        Text(title(command)).lineLimit(1)
                                        Spacer()
                                        if let message = model.shortcuts.issue(for: command) {
                                            Text(message).font(.callout).foregroundStyle(.orange)
                                        }
                                        ShortcutRecorder(manager: model.shortcuts, command: command)
                                    }
                                    .padding(.horizontal, 15).frame(minHeight: 45)
                                    if command != commands.last { Divider().padding(.leading, 15) }
                                }
                            }
                            .cardSurface()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .alert("Reset all shortcuts?", isPresented: $reset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset all", role: .destructive) { model.shortcuts.resetAll() }
        } message: {
            Text("This restores the default keys and clears custom shortcuts, including profile shortcuts.")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: Organizer
    @State private var loginStatus = SMAppService.mainApp.status

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Heading(title: SectionPage.settings.rawValue) { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle("Menu bar")
                    setting("Open at login", "Keep the M in your menu bar after you sign in. Close the organizer window anytime to leave Mullion running.") {
                        if loginStatus == .requiresApproval {
                            Button("Review Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        } else {
                            Toggle("Open at login", isOn: Binding(
                                get: { loginStatus == .enabled },
                                set: changeLogin
                            ))
                            .labelsHidden().toggleStyle(.switch)
                        }
                    }
                    .cardSurface()
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                        loginStatus = SMAppService.mainApp.status
                    }
                    SectionTitle("Windows")
                    VStack(spacing: 0) {
                        setting("Snap at screen edges", "Drag to a side or bottom edge for a half, a corner for a quarter, or the top to maximize. Hold Option to bypass.") {
                            Toggle("Snap at screen edges", isOn: $model.edgeSnapping)
                                .labelsHidden().toggleStyle(.switch)
                        }
                        Divider()
                        setting("Window gap", "Space around snapped windows and between tiles.") {
                            GapPicker(model: model)
                        }
                        Divider()
                        setting("Hide organizer after arranging", "Return to your windows after snapping or applying a layout. Reopen Mullion from the menu bar.") {
                            Toggle("Hide organizer", isOn: $model.dismissAfterAction)
                                .labelsHidden().toggleStyle(.switch)
                        }
                    }.cardSurface()
                    if model.edgeSnapping {
                        Text("If macOS also tiles your windows, turn off its edge tiling in System Settings → Desktop & Dock → Windows.")
                            .foregroundStyle(Color.muted).font(.callout)
                    }
                    SectionTitle("Privacy")
                    VStack(spacing: 0) {
                        setting("Accessibility", model.trusted ? "Mullion can move and resize windows." : "Allow access to move and resize windows.") {
                            VStack(spacing: 6) {
                                Button(model.trusted ? "Details" : "Set up…") { model.editor = .access }
                                if !model.trusted {
                                    Button("Already enabled?") { model.prepare(.access) }
                                        .buttonStyle(.link).font(.callout)
                                }
                            }
                        }
                        Divider()
                        setting("Local profiles", "Window titles, app identifiers and layouts are stored under your macOS account. No analytics or cloud service.") {
                            Button("Show in Finder") {
                                let url = URL.applicationSupportDirectory.appending(path: "Mullion/profiles.json")
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                            .disabled(model.store.profiles.isEmpty)
                        }
                    }.cardSurface()
                    HStack {
                        BrandMark()
                        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
                        Text("Mullion \(version)").fontWeight(.medium)
                        Spacer()
                        if let url = Bundle.main.url(forResource: "LICENSE", withExtension: "txt") {
                            Button("BSD 2-Clause License") { NSWorkspace.shared.open(url) }
                                .buttonStyle(.link)
                        }
                    }.padding(.top, 6)
                }
            }
        }
    }

    private func changeLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            model.inform("Couldn’t update Login Items. \(error.localizedDescription)", warning: true)
        }
        loginStatus = SMAppService.mainApp.status
    }

    private func setting<Control: View>(_ title: String, _ text: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                Text(text).font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            control()
        }
        .padding(16)
    }
}
