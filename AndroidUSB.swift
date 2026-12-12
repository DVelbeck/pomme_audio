import Foundation

struct AndroidStorage: Identifiable {
    let serial: String
    let path: String
    var id: String { "\(serial):\(path)" }
    let name: String
    let free: UInt64
}

enum AndroidUSB {
    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private struct Connection {
        let adb: URL
        let serial: String
        let model: String

        func shell(_ command: String) throws -> String {
            try AndroidUSB.run(adb, ["-s", serial, "shell", command])
        }

        func storages() throws -> [AndroidStorage] {
            let paths = try shell("for p in /storage/????-????; do [ ! -d \"$p\" ] || printf '%s\\n' \"$p\"; done")
                .split(whereSeparator: \.isNewline).map(String.init)
            var result: [AndroidStorage] = []
            let destinations = [("/sdcard", "Mémoire interne")] + paths.map { ($0, "microSD · " + ($0 as NSString).lastPathComponent) }
            for (path, name) in destinations {
                guard let text = try? shell("[ -w \(quote(path)) ] && df -k \(quote(path))") else { continue }
                guard let row = text.split(whereSeparator: \.isNewline).last else { continue }
                let columns = row.split(whereSeparator: \.isWhitespace)
                guard columns.count >= 6, let blocks = UInt64(columns[3]), blocks <= UInt64.max / 1024 else { continue }
                result.append(AndroidStorage(serial: serial, path: path, name: "\(model) · \(name)", free: blocks * 1024))
            }
            return result
        }

        func sizes(in folder: String) throws -> [String: UInt64] {
            let output = try shell("if [ -d \(quote(folder)) ]; then find \(quote(folder)) -maxdepth 1 -type f -exec stat -c '%s %n' {} +; fi")
            var sizes: [String: UInt64] = [:]
            for line in output.split(whereSeparator: \.isNewline) {
                let columns = line.split(separator: " ", maxSplits: 1)
                guard columns.count == 2, let size = UInt64(columns[0]) else { continue }
                sizes[(String(columns[1]) as NSString).lastPathComponent] = size
            }
            return sizes
        }

        func send(_ local: URL, to remote: String) throws {
            let temporary = remote + ".partial-" + UUID().uuidString
            do {
                _ = try AndroidUSB.run(adb, ["-s", serial, "push", local.path, temporary])
                _ = try shell("mv -f \(quote(temporary)) \(quote(remote))")
            } catch {
                _ = try? shell("rm -f \(quote(temporary))")
                throw error
            }
        }
    }

    static func scan() throws -> [AndroidStorage] {
        let devices = try connections()
        return devices.flatMap { (try? $0.storages()) ?? [] }
    }

    static func copy(library: Library, selected: Set<Int>, excluded: Set<String>,
                     priority: Priority, minimumPlays: Int = 0, storage: String,
                     progress: (TransferProgress) -> Void = { _ in }) throws -> (Plan, [AndroidStorage]) {
        let devices = try connections()
        guard let connection = devices.first(where: { storage.hasPrefix($0.serial + ":") }),
              let destination = try connection.storages().first(where: { $0.id == storage }) else {
            throw Failure("Le stockage sélectionné n’est plus accessible. Relance la détection USB.")
        }
        let walkman = connection.model.hasPrefix("NW-") || connection.model.hasPrefix("NWZ-")
        let folder = destination.path + (walkman ? "/Music/Playlists Walkman" : "/Music/PommePlaylists")
        let audio = folder + "/Audio"
        let existing = try connection.sizes(in: audio)
        let budget = max(0, Int64(clamping: destination.free) - 16_000_000)
        var index = TransferAudio.Index(existing: existing)
        let plan = library.selection(selected, excluded: excluded, budget: budget, priority: priority, minimumPlays: minimumPlays) { track, source, values, size in
            index.prepare(track, source: source, values: values, size: size)
        }
        let playlists = library.playlists.filter { selected.contains($0.id) }
        var update = TransferProgress(tracks: plan.ids.count, playlists: playlists.count)
        progress(update)
        if !plan.ids.isEmpty {
            _ = try connection.shell("mkdir -p \(quote(audio))")
        }
        var handled = Set<String>()
        for id in plan.audio.keys.sorted() {
            guard let item = plan.audio[id] else { continue }
            if !item.alreadyPresent && handled.insert(item.path).inserted {
                do {
                    try connection.send(item.source, to: folder + "/" + item.path)
                } catch {
                    throw Failure("Copie de « \(library.tracks[id]?.name ?? item.source.lastPathComponent) » interrompue. \(error.localizedDescription)")
                }
            }
            update.processedTracks += 1
            progress(update)
        }
        let existingPlaylists = Array(try connection.sizes(in: folder).keys)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m3u")
        defer { try? FileManager.default.removeItem(at: temporary) }
        for playlist in playlists {
            let entries = TransferAudio.entries(library.includedIDs(playlist, plan: plan), from: plan)
            let remote = folder + "/" + PlayerTransfer.playlistName(playlist, extension: "m3u", existing: existingPlaylists)
            if entries.isEmpty {
                let present = try connection.shell("if [ -f \(quote(remote)) ]; then printf yes; fi")
                if present != "yes" {
                    update.processedPlaylists += 1
                    progress(update)
                    continue
                }
            }
            let contents = "#EXTM3U\n" + entries.joined(separator: "\n") + "\n"
            try Data(contents.utf8).write(to: temporary, options: .atomic)
            try connection.send(temporary, to: remote)
            update.processedPlaylists += 1
            progress(update)
        }
        return (plan, devices.flatMap { (try? $0.storages()) ?? [] })
    }

    private static func connections() throws -> [Connection] {
        let paths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb",
                     "/Applications/AndroidFileSync.app/Contents/Resources/adb"]
        guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw Failure("ADB est introuvable. L’application utilise Android Platform Tools ou l’outil USB fourni avec AndroidFileSync.")
        }
        let adb = URL(fileURLWithPath: path)
        let devices = try run(adb, ["devices", "-l"])
        let rows = devices.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace) }
        let connected = rows.filter { $0.count > 2 && $0.contains { $0.hasPrefix("usb:") } }
        let authorized = connected.filter { $0[1] == "device" }
        guard !authorized.isEmpty else {
            if connected.contains(where: { $0[1] == "unauthorized" }) {
                throw Failure("Déverrouille l’appareil Android et autorise le débogage USB sur son écran.")
            }
            throw Failure("Aucun Android détecté. Branche-le en USB et active le débogage USB.")
        }
        return authorized.map { row in
            let rawModel = row.first { $0.hasPrefix("model:") }?.dropFirst("model:".count) ?? "Android"
            let model = rawModel.hasPrefix("NW_") || rawModel.hasPrefix("NWZ_")
                ? rawModel.replacingOccurrences(of: "_", with: "-")
                : rawModel.replacingOccurrences(of: "_", with: " ")
            return Connection(adb: adb, serial: String(row[0]), model: model)
        }
    }

    private static func quote(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func run(_ executable: URL, _ arguments: [String]) throws -> String {
        let output: CommandRunner.Output
        do {
            output = try CommandRunner.run(executable, arguments)
        } catch {
            let operation = arguments.first == "devices" ? "détection" : "commande USB"
            throw Failure("Impossible de lancer la \(operation) Android. \(error.localizedDescription)")
        }
        guard output.status == 0 else {
            let data = output.diagnostics.isEmpty ? output.standard : output.diagnostics
            let details = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(details.isEmpty ? "La commande USB a échoué (code \(output.status))." : details)
        }
        return String(decoding: output.standard, as: UTF8.self)
    }
}
