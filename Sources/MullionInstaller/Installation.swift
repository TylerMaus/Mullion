import Foundation
import Security

/// A per-user install. The app and its preferences have separate locations.
struct Installation {
    static let identifier = "app.mullion.desktop"
    let source: URL
    let applications: URL
    var destination: URL { applications.appendingPathComponent("Mullion.app", isDirectory: true) }

    static var current: Installation {
        Installation(
            source: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Mullion.app"),
            applications: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        )
    }

    enum State: Equatable { case new, update, installed }

    enum Problem: LocalizedError {
        case damaged, occupied, changed, running

        var errorDescription: String? {
            switch self {
            case .damaged: "The copy of Mullion in this installer is incomplete. Download a fresh disk image and try again."
            case .occupied: "Something else is named Mullion.app in your Applications folder. Move it aside in Finder before installing."
            case .changed: "The destination changed. Reopen the installer to review it."
            case .running: "Mullion is running. Click its M in the menu bar, choose Quit Mullion, then try again."
            }
        }
    }

    private let files = FileManager.default

    private func isMullion(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink != true,
              let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Self.identifier,
              info["CFBundleExecutable"] as? String == "Mullion" else { return false }
        return files.isExecutableFile(atPath: url.appendingPathComponent("Contents/MacOS/Mullion").path)
    }

    func state() throws -> State {
        guard isMullion(source) else { throw Problem.damaged }
        guard files.fileExists(atPath: destination.path) else { return .new }
        guard isMullion(destination) else { throw Problem.occupied }
        return files.contentsEqual(atPath: source.path, andPath: destination.path) ? .installed : .update
    }

    private func verify(_ app: URL) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil) == errSecSuccess
        else { throw Problem.damaged }
    }

    func install(expected: State, isRunning: () -> Bool) throws {
        let actual = try state()
        guard actual == expected else { throw Problem.changed }
        guard actual != .installed else { return }
        guard !isRunning() else { throw Problem.running }
        try verify(source)
        try files.createDirectory(at: applications, withIntermediateDirectories: true)
        let staging = applications.appendingPathComponent(".mullion-install-\(UUID().uuidString)")
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        let copy = staging.appendingPathComponent("Mullion.app")
        try files.copyItem(at: source, to: copy)
        try verify(copy)
        guard try state() == actual else { throw Problem.changed }
        if actual == .update {
            guard !isRunning() else { throw Problem.running }
            _ = try files.replaceItemAt(destination, withItemAt: copy, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: copy, to: destination)
        }
    }
}
