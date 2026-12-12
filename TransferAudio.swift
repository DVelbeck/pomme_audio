import CryptoKit
import Foundation

struct TransferAudio {
    let source: URL
    let path: String
    let size: Int
    let alreadyPresent: Bool

    struct Index {
        private let existing: [String: UInt64]
        private let contentPaths: [String: String]
        private var digests: [URL: String] = [:]
        private var prepared: [String: TransferAudio] = [:]

        init(existing: [String: UInt64]) {
            self.existing = existing
            var contentPaths: [String: String] = [:]
            for name in existing.keys.sorted() where name.hasPrefix("sha256-") {
                let digest = (name as NSString).deletingPathExtension.dropFirst("sha256-".count)
                if digest.count == 64 { contentPaths[String(digest)] = name }
            }
            self.contentPaths = contentPaths
        }

        mutating func prepare(_ track: Track, source: URL, values: URLResourceValues, size: Int) -> TransferAudio? {
            let digest: String
            if let known = digests[source] {
                digest = known
            } else {
                guard let calculated = try? Self.digest(source) else { return nil }
                digest = calculated
                digests[source] = calculated
            }
            if let item = prepared[digest] { return item }
            let legacy = (PlayerTransfer.trackPath(track, source: source, values: values) as NSString).lastPathComponent
            let canonical = "sha256-\(digest).\(source.pathExtension.lowercased())"
            let savedName = [contentPaths[digest], legacy].compactMap { $0 }
                .first { existing[$0] == UInt64(size) }
            let item = TransferAudio(source: source, path: "Audio/" + (savedName ?? canonical),
                                     size: size, alreadyPresent: savedName != nil)
            prepared[digest] = item
            return item
        }

        private static func digest(_ source: URL) throws -> String {
            let file = try FileHandle(forReadingFrom: source)
            defer { try? file.close() }
            var digest = SHA256()
            while let data = try file.read(upToCount: 1024 * 1024), !data.isEmpty {
                digest.update(data: data)
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    static func entries(_ trackIDs: [Int], from plan: Plan) -> [String] {
        var seen = Set<String>()
        return trackIDs.compactMap { plan.audio[$0]?.path }.filter { seen.insert($0).inserted }
    }
}
