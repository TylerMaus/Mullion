import SwiftUI

@main
struct InstallerApp: App {
    @NSApplicationDelegateAdaptor(InstallerDelegate.self) private var delegate

    var body: some Scene {
        Window("Install Mullion", id: "install") {
            InstallerView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class InstallerDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private struct InstallerView: View {
    private let installer = Installation.current
    @State private var state: Installation.State?
    @State private var message: String?
    @State private var opening = false
    @State private var confirmUpdate = false
    @Environment(\.colorScheme) private var scheme

    private var installed: Bool { state == .installed }
    private var title: String {
        switch state {
        case .new, .none: "Install Mullion"
        case .update: "Update Mullion"
        case .installed: "Mullion is installed"
        }
    }
    private var actionTitle: String {
        switch state {
        case .none: "Check Again"
        case .new: "Install for Me"
        case .update: "Update…"
        case .installed: "Open Mullion"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 86, height: 86)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 25, weight: .bold)).padding(.top, 5)
            Text(installed ? "You can eject the disk image after opening Mullion." :
                    "Arrange your Mac windows with shortcuts and saved layouts.")
                .foregroundStyle(.secondary).padding(.top, 6)
            VStack(alignment: .leading, spacing: 15) {
                if installed {
                    row("checkmark.circle", "Open the installed app", "You’ll find Mullion in your home folder under Applications.")
                    row("lock.open", "Allow window control", "In System Settings → Privacy & Security → Accessibility, turn on Mullion to move and resize windows.")
                    row("menubar.rectangle", "Look for the M at the top of your screen", "Click it to snap a window or reopen the organizer. Closing the window keeps the M in your menu bar.")
                } else {
                    row("folder", "Only for your Mac account", "Mullion goes in your home folder under Applications. No administrator password is needed to copy it.")
                    row("menubar.rectangle", "Use the M in your menu bar", "Open Mullion after installing. Click the M at the top of the screen to arrange windows from any app.")
                    row("lock.open", "You control access", "When you open Mullion, macOS will ask for Accessibility permission to move and resize windows.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(19)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 15))
            .padding(.top, 22)
            if let message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            }
            HStack {
                if installed {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([installer.destination]) }
                } else {
                    Button("Cancel") { NSApp.terminate(nil) }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button(actionTitle) {
                    switch state {
                    case .new: install()
                    case .update: confirmUpdate = true
                    case .installed: open()
                    case .none: inspect()
                    }
                }
                .buttonStyle(.borderedProminent).tint(.indigo)
                .keyboardShortcut(.defaultAction).disabled(opening)
            }
            .controlSize(.large).padding(.top, 22)
        }
        .frame(width: 438).padding(.horizontal, 30).padding(.top, 20).padding(.bottom, 26)
        .fixedSize()
        .onAppear { inspect() }
        .alert("Replace the installed copy of Mullion?", isPresented: $confirmUpdate) {
            Button("Cancel", role: .cancel) {}
            Button("Update Mullion") { install() }
        } message: {
            Text("This replaces Mullion.app in your personal Applications folder. Your profiles and shortcuts stay in place.")
        }
    }

    private func row(_ symbol: String, _ name: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                .foregroundStyle(scheme == .dark ? Color(red: 0.72, green: 0.68, blue: 1) : .indigo)
                .frame(width: 25, height: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).fontWeight(.semibold)
                Text(detail).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func inspect() {
        message = nil
        do { state = try installer.state() }
        catch { state = nil; message = error.localizedDescription }
    }

    private func install() {
        guard let state else { return }
        do {
            try installer.install(expected: state) {
                !NSRunningApplication.runningApplications(withBundleIdentifier: Installation.identifier).isEmpty
            }
            inspect()
        } catch { message = error.localizedDescription }
    }

    private func open() {
        opening = true
        NSWorkspace.shared.openApplication(at: installer.destination, configuration: .init()) { _, error in
            DispatchQueue.main.async {
                if let error {
                    opening = false
                    message = error.localizedDescription
                } else { NSApp.terminate(nil) }
            }
        }
    }
}
