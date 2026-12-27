import AppKit
import Carbon.HIToolbox

/// A native status menu keeps focus in the user's app until a command is chosen.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private let model: Organizer
    private(set) var item: NSStatusItem?

    init(model: Organizer) { self.model = model }

    func install() {
        guard item == nil else { return }
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.autosaveName = "MullionMainMenu"
        let icon = BrandArtwork.image(size: 18, template: true)
        icon.accessibilityDescription = "Mullion"
        status.button?.image = icon
        status.button?.setAccessibilityLabel("Mullion")
        status.button?.toolTip = "Mullion — Snap windows, arrange your desktop and apply profiles"
        let menu = NSMenu(title: "Mullion")
        menu.delegate = self
        status.menu = menu
        status.isVisible = true
        item = status
    }

    enum Action: Equatable {
        case shortcut(ShortcutCommand), arrange(Arrangement), show(SectionPage)
        case access, save, showHidden, edges, quit
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let canMove = model.service.isTrusted
        let multiple = model.service.displays().count > 1

        @discardableResult
        func add(_ title: String, _ symbol: String?, _ action: Action, to parent: NSMenu? = nil) -> NSMenuItem {
            let item = (parent ?? menu).addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
            if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            if case .shortcut(let command) = action, model.shortcuts.issue(for: command) == nil,
               let stroke = model.shortcuts.stroke(for: command) {
                stroke.show(on: item)
            }
            return item
        }

        func submenu(_ name: String, _ symbol: String) -> NSMenu {
            let child = NSMenu(title: name)
            child.autoenablesItems = false
            let root = menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
            root.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            root.submenu = child
            return child
        }

        add("Show Mullion", "macwindow", .shortcut(.showOrganizer))
        if !canMove {
            add("Allow Window Control…", "lock.open.display", .access)
        }
        menu.addItem(.separator())
        add("Left Half", "rectangle.lefthalf.filled", .shortcut(.tile(.left)))
        add("Right Half", "rectangle.righthalf.filled", .shortcut(.tile(.right)))
        add("Maximize", "arrow.up.left.and.arrow.down.right", .shortcut(.tile(.maximize)))
        add("Restore", "arrow.uturn.backward", .shortcut(.tile(.restore)))

        let positions = submenu("More Positions", "rectangle.split.2x2")
        let quick: Set<TileAction> = [.left, .right, .maximize, .restore]
        for (group, actions) in TileAction.groups {
            positions.addItem(.sectionHeader(title: group))
            for action in actions where !quick.contains(action) {
                let entry = add(action.title, nil, .shortcut(.tile(action)), to: positions)
                if action == .previousDisplay || action == .nextDisplay { entry.isEnabled = multiple }
            }
        }
        menu.addItem(.separator())

        let arrange = submenu("Arrange All", "square.grid.2x2")
        for layout in Arrangement.allCases {
            add(layout.rawValue, layout.icon, layout == .grid ? .shortcut(.arrangeAll) : .arrange(layout), to: arrange)
        }
        if !model.undo.isEmpty { add("Undo Arrangement", "arrow.uturn.backward.circle", .shortcut(.undoArrangement)) }
        let profiles = submenu("Profiles", "square.stack")
        for profile in model.store.profiles {
            add(profile.name, nil, .shortcut(.profile(profile.id)), to: profiles)
        }
        if !model.store.profiles.isEmpty { profiles.addItem(.separator()) }
        add("Save Profile…", "plus", .save, to: profiles)
        add("Manage Profiles…", "square.stack", .show(.profiles), to: profiles)
        add("Hide Other Apps", "eye.slash", .shortcut(.hideOthers))
        if !model.cleanup.hiddenByMullion.isEmpty { add("Show Hidden Apps", "eye", .showHidden) }
        add("Clean Up…", "sparkles", .show(.cleanup))
        menu.addItem(.separator())
        let edge = add("Snap at Screen Edges", nil, .edges)
        edge.state = model.edgeSnapping ? .on : .off
        add("Settings…", "gearshape", .show(.settings))
        menu.addItem(.separator())
        add("Quit Mullion", "power", .quit).keyEquivalent = "q"
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? Action else { return }
        switch action {
        case .shortcut(let command): model.run(command)
        case .show(let page):
            model.page = page
            model.openOrganizer?()
        case .save:
            model.openOrganizer?()
            model.prepare(.create)
        case .arrange(let layout): model.arrange(layout)
        case .showHidden: model.cleanup.show(model.cleanup.hiddenByMullion)
        case .access: model.openAccessibilitySettings()
        case .edges:
            model.edgeSnapping.toggle()
            if model.edgeSnapping && !model.trusted {
                model.openOrganizer?()
                model.editor = .access
            }
        case .quit: NSApp.terminate(nil)
        }
    }
}

private extension ShortcutStroke {
    /// AppKit renders native key equivalents in a column, including modifier glyphs.
    func show(on item: NSMenuItem) {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        let key: String
        switch Int(code) {
        case kVK_LeftArrow: key = "\u{F702}"
        case kVK_RightArrow: key = "\u{F703}"
        case kVK_UpArrow: key = "\u{F700}"
        case kVK_DownArrow: key = "\u{F701}"
        case kVK_Return: key = "\r"
        case kVK_Delete: key = "\u{8}"
        case kVK_Space: key = " "
        case kVK_Tab: key = "\t"
        default:
            let name = label.drop(while: { "⌘⌥⌃⇧".contains($0) })
            guard name.count == 1 else {
                item.title += "    \(label)"
                return
            }
            key = name.lowercased()
        }
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = flags
    }
}
