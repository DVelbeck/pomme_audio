import Foundation
import iTunesLibrary

extension Library {
    static func readFromMusic() throws -> Library {
        do {
            return try readNativeMusicLibrary()
        } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == 7011 {
            return try readThroughMusicAutomation()
        }
    }

    private static func readNativeMusicLibrary() throws -> Library {
        let source = try ITLibrary(apiVersion: "1.0")
        var tracks: [Int: Track] = [:]
        var trackIDs: [NSNumber: Int] = [:]
        var playlists: [Playlist] = []

        for playlist in source.allPlaylists where playlist.isVisible && !playlist.isPrimary && playlist.kind != .folder {
            let items = playlist.items.filter { $0.mediaKind == .kindSong }
            guard !items.isEmpty else { continue }
            let ids = items.map { item -> Int in
                if let id = trackIDs[item.persistentID] { return id }

                let id = tracks.count + 1
                trackIDs[item.persistentID] = id
                var metadata: [String: Any] = [
                    "Track ID": id,
                    "Persistent ID": String(format: "%016llX", item.persistentID.uint64Value),
                    "Name": item.title,
                    "Protected": item.isDRMProtected,
                    "Disabled": item.isUserDisabled,
                    "Play Count": Int(clamping: item.playCount),
                    "Total Time": item.totalTime,
                    "Size": item.fileSize
                ]
                metadata["Artist"] = item.artist?.name
                metadata["Album"] = item.album.title
                metadata["Kind"] = item.kind
                metadata["Play Date UTC"] = item.lastPlayedDate
                if let url = item.location, url.isFileURL {
                    metadata["Track Type"] = "File"
                    metadata["Location"] = url.absoluteString
                }
                tracks[id] = Track(id: id, metadata: metadata)
                return id
            }
            playlists.append(Playlist(id: playlists.count, name: playlist.name, ids: ids,
                                      key: String(format: "%016llX", playlist.persistentID.uint64Value)))
        }
        var metadata: [String: Any] = [
            "Major Version": 1,
            "Minor Version": 1,
            "Application Version": source.applicationVersion
        ]
        metadata["Music Folder"] = source.mediaFolderLocation?.absoluteString
        return Library(tracks: tracks, playlists: playlists, metadata: metadata)
    }
}

struct MusicAutomationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

extension Library {
    private struct AutomatedLibrary: Decodable {
        struct Song: Decodable {
            let name: String
            let artist: String?
            let kind: String?
            let playCount: Int?
            let lastPlayed: Date?
            let disliked: Bool?
            let disabled: Bool?
            let path: String?
        }

        struct List: Decodable {
            let key: String
            let name: String
            let tracks: [String]
        }

        let version: String
        let tracks: [String: Song]
        let playlists: [List]
    }

    private static func readThroughMusicAutomation() throws -> Library {
        guard let resource = Bundle.main.url(forResource: "ReadMusic", withExtension: "js") else {
            throw MusicAutomationError("Le script de lecture de Musique est absent de l’application.")
        }
        let output: CommandRunner.Output
        do {
            output = try CommandRunner.run(URL(fileURLWithPath: "/usr/bin/osascript"),
                                           ["-l", "JavaScript", resource.path])
        } catch {
            throw MusicAutomationError("Impossible de lancer la lecture dans Musique. \(error.localizedDescription)")
        }
        guard output.status == 0 else {
            let details = String(decoding: output.diagnostics, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if details.contains("-1743") {
                throw MusicAutomationError("Autorise PommeAudio à contrôler Musique dans Réglages Système → Confidentialité et sécurité → Automatisation.")
            }
            throw MusicAutomationError("Impossible de lire les playlists via Musique. \(details)")
        }
        return try decodeMusicAutomation(output.standard)
    }

    static func decodeMusicAutomation(_ data: Data) throws -> Library {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { value in
            let container = try value.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = Date.ISO8601FormatStyle(includingFractionalSeconds: true).parseIfValid(text)
                ?? ISO8601DateFormatter().date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Date Musique invalide")
            }
            return date
        }
        let source = try decoder.decode(AutomatedLibrary.self, from: data)
        var tracks: [Int: Track] = [:]
        var ids: [String: Int] = [:]
        for (index, key) in source.tracks.keys.sorted().enumerated() {
            guard let song = source.tracks[key] else { continue }
            let id = index + 1
            ids[key] = id
            var metadata: [String: Any] = ["Track ID": id, "Persistent ID": key, "Name": song.name]
            metadata["Artist"] = song.artist
            metadata["Kind"] = song.kind
            metadata["Play Count"] = song.playCount
            metadata["Play Date UTC"] = song.lastPlayed
            metadata["Disliked"] = song.disliked
            metadata["Disabled"] = song.disabled
            if let path = song.path, path.hasPrefix("/") {
                metadata["Track Type"] = "File"
                metadata["Location"] = URL(fileURLWithPath: path).absoluteString
            }
            tracks[id] = Track(id: id, metadata: metadata)
        }
        let playlists = source.playlists.enumerated().map { index, list in
            Playlist(id: index, name: list.name, ids: list.tracks.compactMap { ids[$0] }, key: list.key)
        }
        return Library(tracks: tracks, playlists: playlists, metadata: [
            "Major Version": 1, "Minor Version": 1, "Application Version": source.version
        ])
    }
}

private extension Date.ISO8601FormatStyle {
    func parseIfValid(_ value: String) -> Date? { try? parse(value) }
}
