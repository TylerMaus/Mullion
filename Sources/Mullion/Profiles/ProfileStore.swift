import Combine
import Foundation

enum ProfileError: LocalizedError {
    case emptyName, duplicateName, noWindows, invalidGeometry, missingProfile
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .emptyName: "Enter a name for this profile."
        case .duplicateName: "A profile with this name already exists."
        case .noWindows: "Select at least one window to save."
        case .invalidGeometry: "A window or display changed. Refresh the window list and try again."
        case .missingProfile: "This profile no longer exists."
        case .unreadable(let message): message
        }
    }
}

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [WorkspaceProfile] = []
    private(set) var loadError: String?
    private let fileURL: URL

    private struct Archive: Codable {
        let version: Int
        let profiles: [WorkspaceProfile]
    }

    convenience init() {
        self.init(fileURL: URL.applicationSupportDirectory
            .appending(path: "Mullion", directoryHint: .isDirectory)
            .appending(path: "profiles.json"))
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        do {
            let data = try Data(contentsOf: fileURL)
            let archive = try JSONDecoder().decode(Archive.self, from: data)
            guard archive.version == 1 else {
                loadError = "This version of Mullion can’t open the profiles in \(fileURL.path)."
                return
            }
            guard Set(archive.profiles.map(\.id)).count == archive.profiles.count,
                  archive.profiles.allSatisfy(\.isValid) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            profiles = archive.profiles
        } catch CocoaError.fileReadNoSuchFile {
            // The first write will create the directory and file.
        } catch {
            loadError = "Couldn’t load profiles from \(fileURL.path). \(error.localizedDescription)"
        }
    }

    @discardableResult
    func save(id: UUID? = nil, name: String, windows: [DesktopWindow], displays: [DisplayInfo]) throws -> WorkspaceProfile {
        let name = try checkedName(name, excluding: id)
        guard !windows.isEmpty else { throw ProfileError.noWindows }
        let saved = try windows.map { try SavedWindow(window: $0, displays: displays) }
        let profile = WorkspaceProfile(id: id ?? UUID(), name: name, updatedAt: Date(), windows: saved)
        var next = profiles
        if let id { next.remove(at: try index(of: id)) }
        next.insert(profile, at: 0)
        try write(next)
        return profile
    }

    func rename(id: UUID, name: String) throws {
        var next = profiles
        var profile = next.remove(at: try index(of: id))
        profile.name = try checkedName(name, excluding: id)
        profile.updatedAt = Date()
        next.insert(profile, at: 0)
        try write(next)
    }

    func delete(id: UUID) throws {
        var next = profiles
        next.remove(at: try index(of: id))
        try write(next)
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { throw ProfileError.missingProfile }
        return index
    }

    private func checkedName(_ raw: String, excluding id: UUID?) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ProfileError.emptyName }
        guard !profiles.contains(where: {
            $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else { throw ProfileError.duplicateName }
        return name
    }

    private func write(_ next: [WorkspaceProfile]) throws {
        // Never replace an unreadable or newer file with an empty archive.
        if let loadError { throw ProfileError.unreadable(loadError) }
        let data = try JSONEncoder().encode(Archive(version: 1, profiles: next))
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try data.write(to: fileURL, options: .atomic)
        profiles = next
    }
}
