import AppKit
import Carbon.HIToolbox
import Combine

/// Carbon delivers only the registered combinations. No global keyboard event
/// tap or Input Monitoring permission is needed.
@MainActor
private final class GlobalHotKeys {
    private static let signature: OSType = 0x4D4C4C4E // MLLN
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 0
    private var registrations: [UInt32: (ShortcutCommand, EventHotKeyRef)] = [:]
    var onTrigger: ((ShortcutCommand) -> Void)?

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            let ignored = OSStatus(eventNotHandledErr)
            guard let context, let event else { return ignored }
            var hotKey = EventHotKeyID()
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey
            )
            guard result == noErr else { return ignored }
            // The application event target delivers callbacks on the main run loop.
            return MainActor.assumeIsolated {
                let server = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
                guard hotKey.signature == GlobalHotKeys.signature,
                      let (command, _) = server.registrations[hotKey.id] else { return ignored }
                server.onTrigger?(command)
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ stroke: ShortcutStroke, for command: ShortcutCommand) -> String? {
        installHandler()
        guard handler != nil else { return "Couldn’t start the shortcut service." }
        nextID &+= 1
        let hotKey = EventHotKeyID(signature: Self.signature, id: nextID)
        var reference: EventHotKeyRef?
        let result = RegisterEventHotKey(
            UInt32(stroke.code), stroke.modifiers, hotKey, GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &reference
        )
        guard result == noErr, let reference else {
            return result == eventHotKeyExistsErr
                ? "In use by macOS or another app."
                : "Unavailable on this Mac (\(result))."
        }
        registrations[nextID] = (command, reference)
        return nil
    }

    func clear() {
        for (_, reference) in registrations.values { UnregisterEventHotKey(reference) }
        registrations.removeAll()
    }

    deinit {
        for (_, reference) in registrations.values { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}

@MainActor
final class ShortcutManager: ObservableObject {
    private static let defaultsKey = "Mullion.shortcutOverrides.v1"
    private let defaults: UserDefaults
    private let globalKeys = GlobalHotKeys()
    private var started = false
    private var profileIDs: [UUID] = []
    private var monitor: Any?
    private var commands: [ShortcutCommand] { ShortcutCommand.available(profileIDs: profileIDs) }

    @Published private var bindings: ShortcutBindings
    @Published private var issues: [ShortcutCommand: String] = [:]
    @Published private(set) var recording: ShortcutCommand?
    @Published private(set) var recordingIssue: String?

    var onTrigger: ((ShortcutCommand) -> Void)?
    var issueCount: Int { issues.count }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        bindings = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(ShortcutBindings.self, from: $0) } ?? ShortcutBindings()
        globalKeys.onTrigger = { [weak self] command in self?.onTrigger?(command) }
    }

    func stroke(for command: ShortcutCommand) -> ShortcutStroke? { bindings[command] }
    func label(for command: ShortcutCommand) -> String? { bindings[command]?.label }
    func issue(for command: ShortcutCommand) -> String? { issues[command] }

    func start(profileIDs: [UUID]) {
        started = true
        self.profileIDs = profileIDs
        refresh()
    }

    func updateProfiles(_ ids: [UUID]) {
        guard ids != profileIDs else { return }
        let deleted = Set(profileIDs).subtracting(ids)
        if !deleted.isEmpty {
            for id in deleted { bindings[.profile(id)] = nil }
            persist()
        }
        profileIDs = ids
        refresh()
    }

    func resetAll() {
        bindings = ShortcutBindings()
        defaults.removeObject(forKey: Self.defaultsKey)
        refresh()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(bindings) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    private func refresh() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        recordingIssue = nil
        guard started else { return }
        globalKeys.clear()
        var failures: [ShortcutCommand: String] = [:]
        var used: [ShortcutStroke: ShortcutCommand] = [:]
        for command in commands {
            guard let stroke = bindings[command] else { continue }
            if !stroke.isValid {
                failures[command] = "Choose a modified key."
            } else if let other = used[stroke] {
                failures[command] = "Already assigned to \(other.shortcutName)."
            } else {
                used[stroke] = command
                failures[command] = globalKeys.register(stroke, for: command)
            }
        }
        issues = failures
    }

    func beginRecording(_ command: ShortcutCommand) {
        guard recording == nil else { return }
        // Suspend our own hotkeys so recording one never triggers its action.
        globalKeys.clear()
        recording = command
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil else { return event }
            if !event.isARepeat { self.handleKey(event) }
            return nil
        }
    }

    func cancelRecording(_ command: ShortcutCommand) {
        if recording == command { refresh() }
    }

    private func handleKey(_ event: NSEvent) {
        let stroke = ShortcutStroke(Int(event.keyCode), flags: event.modifierFlags)
        if stroke.modifiers == 0 {
            switch Int(event.keyCode) {
            case kVK_Escape: refresh(); return
            case kVK_Delete, kVK_ForwardDelete: assign(nil); return
            default: break
            }
        }
        assign(stroke)
    }

    func assign(_ stroke: ShortcutStroke?) {
        guard let command = recording else { return }
        if let stroke {
            guard stroke.isValid else {
                recordingIssue = "Include Control, Option, or Command."
                return
            }
            if let other = bindings.conflict(stroke, for: command, in: commands) {
                recordingIssue = "Already assigned to \(other.shortcutName)."
                return
            }
            // Check system conflicts before replacing a working shortcut.
            if started, let failure = globalKeys.register(stroke, for: command) {
                recordingIssue = failure
                return
            }
        }
        bindings[command] = stroke
        persist()
        refresh()
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}
