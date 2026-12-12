import Foundation

struct LibraryCache {
    let url: URL

    static func local() throws -> LibraryCache {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                                                     in: .userDomainMask, appropriateFor: nil, create: true)
        return LibraryCache(url: directory.appendingPathComponent("local.playlists-ipod/LibraryCache.plist"))
    }

    func load() throws -> (Library, Date)? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        guard let record = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              record["Version"] as? Int == 1,
              let timestamp = record["Saved At"] as? Date,
              let libraryData = record["Library"] as? Data else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return (try Library(data: libraryData), timestamp)
    }

    func save(_ library: Library) throws -> Date {
        var snapshot = library.metadata
        snapshot["Tracks"] = Dictionary(uniqueKeysWithValues: library.tracks.map {
            (String($0.key), $0.value.metadata)
        })
        snapshot["Playlists"] = library.playlists.map { playlist in
            [
                "Name": playlist.name,
                "Playlist Persistent ID": playlist.key,
                "Playlist Items": playlist.ids.map { ["Track ID": $0] }
            ]
        }
        let data = try PropertyListSerialization.data(fromPropertyList: snapshot, format: .binary, options: 0)
        let timestamp = Date()
        let record: [String: Any] = ["Version": 1, "Saved At": timestamp, "Library": data]
        let recordData = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try recordData.write(to: url, options: .atomic)
        return timestamp
    }
}
