import CryptoKit
import Foundation

struct TransferProgress: Sendable {
    let tracks: Int
    let playlists: Int
    var processedTracks = 0
    var processedPlaylists = 0

    var completed: Double { Double(processedTracks + processedPlaylists) }
    var total: Double { Double(tracks + playlists) }
}

enum PlayerTransfer: String, CaseIterable, Identifiable {
    case rockbox = "iPod Rockbox"
    case android = "Android USB"
    case removable = "Clé USB / SD"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .rockbox: "ipod"
        case .android: "cable.connector"
        case .removable: "externaldrive"
        }
    }

    func directory(on volume: URL) -> URL {
        if self == .rockbox {
            return volume.appendingPathComponent("Playlists iPod", isDirectory: true)
        }
        let existingWalkmanFolder = volume.appendingPathComponent("Music/Playlists Walkman", isDirectory: true)
        if (try? existingWalkmanFolder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return existingWalkmanFolder
        }
        return volume.appendingPathComponent("Music/PommePlaylists", isDirectory: true)
    }

    func canWrite(to volume: URL) -> Bool {
        let keys: Set<URLResourceKey> = [
            .isVolumeKey, .volumeIsInternalKey, .volumeIsReadOnlyKey, .volumeIsLocalKey,
            .volumeIsRemovableKey, .volumeIsEjectableKey
        ]
        guard let values = try? volume.resourceValues(forKeys: keys),
              values.isVolume == true, values.volumeIsReadOnly == false,
              values.volumeIsInternal != true,
              values.volumeIsInternal == false || values.volumeIsRemovable == true || values.volumeIsEjectable == true else {
            return false
        }
        switch self {
        case .rockbox:
            let marker = volume.appendingPathComponent(".rockbox/rockbox.ipod")
            return (try? marker.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        case .android:
            return false
        case .removable:
            return values.volumeIsLocal == true
        }
    }

    func mountedDestinations() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsRemovableKey, .volumeIsEjectableKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) ?? []
        return volumes.filter { volume in
            guard canWrite(to: volume) else { return false }
            if self == .rockbox { return true }
            guard let values = try? volume.resourceValues(forKeys: Set(keys)) else { return false }
            return values.volumeIsRemovable == true || values.volumeIsEjectable == true
        }
    }

    static func trackPath(_ track: Track, source: URL, values: URLResourceValues) -> String {
        let identity = [track.key, source.path, String(values.fileSize ?? 0),
                        String(values.contentModificationDate?.timeIntervalSince1970 ?? 0)].joined(separator: "\u{0}")
        let hash = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return "Audio/\(hash).\(source.pathExtension.lowercased())"
    }

    func bytesToCopy(_ size: Int, path: String, volume: URL) -> Int64 {
        let destination = directory(on: volume).appendingPathComponent(path)
        let values = try? destination.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        return values?.isRegularFile == true && values?.fileSize == size ? 0 : Int64(size)
    }

    func copy(library: Library, selected: Set<Int>, budget: Int64,
                     excluded: Set<String>, priority: Priority, minimumPlays: Int = 0, to volume: URL,
                     progress: (TransferProgress) -> Void = { _ in }) throws -> (Plan, URL) {
        guard canWrite(to: volume) else { throw CocoaError(.fileNoSuchFile) }
        let directory = directory(on: volume)
        let audio = directory.appendingPathComponent("Audio", isDirectory: true)
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        let fileManager = FileManager.default
        var existing: [String: UInt64] = [:]
        if fileManager.fileExists(atPath: audio.path) {
            for file in try fileManager.contentsOfDirectory(at: audio, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) {
                let values = try file.resourceValues(forKeys: keys)
                if values.isRegularFile == true, let size = values.fileSize {
                    existing[file.lastPathComponent] = UInt64(size)
                }
            }
        }
        var index = TransferAudio.Index(existing: existing)
        let plan = library.selection(selected, excluded: excluded, budget: budget, priority: priority, minimumPlays: minimumPlays) { track, source, values, size in
            index.prepare(track, source: source, values: values, size: size)
        }
        if self == .removable || !plan.ids.isEmpty {
            try write(library: library, selected: selected, plan: plan, to: directory, progress: progress)
        }
        return (plan, directory)
    }

    private func write(library: Library, selected: Set<Int>, plan: Plan, to directory: URL,
                       progress: (TransferProgress) -> Void) throws {
        let playlists = library.playlists.filter { selected.contains($0.id) }
        var update = TransferProgress(tracks: plan.audio.count, playlists: playlists.count)
        progress(update)
        let files = FileManager.default
        let audio = directory.appendingPathComponent("Audio", isDirectory: true)
        try files.createDirectory(at: audio, withIntermediateDirectories: true)
        var handled = Set<String>()
        for id in plan.audio.keys.sorted() {
            guard let item = plan.audio[id] else { continue }
            if !item.alreadyPresent && handled.insert(item.path).inserted {
                let temporary = audio.appendingPathComponent(".transfer-\(UUID().uuidString).tmp")
                defer { try? files.removeItem(at: temporary) }
                try files.copyItem(at: item.source, to: temporary)
                let destination = directory.appendingPathComponent(item.path)
                if files.fileExists(atPath: destination.path) {
                    _ = try files.replaceItemAt(destination, withItemAt: temporary)
                } else {
                    try files.moveItem(at: temporary, to: destination)
                }
            }
            update.processedTracks += 1
            progress(update)
        }
        let names = try files.contentsOfDirectory(atPath: directory.path)
        for playlist in playlists {
            let entries = TransferAudio.entries(library.includedIDs(playlist, plan: plan), from: plan)
            let name = Self.playlistName(playlist, extension: self == .rockbox ? "m3u8" : "m3u", existing: names)
            let destination = directory.appendingPathComponent(name)
            if !entries.isEmpty || files.fileExists(atPath: destination.path) {
                let contents = "#EXTM3U\n" + entries.joined(separator: "\n") + "\n"
                try Data(contents.utf8).write(to: destination, options: .atomic)
            }
            update.processedPlaylists += 1
            progress(update)
        }
    }

    static func playlistKey(_ playlist: Playlist, bytes: Int = 6) -> String {
        SHA256.hash(data: Data(playlist.key.utf8)).prefix(bytes)
            .map { String(format: "%02x", $0) }.joined()
    }

    static func playlistName(_ playlist: Playlist, extension fileExtension: String, existing: [String] = []) -> String {
        let suffix = " - \(playlistKey(playlist)).\(fileExtension)"
        return existing.sorted().first { $0.hasSuffix(suffix) } ?? sanitized(playlist.name) + suffix
    }

    static func sanitized(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "<>:\"/\\|?*").union(.controlCharacters)
        let clean = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return clean.isEmpty ? "Playlist" : String(clean.prefix(55))
    }
}
