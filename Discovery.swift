import Foundation
import TabularData

struct Release: Decodable, Identifiable {
    let collectionId: Int
    let collectionName: String
    let artistName: String
    let releaseDate: Date
    let collectionViewUrl: URL

    var id: Int { collectionId }
}

enum Discovery {
    private struct Response: Decodable {
        let results: [Release]
    }

    static func search(artist: String, country: String) async throws -> [Release] {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "itunes.apple.com"
        endpoint.path = "/search"
        endpoint.queryItems = [
            URLQueryItem(name: "term", value: artist),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "attribute", value: "artistTerm"),
            URLQueryItem(name: "limit", value: "100")
        ]
        guard let url = endpoint.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Response.self, from: data).results.filter {
            $0.artistName.compare(artist, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                && $0.releaseDate <= Date()
                && $0.releaseDate >= Date().addingTimeInterval(-180 * 86_400)
        }
    }
}

enum AppleMusicFavorites {
    static func artists(from data: Data) throws -> [String] {
        let fields = ["Favorite Type", "Preference", "Item Description"]
        let table = try DataFrame(csvData: data, columns: fields,
                                  types: Dictionary(uniqueKeysWithValues: fields.map { ($0, .string) }))
        guard fields.allSatisfy(table.containsColumn) else { throw CocoaError(.fileReadCorruptFile) }

        var favorites = Set<String>()
        for row in table.rows {
            guard (row[fields[0]] as? String)?.caseInsensitiveCompare("Artist") == .orderedSame,
                  let name = (row[fields[2]] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { continue }
            switch (row[fields[1]] as? String)?.uppercased() {
            case "LIKE", "FAVORITE", "FAVOURITE": favorites.insert(name)
            case "NEUTRAL", "DISLIKE", "UNFAVORITE", "UNFAVOURITE": favorites.remove(name)
            default: break
            }
        }
        return favorites.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
