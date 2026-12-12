import Foundation

enum Priority: String, CaseIterable, Identifiable {
    case playlist = "Ordre des playlists"
    case frequent = "Les plus écoutés"
    case recent = "Écoutés récemment"
    var id: String { rawValue }
}

struct Track: Identifiable {
    let id: Int
    let metadata: [String: Any]
    var name: String { metadata["Name"] as? String ?? "Sans titre" }
    var artist: String { metadata["Artist"] as? String ?? "" }
    var key: String { metadata["Persistent ID"] as? String ?? "\(artist)\n\(name)" }
    var playCount: Int? { metadata["Play Count"] as? Int }
    var plays: Int { playCount ?? 0 }
    var lastPlayed: Date { metadata["Play Date UTC"] as? Date ?? .distantPast }

    var localFile: URL? {
        guard metadata["Protected"] as? Bool != true,
              metadata["Disabled"] as? Bool != true,
              metadata["Track Type"] as? String == "File",
              let location = metadata["Location"] as? String,
              let url = URL(string: location), url.isFileURL,
              ["mp3", "m4a", "aac", "wav", "aiff", "aif", "aa"].contains(url.pathExtension.lowercased()) else {
            return nil
        }
        return url
    }
}

struct Playlist: Identifiable {
    let id: Int
    let name: String
    let ids: [Int]
    let key: String
}

struct Plan {
    let priority: Priority
    var ids = Set<Int>()
    var bytes: Int64 = 0
    var audio: [Int: TransferAudio] = [:]
    var unavailable = 0
    var excluded = 0
    var overBudget = 0
    var belowPlayThreshold = 0
}

struct Library {
    let tracks: [Int: Track]
    let playlists: [Playlist]
    let metadata: [String: Any]

    init(tracks: [Int: Track], playlists: [Playlist], metadata: [String: Any]) {
        self.tracks = tracks
        self.playlists = playlists
        self.metadata = metadata
    }

    init(data: Data) throws {
        guard var root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let items = root.removeValue(forKey: "Tracks") as? [String: [String: Any]],
              let lists = root.removeValue(forKey: "Playlists") as? [[String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var tracks: [Int: Track] = [:]
        for (key, entry) in items {
            guard let id = Int(key) else { continue }
            tracks[id] = Track(id: id, metadata: entry)
        }
        self.tracks = tracks
        self.playlists = lists.enumerated().compactMap { index, list in
            guard list["Master"] as? Bool != true, list["Folder"] as? Bool != true,
                  list["Distinguished Kind"] == nil,
                  let name = list["Name"] as? String,
                  let items = list["Playlist Items"] as? [[String: Int]] else { return nil }
            return Playlist(id: index, name: name, ids: items.compactMap { $0["Track ID"] },
                            key: list["Playlist Persistent ID"] as? String ?? "\(index):\(name)")
        }
        metadata = root
    }

    func orderedIDs(_ ids: [Int], priority: Priority) -> [Int] {
        let ordered = ids.enumerated().sorted { first, second in
            switch priority {
            case .frequent:
                let left = tracks[first.element]?.plays ?? 0
                let right = tracks[second.element]?.plays ?? 0
                if left != right { return left > right }
            case .recent:
                let left = tracks[first.element]?.lastPlayed ?? .distantPast
                let right = tracks[second.element]?.lastPlayed ?? .distantPast
                if left != right { return left > right }
            case .playlist:
                break
            }
            return first.offset < second.offset
        }
        return ordered.map(\.element)
    }

    func includedIDs(_ playlist: Playlist, plan: Plan) -> [Int] {
        var seen = Set<Int>()
        let ids = playlist.ids.filter { plan.ids.contains($0) && seen.insert($0).inserted }
        return orderedIDs(ids, priority: plan.priority)
    }

    func selection(_ selected: Set<Int>, excluded: Set<String>, budget: Int64, priority: Priority,
                   minimumPlays: Int = 0, destination: (PlayerTransfer, URL)? = nil,
                   prepareAudio: ((Track, URL, URLResourceValues, Int) -> TransferAudio?)? = nil) -> Plan {
        var seen = Set<Int>()
        let ids = playlists.filter { selected.contains($0.id) }.flatMap(\.ids).filter { seen.insert($0).inserted }
        var result = Plan(priority: priority)
        var acceptedPaths = Set<String>()
        for id in orderedIDs(ids, priority: priority) {
            guard let track = tracks[id] else {
                result.unavailable += 1
                continue
            }
            if excluded.contains(track.key) || track.metadata["Disliked"] as? Bool == true {
                result.excluded += 1
                continue
            }
            if track.plays < minimumPlays {
                result.belowPlayThreshold += 1
                continue
            }
            guard let url = track.localFile,
                  let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey]),
                  values.isRegularFile == true, let size = values.fileSize, size > 0 else {
                result.unavailable += 1
                continue
            }
            let item: TransferAudio?
            let cost: Int64
            if let prepareAudio {
                guard let prepared = prepareAudio(track, url, values, size) else {
                    result.unavailable += 1
                    continue
                }
                item = prepared
                cost = prepared.alreadyPresent || acceptedPaths.contains(prepared.path) ? 0 : Int64(size)
            } else {
                item = nil
                cost = destination.map { target, volume in
                    target.bytesToCopy(size, path: PlayerTransfer.trackPath(track, source: url, values: values), volume: volume)
                } ?? Int64(size)
            }
            if cost > budget - result.bytes {
                result.overBudget += 1
                continue
            }
            result.ids.insert(id)
            if let item {
                result.audio[id] = item
                acceptedPaths.insert(item.path)
            }
            result.bytes += cost
        }
        return result
    }

    func export(_ playlist: Playlist, plan: Plan) throws -> Data {
        let selected = includedIDs(playlist, plan: plan)
        var root = metadata
        var entries: [String: [String: Any]] = [:]
        for id in selected { entries[String(id)] = tracks[id]?.metadata }
        root["Tracks"] = entries
        root["Playlists"] = [[
            "Name": "iPod · \(playlist.name)",
            "Playlist ID": playlist.id + 1,
            "Playlist Persistent ID": PlayerTransfer.playlistKey(playlist, bytes: 8).uppercased(),
            "All Items": true,
            "Playlist Items": selected.map { ["Track ID": $0] }
        ]]
        return try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
    }
}
