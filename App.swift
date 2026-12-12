import SwiftUI
import UniformTypeIdentifiers

@main
struct PommeAudioApp: App {
    var body: some Scene {
        WindowGroup("PommeAudio") {
            ContentView().frame(minWidth: 880, minHeight: 610)
        }
    }
}

struct ContentView: View {
    @State private var detectingDevice = false
    @State private var detectionID = UUID()
    @State private var deviceMessage = ""
    @AppStorage("excludedTracks") private var storedExclusions = Data()
    @State private var library: Library?
    @State private var librarySavedAt: Date?
    @State private var selected = Set<Int>()
    @State private var excluded = Set<String>()
    @State private var inspection: Int?
    @State private var filter = ""
    @State private var priority = Priority.playlist
    @AppStorage("minimumPlayCount") private var minimumPlays = 0
    @State private var availableBytes: Int?
    @State private var usbStorages: [AndroidStorage] = []
    @State private var usbStorageID: String?
    @State private var volume: URL?
    @State private var target = PlayerTransfer.rockbox
    @State private var plan: Plan?
    @State private var message = ""
    @State private var discoveryMessage = ""
    @State private var copying = false
    @State private var transferProgress: TransferProgress?
    @State private var readingMusic = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.teal.gradient, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("PommeAudio").font(.title3.bold())
                Spacer()

            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            Divider()
            sync.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.teal)
        .onAppear {
            excluded = (try? JSONDecoder().decode(Set<String>.self, from: storedExclusions)) ?? []
        }
        .task(id: target) { await detectDevice(reset: true) }
        .task { await restoreLibrary() }
    }

    private var sync: some View {
        VStack(alignment: .leading, spacing: 16) {
            devicePanel.disabled(copying)
            playbackFilters.disabled(copying)
            HStack(spacing: 12) {
                playlistsPanel
                    .frame(width: 256)
                tracksPanel
                    .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
            .disabled(copying)

            if let plan, !copying {
                let size = ByteCountFormatter.string(fromByteCount: plan.bytes, countStyle: .file)
                Text("\(plan.ids.count) titres · \(size) à copier · \(plan.excluded) exclus · \(plan.unavailable) indisponibles · \(plan.overBudget) hors budget" + (minimumPlays > 0 ? " · \(plan.belowPlayThreshold) sous le seuil" : ""))
                    .font(.callout)
                    .monospacedDigit()
            }
            if copying {
                transferProgressView
            } else if !message.isEmpty {
                Label(message, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Spacer()
                Button("Exporter XML…", action: export).disabled(selected.isEmpty)
                Button("Aperçu") { prepare() }
                    .disabled(selected.isEmpty || (volume == nil && usbStorageID == nil) || detectingDevice)
                Button {
                    Task {
                        if target == .android && usbStorageID != nil { await syncAndroid() }
                        else { await copyToPlayer() }
                    }
                } label: {
                    Label(usbStorageID != nil ? "Synchroniser en USB" : "Synchroniser", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || (volume == nil && usbStorageID == nil) || detectingDevice)
            }
            .controlSize(.large)
            .disabled(copying)
        }
        .padding(24)
    }

    private var playbackFilters: some View {
        HStack(spacing: 16) {
            Picker("Trier par", selection: $priority) {
                ForEach(Priority.allCases) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
            .onChange(of: priority) { _ in plan = nil }

            HStack(spacing: 6) {
                Text("Minimum d’écoutes")
                TextField("Minimum d’écoutes", value: $minimumPlays, format: .number)
                    .labelsHidden()
                    .frame(width: 64)
                    .onChange(of: minimumPlays) { value in
                        if value < 0 { minimumPlays = 0 }
                        plan = nil
                    }
                Stepper("Minimum d’écoutes", value: $minimumPlays, in: 0...(Int.max - 1))
                    .labelsHidden()
            }
            Text("0 = tous les titres").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
    }

    @ViewBuilder
    private var transferProgressView: some View {
        if let progress = transferProgress, progress.total > 0 {
            let status = progress.processedTracks < progress.tracks
                ? "\(progress.processedTracks) / \(progress.tracks) morceaux traités"
                : "\(progress.processedPlaylists) / \(progress.playlists) playlists traitées"
            ProgressView(value: progress.completed, total: progress.total) {
                Text(status).monospacedDigit()
            }
            .accessibilityValue(Text(status))
        } else {
            ProgressView("Préparation du transfert…")
                .progressViewStyle(.linear)
        }
    }

    private var devicePanel: some View {
        HStack(spacing: 16) {
            Image(systemName: target.symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(.teal)
                .frame(width: 44, height: 44)
                .background(.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Picker("Appareil", selection: $target) {
                    ForEach(PlayerTransfer.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 328)
                HStack(spacing: 6) {
                    if detectingDevice { ProgressView().controlSize(.small) }
                    Text(deviceStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if !usbStorages.isEmpty {
                Picker("Stockage USB", selection: $usbStorageID) {
                    if usbStorageID == nil { Text("Choisir le stockage").tag(nil as String?) }
                    ForEach(usbStorages) { storage in
                        Text(storage.name).tag(Optional(storage.id))
                    }
                }
                .labelsHidden()
                .fixedSize()
                .onChange(of: usbStorageID) { _ in plan = nil }
            }
            Menu {
                Button("Relancer la détection") { Task { await detectDevice(reset: false) } }
                if target != .android {
                    Button("Choisir un volume…", action: chooseVolume)
                }
            } label: {
                Label("Connexion", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(detectingDevice)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay { panelBorder.allowsHitTesting(false) }
    }

    private var deviceStatus: String {
        if detectingDevice { return "Détection en cours…" }
        if let storage = usbStorages.first(where: { $0.id == usbStorageID }) {
            return "USB connecté · \(formattedSpace(Int64(clamping: storage.free))) libres"
        }
        if let volume, let availableBytes {
            return "\(volume.lastPathComponent) · \(formattedSpace(Int64(availableBytes))) libres"
        }
        return deviceMessage
    }

    private func formattedSpace(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private var panelBorder: some View {
        RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 1)
    }

    private var playlistsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Playlists").font(.headline)
                    if library != nil {
                        Text("\(selected.count) sélectionnées").font(.caption).foregroundStyle(.secondary)
                        if let librarySavedAt {
                            Text("Mis à jour le \(librarySavedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if readingMusic { ProgressView().controlSize(.small) }
                Menu {
                    Button(library == nil ? "Lire mes playlists dans Musique" : "Actualiser depuis Musique") {
                        Task { await readMusic() }
                    }
                    Button("Ouvrir un export XML…", action: openLibrary)
                } label: {
                    Label("Source de la bibliothèque", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(readingMusic)
            }
            .padding(14)
            Divider()
            if let library, !library.playlists.isEmpty {
                List(library.playlists) { playlist in
                    HStack(spacing: 9) {
                        Toggle("Inclure \(playlist.name)", isOn: Binding(
                            get: { selected.contains(playlist.id) },
                            set: { include in
                                if include { selected.insert(playlist.id) } else { selected.remove(playlist.id) }
                                plan = nil
                            }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        Button {
                            inspection = playlist.id
                            filter = ""
                        } label: {
                            HStack {
                                Text(playlist.name).lineLimit(1)
                                Spacer()
                                Text("\(playlist.ids.count)").monospacedDigit().foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(inspection == playlist.id ? Color.teal : Color.primary)
                    }
                    .padding(.vertical, 5)
                    .listRowBackground(inspection == playlist.id ? Color.teal.opacity(0.10) : Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "music.note")
                        .font(.title).foregroundStyle(.tertiary)
                    if library != nil {
                        Text("Aucune playlist").foregroundStyle(.secondary)
                    }
                    Button("Lire depuis Musique") { Task { await readMusic() } }
                        .disabled(readingMusic)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay { panelBorder.allowsHitTesting(false) }
    }

    private var tracksPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(library?.playlists.first { $0.id == inspection }?.name ?? "Morceaux")
                    .font(.headline).lineLimit(1)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Filtrer les titres ou artistes", text: $filter).textFieldStyle(.plain)
                }
                .padding(7)
                .frame(width: 220)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
                .disabled(inspection == nil)
            }
            .padding(14)
            Divider()
            if inspectedTracks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.tertiary)
                    Text(inspection == nil ? "Sélectionne une playlist pour voir ses morceaux."
                         : minimumPlays > 0 ? "Aucun morceau ne correspond au filtre d’écoutes." : "Aucun morceau à afficher.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(inspectedTracks) { track in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.name).lineLimit(1)
                            if !track.artist.isEmpty {
                                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Text(track.playCount.map { $0 == 1 ? "1 écoute" : "\($0) écoutes" } ?? "Écoutes inconnues")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        if plan?.ids.contains(track.id) == true {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.teal)
                                .accessibilityLabel("Titre retenu")
                        }
                        Button {
                            if excluded.contains(track.key) { excluded.remove(track.key) }
                            else { excluded.insert(track.key) }
                            storedExclusions = (try? JSONEncoder().encode(excluded)) ?? Data()
                            plan = nil
                        } label: {
                            Image(systemName: excluded.contains(track.key) ? "minus.circle.fill" : "minus.circle")
                                .foregroundStyle(excluded.contains(track.key) ? Color.orange : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(excluded.contains(track.key) ? "Réinclure le titre" : "Exclure le titre")
                        .accessibilityLabel(excluded.contains(track.key) ? "Réinclure \(track.name)" : "Exclure \(track.name)")
                    }
                    .padding(.vertical, 6)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay { panelBorder.allowsHitTesting(false) }
    }

    private var inspectedTracks: [Track] {
        guard let library, let playlist = library.playlists.first(where: { $0.id == inspection }) else { return [] }
        var seen = Set<Int>()
        let ids = playlist.ids.filter { seen.insert($0).inserted }
        return library.orderedIDs(ids, priority: priority).compactMap { library.tracks[$0] }.filter {
            $0.plays >= minimumPlays && (filter.isEmpty || "\($0.name) \($0.artist)".localizedCaseInsensitiveContains(filter))
        }
    }

    @MainActor
    private func restoreLibrary() async {
        guard library == nil, !readingMusic else { return }
        do {
            let snapshot = try await Task.detached(priority: .userInitiated) {
                try LibraryCache.local().load()
            }.value
            guard !Task.isCancelled, library == nil, !readingMusic, let (loaded, timestamp) = snapshot else { return }
            showLibrary(loaded)
            librarySavedAt = timestamp
        } catch {
            guard !Task.isCancelled, library == nil, !readingMusic else { return }
            message = "Le cache local est illisible. Recharge tes playlists depuis Musique."
        }
    }

    @MainActor
    private func persistLibrary(_ loaded: Library) async {
        showLibrary(loaded)
        librarySavedAt = nil
        do {
            librarySavedAt = try await Task.detached(priority: .utility) {
                try LibraryCache.local().save(loaded)
            }.value
        } catch {
            message = "Les playlists sont chargées. La sauvegarde du cache local a échoué."
        }
    }

    @MainActor
    private func readMusic() async {
        guard !readingMusic else { return }
        readingMusic = true
        defer { readingMusic = false }
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                try Library.readFromMusic()
            }.value
            await persistLibrary(loaded)
        } catch {
            if let error = error as? MusicAutomationError {
                message = error.localizedDescription
                return
            }
            message = "Accès à Musique impossible. Vérifie l’autorisation dans Réglages Système → Confidentialité et sécurité → Médias et Apple Music. \(error.localizedDescription)"
        }
    }

    private func showLibrary(_ loaded: Library) {
        let previous = library?.playlists ?? []
        let selectedKeys = Set(previous.filter { selected.contains($0.id) }.map(\.key))
        let inspectedKey = previous.first { $0.id == inspection }?.key
        library = loaded
        selected = Set(loaded.playlists.filter { selectedKeys.contains($0.key) }.map(\.id))
        inspection = loaded.playlists.first { $0.key == inspectedKey }?.id ?? loaded.playlists.first?.id
        plan = nil
        message = loaded.playlists.isEmpty ? "Aucune playlist musicale trouvée." : ""
    }

    private func openLibrary() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.xml]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            guard !readingMusic else { return }
            readingMusic = true
            defer { readingMusic = false }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try Library(data: Data(contentsOf: url))
                }.value
                await persistLibrary(loaded)
            } catch {
                message = "Impossible de lire l’export XML de Musique."
            }
        }
    }

    private func chooseVolume() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        panel.message = target == .removable
            ? "Sélectionne la racine de la clé USB ou de la carte SD."
            : "Sélectionne le volume de ton iPod Rockbox."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard target.canWrite(to: url), let bytes = freeSpace(on: url) else {
            message = target == .rockbox
                ? "Choisis un volume inscriptible avec Rockbox installé."
                : "Choisis une clé USB ou une carte SD montée et inscriptible."
            return
        }
        volume = url
        usbStorages = []
        usbStorageID = nil
        availableBytes = bytes
        plan = nil
        message = ""
    }

    private func freeSpace(on volume: URL) -> Int? {
        let url = URL(fileURLWithPath: volume.path, isDirectory: true)
        guard let values = try? url.resourceValues(forKeys: [.isVolumeKey, .volumeAvailableCapacityKey]),
              values.isVolume == true else { return nil }
        return values.volumeAvailableCapacity
    }

    private func prepare(forTransfer: Bool = true) {
        availableBytes = volume.flatMap { freeSpace(on: $0) }
        if volume != nil && availableBytes == nil {
            plan = nil
            message = "Le volume sélectionné est inaccessible. Rebranche-le ou choisis un autre volume."
            return
        }
        let usbBytes = target == .android
            ? usbStorages.first(where: { $0.id == usbStorageID }).map { Int(clamping: $0.free) } : nil
        if forTransfer && volume == nil && usbBytes == nil {
            plan = nil
            message = "Choisis un volume pour calculer les titres qui tiennent."
            return
        }
        let budget = (availableBytes ?? usbBytes).map { max(0, Int64($0) - 16_000_000) } ?? .max
        let destination = forTransfer ? volume.map { (target, $0) } : nil
        plan = library?.selection(selected, excluded: excluded, budget: budget,
                                  priority: priority, minimumPlays: minimumPlays, destination: destination)
        message = plan?.ids.isEmpty == true ? "Aucun titre transférable dans la place disponible." : ""
    }

    private func export() {
        prepare(forTransfer: false)
        guard let library, let plan, !plan.ids.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Choisis un dossier sur ton Mac pour les playlists XML."
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        do {
            let folder = parent.appendingPathComponent("PommeAudio \(UUID().uuidString.prefix(8))", isDirectory: true)
            let files = try library.playlists.filter { playlist in
                selected.contains(playlist.id) && playlist.ids.contains(where: plan.ids.contains)
            }.map { playlist in (playlist, try library.export(playlist, plan: plan)) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            for (playlist, data) in files {
                let name = playlist.name.replacingOccurrences(of: "[/\\\\:[:cntrl:]]", with: "-", options: .regularExpression)
                let filename = "\(playlist.id + 1) - \(String(name.prefix(64))).xml"
                try data.write(to: folder.appendingPathComponent(filename), options: .atomic)
            }
            NSWorkspace.shared.activateFileViewerSelecting([folder])
            message = "\(files.count) playlists exportées. Importe-les dans Musique, puis sélectionne-les dans le Finder."
        } catch {
            message = "L’export a échoué. \(error.localizedDescription)"
        }
    }

    @MainActor
    private func detectDevice(reset: Bool) async {
        guard !copying, reset || !detectingDevice else { return }
        let requestedTarget = target
        let requestID = UUID()
        detectionID = requestID
        if reset {
            volume = nil
            availableBytes = nil
            usbStorages = []
            usbStorageID = nil
            plan = nil
        }
        detectingDevice = true
        defer {
            if !Task.isCancelled && detectionID == requestID && target == requestedTarget { detectingDevice = false }
        }
        if requestedTarget == .android {
            do {
                let storages = try await Task.detached(priority: .userInitiated) { try AndroidUSB.scan() }.value
                guard !Task.isCancelled, detectionID == requestID, target == requestedTarget else { return }
                usbStorages = storages
                let previous = storages.first { $0.id == usbStorageID }?.id
                let singleDevice = Set(storages.map(\.serial)).count == 1
                usbStorageID = previous ?? (singleDevice ? storages.first?.id : nil)
                if !storages.isEmpty {
                    volume = nil
                    availableBytes = nil
                }
                plan = nil
                deviceMessage = storages.isEmpty ? "Aucun stockage Android accessible en écriture."
                    : "Choisis le stockage Android à synchroniser."
            } catch {
                guard !Task.isCancelled, detectionID == requestID, target == requestedTarget else { return }
                usbStorages = []
                usbStorageID = nil
                deviceMessage = error.localizedDescription
            }
            return
        }
        let matches = requestedTarget.mountedDestinations()
        let match = matches.first { $0 == volume } ?? (matches.count == 1 ? matches.first : nil)
        if let match, let bytes = freeSpace(on: match) {
            volume = match
            availableBytes = bytes
        } else {
            volume = nil
            availableBytes = nil
            if requestedTarget == .rockbox {
                deviceMessage = matches.isEmpty ? "Aucun iPod Rockbox monté." : "Plusieurs iPod détectés. Choisis un volume."
            } else {
                deviceMessage = matches.isEmpty ? "Aucune clé USB ou carte SD montée." : "Plusieurs supports détectés. Choisis un volume."
            }
        }
        plan = nil
    }

    @MainActor
    private func withTransferProgress<Result>(
        _ transfer: @escaping (@Sendable (TransferProgress) -> Void) throws -> Result
    ) async throws -> Result {
        copying = true
        transferProgress = nil
        defer {
            copying = false
            transferProgress = nil
        }

        let (updates, continuation) = AsyncStream.makeStream(of: TransferProgress.self, bufferingPolicy: .bufferingNewest(1))
        let worker = Task.detached(priority: .userInitiated) {
            defer { continuation.finish() }
            return try transfer { update in
                continuation.yield(update)
            }
        }
        for await update in updates {
            transferProgress = update
        }
        return try await worker.value
    }

    @MainActor
    private func syncAndroid() async {
        guard !copying, let library, let storage = usbStorageID, !selected.isEmpty else { return }
        let playlists = selected
        let exclusions = excluded
        let ordering = priority
        let threshold = minimumPlays
        message = ""
        do {
            let (result, storages) = try await withTransferProgress { progress in
                try AndroidUSB.copy(library: library, selected: playlists, excluded: exclusions,
                                    priority: ordering, minimumPlays: threshold, storage: storage, progress: progress)
            }
            plan = result
            usbStorages = storages
            usbStorageID = storages.first { $0.id == storage }?.id
            message = result.ids.isEmpty ? "Aucun titre transférable dans cette sélection."
                : "Transfert terminé. Ouvre les listes de lecture de ton lecteur Android."
        } catch {
            plan = nil
            message = error.localizedDescription
        }
    }

    @MainActor
    private func copyToPlayer() async {
        let target = target
        guard let volume, let library, target.canWrite(to: volume),
              let available = freeSpace(on: volume) else {
            availableBytes = self.volume.flatMap { freeSpace(on: $0) }
            plan = nil
            message = target == .removable
                ? "Sélectionne une clé USB ou une carte SD montée et inscriptible."
                : "Sélectionne un iPod monté sur lequel Rockbox pour iPod Video est installé."
            return
        }
        availableBytes = available
        let budget = max(0, Int64(available) - 16_000_000)
        let playlists = selected
        let exclusions = excluded
        let ordering = priority
        let threshold = minimumPlays
        message = ""
        defer { availableBytes = freeSpace(on: volume) }
        do {
            let (result, folder) = try await withTransferProgress { progress in
                try target.copy(library: library, selected: playlists, budget: budget,
                                excluded: exclusions, priority: ordering, minimumPlays: threshold, to: volume, progress: progress)
            }
            plan = result
            if result.ids.isEmpty {
                message = "Aucun titre transférable avec cette sélection et cette place libre."
            } else if target == .removable {
                message = "Copie terminée dans Music/\(folder.lastPathComponent). Tu peux éjecter le support."
            } else {
                message = "Playlists copiées. Après éjection, ouvre Fichiers → \(folder.lastPathComponent) dans Rockbox."
            }
        } catch {
            message = "Copie interrompue. \(error.localizedDescription)"
        }
    }

}
