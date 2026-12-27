import SwiftUI

struct ShortcutRecorder: View {
    @ObservedObject var manager: ShortcutManager
    let command: ShortcutCommand
    @State private var hovered = false

    private var isRecording: Binding<Bool> {
        Binding(
            get: { manager.recording == command },
            set: { presented in
                if !presented { manager.cancelRecording(command) }
            }
        )
    }

    var body: some View {
        let label = manager.label(for: command)
        let hasIssue = manager.issue(for: command) != nil
        let highlight = hovered || manager.recording == command
        let border = highlight ? Color.accentColor : Color.primary.opacity(0.14)
        Button {
            manager.beginRecording(command)
        } label: {
            HStack(spacing: 6) {
                if hasIssue {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text(label ?? "Record shortcut")
                    .font(label == nil ? .system(size: 12, weight: .medium) : .system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(label == nil ? .secondary : .primary)
            }
            .padding(.horizontal, 9)
            .frame(minWidth: 100, maxWidth: 148, minHeight: 28)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(hasIssue ? Color.orange.opacity(0.7) : border)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel("Edit shortcut for \(command.shortcutName)")
        .accessibilityValue(label ?? "Unassigned")
        .help(manager.issue(for: command) ?? "Click to change or clear this shortcut")
        .popover(isPresented: isRecording, arrowEdge: .leading) {
            recordingPanel
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    manager.cancelRecording(command)
                }
        }
        .onDisappear { manager.cancelRecording(command) }
    }

    private var recordingPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Press a shortcut", systemImage: "keyboard")
                .font(.headline)
            Text("Include ⌃ Control, ⌥ Option, or ⌘ Command. Press Esc to cancel or Delete to clear.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let issue = manager.recordingIssue {
                Text(issue)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if let original = command.defaultStroke {
                    Button("Reset") { manager.assign(original) }
                        .help("Restore \(original.label)")
                }
                if manager.label(for: command) != nil {
                    Button("Clear") { manager.assign(nil) }
                }
                Spacer()
                Button("Cancel") { manager.cancelRecording(command) }
            }
        }
        .frame(width: 248, alignment: .leading)
        .padding(16)
    }
}
