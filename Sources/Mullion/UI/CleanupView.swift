import SwiftUI

struct CleanupView: View {
    @ObservedObject var model: Organizer
    @ObservedObject var cleanup: AppCleanup
    @State private var selection = Set<AnyHashable>()
    @State private var quitting = [AppEntry]()
    @State private var search = ""

    private var visible: [AppEntry] {
        cleanup.apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var selected: [AppEntry] {
        visible.filter { selection.contains($0.app.identity) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Heading(title: SectionPage.cleanup.rawValue) {
                if !cleanup.hiddenByMullion.isEmpty {
                    Button("Show hidden (\(cleanup.hiddenByMullion.count))") {
                        cleanup.show(cleanup.hiddenByMullion)
                    }.buttonStyle(ActionStyle()).help("Show the apps that Mullion hid")
                }
                RefreshButton { cleanup.refresh() }
            }
            HStack(spacing: 14) {
                Image(systemName: "moon.stars").font(.title2).foregroundStyle(Color.brand)
                Text("Keep visible").fontWeight(.medium)
                Picker("Keep visible", selection: $cleanup.keep) {
                    Text("Choose an app").tag(nil as pid_t?)
                    ForEach(cleanup.apps.filter { !$0.hidden }) { entry in
                        Text(entry.name).tag(Optional(entry.id))
                    }
                }
                .labelsHidden().frame(maxWidth: 205)
                Spacer()
                Button("Hide others") { model.run(.hideOthers) }
                    .buttonStyle(ActionStyle(primary: true))
                    .disabled(cleanup.keep == nil)
            }
            .padding(.horizontal, 16).frame(height: 65).cardSurface()
            HStack {
                SectionTitle("Running apps")
                Text("\(visible.count)").foregroundStyle(Color.muted)
                Spacer()
                TextField("Search apps", text: $search).textFieldStyle(.roundedBorder)
                    .frame(width: 175)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(visible) { entry in
                        appRow(entry)
                        if entry.id != visible.last?.id { Divider().padding(.leading, 48) }
                    }
                    if visible.isEmpty {
                        Text(search.isEmpty ? "No other apps are running." : "No apps match this search.")
                            .foregroundStyle(Color.muted).padding(30)
                    }
                }.cardSurface()
            }
            HStack {
                Text("\(selected.count) selected").foregroundStyle(Color.muted)
                if !selection.isEmpty {
                    Button("Clear") { selection.removeAll() }.buttonStyle(.link)
                }
                Spacer()
                Button("Hide selected") {
                    model.inform(cleanup.hide(selected))
                    selection.removeAll()
                }
                .buttonStyle(ActionStyle()).disabled(!selected.contains { !$0.hidden })
                Button("Quit selected…") { quitting = selected.filter(\.canQuit) }
                    .buttonStyle(ActionStyle()).disabled(!selected.contains(where: \.canQuit))
                    .help("Review selected apps before quitting. Finder is always excluded.")
            }
        }
        .onAppear { cleanup.refresh() }
        .onChange(of: search) { selection.removeAll() }
        .onChange(of: cleanup.apps.map(\.id)) { selection.formIntersection(cleanup.apps.map(\.app.identity)) }
        .alert("Quit \(quitting.count == 1 ? quitting.first?.name ?? "app" : "\(quitting.count) apps")?",
               isPresented: Binding(get: { !quitting.isEmpty }, set: { if !$0 { quitting = [] } }),
               presenting: quitting) { targets in
            Button("Cancel", role: .cancel) {}
            Button("Quit", role: .destructive) {
                model.inform(cleanup.requestQuit(targets))
                selection.removeAll()
            }
        } message: { targets in
            Text("\(targets.map(\.name).joined(separator: ", "))\n\nApps can ask you to save changes or cancel quitting. Mullion never force quits an app.")
        }
    }

    private func appRow(_ entry: AppEntry) -> some View {
        HStack(spacing: 12) {
            Toggle(isOn: Binding(
                get: { selection.contains(entry.app.identity) },
                set: { value in
                    if value { selection.insert(entry.app.identity) } else { selection.remove(entry.app.identity) }
                })) {
                    HStack(spacing: 10) {
                        if let icon = entry.app.icon {
                            Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                        }
                        Text(entry.name).fontWeight(.medium).lineLimit(1)
                    }
                }
            if entry.hidden { Text("Hidden").font(.callout).foregroundStyle(Color.muted) }
            Spacer()
            Button(entry.hidden ? "Show" : "Hide") {
                if entry.hidden { cleanup.show([entry.app]) }
                else { model.inform(cleanup.hide([entry])) }
            }
            .buttonStyle(.link).frame(width: 62)
            Button("Quit…") { quitting = [entry] }
                .disabled(!entry.canQuit).frame(width: 62)
                .help(entry.canQuit ? "Ask \(entry.name) to quit" : "Finder can be hidden")
        }.padding(.horizontal, 16).frame(height: 51)
    }
}
