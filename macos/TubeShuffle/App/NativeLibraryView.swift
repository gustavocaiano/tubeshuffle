import AppKit
import Combine
import SwiftUI
import WebKit

@MainActor
final class NativeListeningSession: Identifiable {
    /// One track of the queue. A suggestion added with Play next plays like any
    /// other track, but it is not in the library: it records no history and the
    /// saved queue leaves it out.
    enum Entry {
        case occurrence(LibraryOccurrence)
        case suggestion(SuggestedVideoDTO)
    }

    let id = UUID()
    private(set) var playlist: LibraryPlaylist
    let coordinator: PlayerCoordinator
    /// The queue plays the playlist in its own order (In order, or the idle Play
    /// control), so a refresh puts new tracks at their place in the playlist.
    let inOrder: Bool
    /// Optional publication-age filter active when this queue was built.
    let maxAgeYears: Int?
    let excludeWatched: Bool
    private(set) var occurrencesByID: [OccurrenceID: LibraryOccurrence]
    /// Suggestions in the queue, by queue item ID.
    private(set) var suggestionsByItem: [Int: SuggestedVideoDTO] = [:]
    private let libraryGeneration: UUID
    private let hasRestarted: Bool
    private let testHooks: PlayerCoordinator.TestHooks?
    private var initialPlayRequested = false
    private var readySubscription: AnyCancellable?

    convenience init(items: [LibraryOccurrence], playlist: LibraryPlaylist, library: NativeLibraryModel, index: Int = 0,
                     autoplay: Bool = false, volume: Double = 1, inOrder: Bool = false,
                     maxAgeYears: Int? = nil, excludeWatched: Bool = false,
                     testHooks: PlayerCoordinator.TestHooks? = nil) {
        self.init(entries: items.map { Entry.occurrence($0) }, playlist: playlist, library: library, index: index,
                  autoplay: autoplay, volume: volume, inOrder: inOrder,
                  maxAgeYears: maxAgeYears, excludeWatched: excludeWatched, testHooks: testHooks)
    }

    init(entries: [Entry], playlist: LibraryPlaylist, library: NativeLibraryModel, index: Int = 0, autoplay: Bool = false,
         volume: Double = 1, inOrder: Bool = false, maxAgeYears: Int? = nil, excludeWatched: Bool = false,
         testHooks: PlayerCoordinator.TestHooks? = nil, hasRestarted: Bool = false) {
        self.playlist = playlist
        self.inOrder = inOrder
        self.maxAgeYears = maxAgeYears
        self.excludeWatched = excludeWatched
        self.hasRestarted = hasRestarted
        self.testHooks = testHooks
        libraryGeneration = library.generation
        var occurrences: [OccurrenceID: LibraryOccurrence] = [:]
        var suggestions: [Int: SuggestedVideoDTO] = [:]
        var items: [PlayerCoordinator.Item] = []
        for (offset, entry) in entries.enumerated() {
            switch entry {
            case .occurrence(let value):
                let earlier = occurrences.updateValue(value, forKey: value.id)
                precondition(earlier == nil, "A queue holds each occurrence once")
                items.append(PlayerCoordinator.Item(id: offset, videoID: value.youtubeId, localOccurrenceID: value.id,
                                                    title: value.title, channel: value.channelTitle))
            case .suggestion(let value):
                suggestions[offset] = value
                items.append(PlayerCoordinator.Item(id: offset, videoID: value.youtubeId, title: value.title, channel: value.channelTitle))
            }
        }
        occurrencesByID = occurrences
        suggestionsByItem = suggestions
        coordinator = PlayerCoordinator(initialItems: items, initialIndex: index, volume: volume, testHooks: testHooks)
        let epoch = libraryGeneration
        coordinator.onNaturalCompletion = { [weak library] item in
            library?.recordNaturalCompletion(item, playlist: playlist.id, epoch: epoch)
        }
        coordinator.onQueueChanged = { [weak library] items, index in
            library?.saveQueue(items: items, index: index, playlist: playlist.id, epoch: epoch)
        }
        library.saveQueue(items: coordinator.queue, index: index, playlist: playlist.id, epoch: epoch)
        if autoplay {
            // Only an explicit Play/Shuffle/row action requests this one-shot play.
            // Resume, launch and view/size changes never request playback.
            initialPlayRequested = true
            readySubscription = coordinator.$ready.filter { $0 }.first().sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.coordinator.canTransport else { return }
                    self.initialPlayRequested = false
                    self.coordinator.play()
                }
            }
        }
    }

    var canRestartAutomatically: Bool {
        !hasRestarted && coordinator.recovery?.allowsAutomaticReload == true
    }

    func restarted(in library: NativeLibraryModel, automatically: Bool) -> NativeListeningSession? {
        guard library.generation == libraryGeneration, coordinator.recoveryRequired,
              !automatically || canRestartAutomatically else { return nil }
        let items = coordinator.queue
        let entries = items.compactMap { entry(for: $0) }
        guard entries.count == items.count else { return nil }

        // Automatic recovery carries over a pending Play. An explicit retry
        // also plays the selected track once the replacement is ready.
        coordinator.stop()
        return NativeListeningSession(entries: entries, playlist: playlist, library: library,
            index: coordinator.index, autoplay: !automatically || initialPlayRequested, volume: coordinator.volume,
            inOrder: inOrder, maxAgeYears: maxAgeYears, excludeWatched: excludeWatched,
            testHooks: testHooks, hasRestarted: true)
    }

    /// Brings the live queue up to date after its playlist was refreshed without
    /// interrupting the current track: tracks that left the playlist leave the
    /// queue (the one playing now is allowed to finish) and new tracks are placed
    /// at random positions among the upcoming ones, or at their place in the
    /// playlist when the queue plays in order. Suggestions stay where they are.
    /// `occurrences` are all of the refreshed playlist's tracks; `added` are the
    /// ones that are new to it. Returns false when the player is busy and the
    /// queue was left unchanged.
    @discardableResult
    func applyRefresh(playlist updated: LibraryPlaylist, occurrences: [LibraryOccurrence], added: [LibraryOccurrence],
                      draw: () -> Double = { Double.random(in: 0..<1) },
                      referenceDate: Date = Date()) -> Bool {
        var latest: [OccurrenceID: LibraryOccurrence] = [:]
        for item in occurrences { latest[item.id] = item }
        let queue = coordinator.queue, current = coordinator.index
        guard queue.indices.contains(current) else { return false }
        func refreshed(_ entry: PlayerCoordinator.Item) -> PlayerCoordinator.Item? {
            guard let id = entry.localOccurrenceID else { return suggestionsByItem[entry.id] == nil ? nil : entry }
            guard let value = latest[id] else { return nil }
            return PlayerCoordinator.Item(id: entry.id, videoID: entry.videoID, localOccurrenceID: id,
                                          title: value.title, channel: value.channelTitle)
        }
        let played = queue[..<current].compactMap(refreshed)
        var upcoming = queue[(current + 1)...].compactMap(refreshed)
        var nextID = (queue.map(\.id).max() ?? -1) + 1
        let queued = Set(queue.compactMap(\.localOccurrenceID))
        for value in added where !queued.contains(value.id) && latest[value.id] != nil {
            if let maxAgeYears,
               !PublicationDate.isWithinLastYears(maxAgeYears, publishedAt: value.publishedAt, referenceDate: referenceDate) {
                continue
            }
            let slot: Int
            if inOrder {
                // Before the first upcoming track that comes later in the playlist.
                slot = upcoming.firstIndex { entry in
                    entry.localOccurrenceID.flatMap { latest[$0] }.map { $0.position > value.position } ?? false
                } ?? upcoming.count
            } else {
                slot = min(upcoming.count, max(0, Int(draw() * Double(upcoming.count + 1))))
            }
            upcoming.insert(PlayerCoordinator.Item(id: nextID, videoID: value.youtubeId, localOccurrenceID: value.id,
                                                   title: value.title, channel: value.channelTitle), at: slot)
            nextID += 1
        }
        let now = refreshed(queue[current]) ?? queue[current]
        // Rows read these values when the coordinator publishes the new queue.
        for (id, value) in latest { occurrencesByID[id] = value }
        playlist = updated
        return coordinator.replaceQueue(played + [now] + upcoming, currentIndex: played.count)
    }

    /// Plays a suggestion right after the current track, like the website's
    /// Next. The current track keeps playing; asking again moves a queued copy
    /// up instead of adding another. Returns false when the player is busy (for
    /// example while a track loads) and the queue was left unchanged.
    @discardableResult
    func playNext(_ suggestion: SuggestedVideoDTO) -> Bool {
        let queue = coordinator.queue, current = coordinator.index
        guard queue.indices.contains(current), Self.isPlayable(suggestion) else { return false }
        let id = (queue.map(\.id).max() ?? -1) + 1
        let item = PlayerCoordinator.Item(id: id, videoID: suggestion.youtubeId, title: suggestion.title, channel: suggestion.channelTitle)
        let updated = queueWithNext(queue, after: current, item: item) { isSuggestion($0) && $0.videoID == suggestion.youtubeId }
        // Rows read the suggestion when the coordinator publishes the new queue.
        suggestionsByItem[id] = suggestion
        guard coordinator.replaceQueue(updated, currentIndex: current) else {
            suggestionsByItem[id] = nil
            return false
        }
        let kept = Set(updated.map(\.id))
        suggestionsByItem = suggestionsByItem.filter { kept.contains($0.key) }
        return true
    }

    static func isPlayable(_ suggestion: SuggestedVideoDTO) -> Bool {
        suggestion.youtubeId.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
    }

    func isSuggestion(_ item: PlayerCoordinator.Item) -> Bool {
        item.localOccurrenceID == nil && suggestionsByItem[item.id] != nil
    }

    func entry(for item: PlayerCoordinator.Item) -> Entry? {
        if let id = item.localOccurrenceID { return occurrencesByID[id].map { Entry.occurrence($0) } }
        return suggestionsByItem[item.id].map { Entry.suggestion($0) }
    }

    /// What the player and the queue show for a queue item. A suggestion gets a
    /// stand-in for display only; it is never stored or given to the library.
    func displayOccurrence(for item: PlayerCoordinator.Item) -> LibraryOccurrence? {
        switch entry(for: item) {
        case .occurrence(let value)?:
            return value
        case .suggestion(let value)?:
            return LibraryOccurrence(id: Self.displayID(forItem: item.id), playlistId: playlist.id, youtubeId: value.youtubeId,
                                     title: value.title, channelTitle: value.channelTitle, thumbnail: value.thumbnail,
                                     duration: value.duration, position: -1, viewCount: nil, likeCount: nil, description: nil,
                                     tags: nil, categoryId: nil, publishedAt: value.publishedAt)
        case nil:
            return nil
        }
    }

    /// The display ID of a suggestion's queue row.
    static func displayID(forItem id: Int) -> OccurrenceID { OccurrenceID("suggestion:\(id)") }
}

private enum NativeUIEnvironment {
    static let isFixture = ProcessInfo.processInfo.arguments.contains("--ui-fixture")
    static let preferences: UserDefaults = isFixture
        ? UserDefaults(suiteName: "com.tubeshuffle.ui-fixture.\(UUID().uuidString)")! : .standard
}

@MainActor
struct NativePlaylistImportView: View {
    @ObservedObject var library: NativeLibraryModel
    @ObservedObject var account: NativeAccountModel
    @Binding var input: String
    let fixtureMode: Bool
    let width: CGFloat
    let createLibrary: () -> Void
    let openLibrary: () -> Void
    let openApp: () -> Void
    let cancel: () -> Void
    let imported: (PlaylistID) -> Void
    var observeBounds: (([String: CGRect]) -> Void)? = nil
    @FocusState private var inputFocused: Bool
    @State private var importTask: Task<Void, Never>?

    private var hasLocalLibrary: Bool { library.isOpen && !library.isDemo }
    private var validLink: Bool { NativeLibraryModel.playlistID(input) != nil }
    private var canImport: Bool { !fixtureMode && hasLocalLibrary && validLink && !account.busy && !library.busy }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "link").font(.title2)
                Text("Import YouTube playlist").font(.system(size: 23, weight: .bold)).tracking(-0.5)
            }
            if fixtureMode {
                Text("This demo uses sample tracks and keeps account access off. Open TubeShuffle to import your own playlists.")
                    .foregroundStyle(NativeUIStyle.secondary)
                Button("Open TubeShuffle", action: openApp).buttonStyle(NativeActionStyle(prominent: true))
                    .accessibilityIdentifier("import.openApp")
            } else {
                Text("Paste a public playlist link. Its tracks are saved on this Mac.").foregroundStyle(NativeUIStyle.secondary)
                TextField("https://www.youtube.com/playlist?list=…", text: $input)
                    .textFieldStyle(.roundedBorder).focused($inputFocused)
                    .accessibilityLabel("YouTube playlist link").accessibilityIdentifier("import.playlistURL")
                    .disabled(library.busy).onSubmit(importPlaylist)
                if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !validLink {
                    Label("Use a playlist link with list=, or a playlist ID. Single-video and channel links are not supported.", systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true)
                }
                if !hasLocalLibrary {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Choose a local library", systemImage: "folder").font(.headline)
                        Text("Create a library for these tracks, or open one you already use.").font(.callout).foregroundStyle(NativeUIStyle.secondary)
                        HStack(spacing: 10) {
                            Button("Create library…", action: createLibrary).buttonStyle(NativeActionStyle()).nativeBounds("import.createLibrary")
                            Button("Open library…", action: openLibrary).buttonStyle(NativeActionStyle())
                        }
                    }.padding(14).modifier(NativeCard(radius: 16))
                } else {
                    Label("Save to: \(library.location)", systemImage: "folder").font(.callout).lineLimit(2)
                }
                if library.busy { ProgressView("Importing playlist…").controlSize(.small) }
                if let message = library.message {
                    Text(message).font(.callout).foregroundStyle(NativeUIStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("import.message")
                }
                Text("Existing playlists and history are kept.")
                    .font(.caption).foregroundStyle(NativeUIStyle.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { importTask?.cancel(); cancel() }
                    .buttonStyle(NativeActionStyle()).keyboardShortcut(.cancelAction).nativeBounds("import.cancel")
                if !fixtureMode {
                    Button("Import playlist", action: importPlaylist).buttonStyle(NativeActionStyle(prominent: true))
                        .disabled(!canImport).accessibilityIdentifier("import.submit").nativeBounds("import.submit")
                }
            }
        }.padding(24).frame(width: width).background(NativeUIStyle.background).foregroundStyle(.white)
            .coordinateSpace(name: "native.window")
            .onPreferenceChange(NativeUIBounds.self) { observeBounds?($0) }
            .interactiveDismissDisabled(library.busy)
            .onAppear { inputFocused = !fixtureMode }
            .onDisappear { importTask?.cancel() }
    }

    private func importPlaylist() {
        guard canImport, importTask == nil else { return }
        let source = NativeImportPlaylistSource(account: account)
        importTask = Task {
            let id = await library.importPlaylist(input, account: source)
            importTask = nil
            if !Task.isCancelled, let id { imported(id) }
        }
    }
}

@MainActor
struct NativeLibraryView: View {
    @StateObject private var library: NativeLibraryModel
    @StateObject private var account = NativeAccountModel()
    @StateObject private var queuePreparation = NativeQueuePreparation()
    // The playlist whose page is mounted. During playback it stays mounted (and
    // equal to the playing playlist) while the home grid is shown on top.
    @State private var selected: PlaylistID?
    @State private var showingHome = false
    @State private var listening: NativeListeningSession?
    @State private var showingAccount = false
    @State private var showingImport = false
    @State private var importNextStep: ImportNextStep?
    @State private var showingPreferences = false
    @State private var openShortcutsAfterPreferences = false
    @State private var showingShortcuts = false
    @State private var showingFilterPopover = false
    @State private var playlistToRemove: LibraryPlaylist?
    @State private var playlistInput = ""
    @State private var suggestions: [SuggestedVideoDTO] = []
    @State private var suggestionsMessage: String?
    @State private var suggestionsBusy = false
    @State private var stage = false
    @State private var stageWindowHovered = false
    @State private var stageWindowFocused = false
    @State private var stageInteracting = false
    @AppStorage private var mode: Int
    @AppStorage private var excludeWatched: Bool
    @AppStorage private var showArtwork: Bool
    @AppStorage private var focus: Bool
    @AppStorage private var zoom: Double
    @AppStorage private var playlistLayout: String
    @AppStorage private var ageFiltersJSON: String
    @State private var windowWidth: CGFloat = 1280
    @State private var startupLibraryGeneration: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let restoresRecentLibrary: Bool
    private let stageControlsVisibleForTesting: Bool?
    private var observeBounds: (([String: CGRect]) -> Void)?
    private enum ImportNextStep { case createLibrary, openLibrary, ordinaryApp }
    private enum LibraryAction { case importPlaylist, updateAll, createLibrary, openLibrary, importJSON, exportJSON, closeLibrary, account, preferences }
    private struct HomeEntry { let playlist: LibraryPlaylist; let count: Int; let firstVideoID: String }

    init(library: NativeLibraryModel? = nil, preferences: UserDefaults? = nil, session: NativeListeningSession? = nil,
         stage: Bool = false, stageControlsVisibleForTesting: Bool? = nil,
         initialImportForTesting: String? = nil, suggestionsForTesting: [SuggestedVideoDTO] = [],
         observeBounds: (([String: CGRect]) -> Void)? = nil) {
        _showingImport = State(initialValue: initialImportForTesting != nil)
        _playlistInput = State(initialValue: initialImportForTesting ?? "")
        _suggestions = State(initialValue: suggestionsForTesting)
        let store = preferences ?? NativeUIEnvironment.preferences
        // Only the app's own library reopens the last location. Injected
        // libraries (tests) and the synthetic demo never read or change it.
        let restores = library == nil && !NativeUIEnvironment.isFixture
        let model = library ?? NativeLibraryModel(recents: restores ? NativeRecentLibrary(defaults: store) : nil)
        restoresRecentLibrary = restores
        self.stageControlsVisibleForTesting = stageControlsVisibleForTesting
        _library = StateObject(wrappedValue: model)
        _selected = State(initialValue: session?.playlist.id ?? model.snapshot.playlists.first?.id)
        _listening = State(initialValue: session)
        _stage = State(initialValue: stage)
        self.observeBounds = observeBounds
        _mode = AppStorage(wrappedValue: 0, "native.shuffleMode", store: store)
        _excludeWatched = AppStorage(wrappedValue: false, "native.excludeWatched", store: store)
        _showArtwork = AppStorage(wrappedValue: true, "native.showArtwork", store: store)
        _focus = AppStorage(wrappedValue: false, "native.focus", store: store)
        _zoom = AppStorage(wrappedValue: 1, "native.interfaceZoom", store: store)
        _playlistLayout = AppStorage(wrappedValue: NativePlaylistLayoutMode.cards.rawValue, "native.playlistLayout", store: store)
        _ageFiltersJSON = AppStorage(wrappedValue: "{}", "native.playlistAgeFilters", store: store)
    }

    private var stageChromeVisible: Bool {
        if let override = stageControlsVisibleForTesting { return override }
        return stageWindowHovered || stageWindowFocused || stageInteracting
    }

    private var playlist: LibraryPlaylist? { library.snapshot.playlists.first { $0.id == selected } }
    private var occurrences: [LibraryOccurrence] { library.snapshot.occurrences.filter { $0.playlistId == selected }.sorted { $0.position < $1.position } }
    private var selectedPlaylistLayout: NativePlaylistLayoutMode { NativePlaylistLayoutMode(rawValue: playlistLayout) ?? .cards }
    private var selectedAgeFilter: Int? { ageFilter(for: selected) }
    private var filteredOccurrences: [LibraryOccurrence] {
        LibraryQueueBuilder.filteredOccurrences(snapshot: library.snapshot, playlistId: selected,
                                                excludeWatched: excludeWatched, maxAgeYears: selectedAgeFilter)
            .sorted { $0.position < $1.position }
    }
    private var hasActiveFilter: Bool { selectedAgeFilter != nil || excludeWatched }
    private var showsHome: Bool { playlist == nil || showingHome }
    private var zoomBinding: Binding<Double>? {
        showingAccount || showingImport || showingPreferences || showingShortcuts || library.pendingImport != nil || playlistToRemove != nil ? nil : $zoom
    }
    private func sheetWidth(_ maximum: CGFloat) -> CGFloat { min(maximum, max(320, windowWidth - 32)) }

    private func decodedAgeFilters() -> [String: Int] {
        guard let data = ageFiltersJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        return decoded
    }

    private func ageFilter(for id: PlaylistID?) -> Int? {
        guard let id, let years = decodedAgeFilters()[id.rawValue], years > 0 else { return nil }
        return years
    }

    private func setAgeFilter(_ years: Int?, for id: PlaylistID?) {
        guard let id else { return }
        var map = decodedAgeFilters()
        if let years, years > 0 { map[id.rawValue] = years }
        else { map.removeValue(forKey: id.rawValue) }
        if let data = try? JSONEncoder().encode(map), let encoded = String(data: data, encoding: .utf8) {
            ageFiltersJSON = encoded
        }
    }

    private func filterBadgeText(for id: PlaylistID?, includeWatched: Bool = true) -> String? {
        let years = ageFilter(for: id)
        let watched = includeWatched && excludeWatched
        switch (watched, years) {
        case (true, let y?): return "Unwatched · < \(y)y"
        case (false, let y?): return "< \(y)y"
        case (true, nil): return "Unwatched"
        case (false, nil): return nil
        }
    }

    private func ageFilterBinding(for id: PlaylistID) -> Binding<Int?> {
        Binding(get: { ageFilter(for: id) }, set: { setAgeFilter($0, for: id) })
    }

    var body: some View {
        let libraryGeneration = library.generation
        GeometryReader { geometry in
            let scale = CGFloat(NativeInterfaceZoom.clamped(zoom))
            let size = CGSize(width: geometry.size.width / scale, height: geometry.size.height / scale)
            let metrics = NativePlayerLayout(width: size.width, height: size.height, stage: stage, focus: focus, showArtwork: showArtwork, scale: scale)
            VStack(spacing: 0) {
                if !stage { navigationBar(metrics) }
                ZStack(alignment: .top) {
                    if let playlist {
                        // While the home grid is shown during playback, the player
                        // page and its single web view stay mounted underneath, so
                        // browsing playlists never stops or reloads the music.
                        playlistPage(playlist, metrics: metrics, viewportHeight: size.height)
                            .opacity(showsHome ? 0 : 1)
                            .allowsHitTesting(!showsHome)
                            .accessibilityHidden(showsHome)
                    }
                    if showsHome { homePage(metrics) }
                }
            }
            .overlay(alignment: .bottom) {
                if let message = library.message {
                    notice(message).frame(maxWidth: min(560, size.width - 24)).padding(.bottom, 16)
                }
            }
            .background { pageBackground }
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .onChange(of: geometry.size.width, initial: true) { windowWidth = geometry.size.width }
        }
        .coordinateSpace(name: "native.window")
        .onPreferenceChange(NativeUIBounds.self) { observeBounds?($0) }
        .foregroundStyle(.white).tint(.white).preferredColorScheme(.dark)
        .background(NativeWindowAttachment { account.attach($0); library.attach($0) })
        .background(NativeWindowInteractionObserver(active: stage && !showsHome, hovered: $stageWindowHovered, focused: $stageWindowFocused))
        .background(NativeZoomKeyboard(zoom: $zoom))
        .focusedSceneValue(\.nativeInterfaceZoom, zoomBinding)
        .sheet(isPresented: $showingAccount) { NativeAccountView(account: account, localPlaylist: playlist, demo: library.isDemo || NativeUIEnvironment.isFixture, width: sheetWidth(650)) }
        .sheet(isPresented: $showingImport, onDismiss: continuePlaylistImport) { playlistImport }
        .sheet(isPresented: $showingPreferences, onDismiss: continueAfterPreferences) {
            NativePreferencesView(playlistLayout: $playlistLayout, mode: $mode, excludeWatched: $excludeWatched,
                                  showArtwork: $showArtwork, focus: $focus, zoom: $zoom,
                                  width: sheetWidth(460)) {
                openShortcutsAfterPreferences = true
            }
        }
        .sheet(isPresented: $showingShortcuts) { shortcuts }
        .sheet(isPresented: Binding(get: { library.pendingImport != nil }, set: { if !$0 { library.pendingImport = nil } })) { transferPreview }
        .confirmationDialog("Remove “\(playlistToRemove?.title ?? "playlist")”?",
                            isPresented: Binding(get: { playlistToRemove != nil }, set: { if !$0 { playlistToRemove = nil } }),
                            titleVisibility: .visible) {
            Button("Remove from library", role: .destructive) {
                if let target = playlistToRemove { confirmRemovePlaylist(target) }
                playlistToRemove = nil
            }
            Button("Cancel", role: .cancel) { playlistToRemove = nil }
        } message: {
            Text("This removes the playlist and its local listening history from this Mac. The YouTube playlist itself is not changed.")
        }
        // A different (or closed) library invalidates the session and the page.
        .onChange(of: libraryGeneration) { stopPlayback(); selectPage(nil); showingHome = false; stage = false; playlistToRemove = nil }
        .onChange(of: stage) { _, isStage in
            if isStage {
                stageWindowFocused = NSApplication.shared.isActive && NSApplication.shared.keyWindow != nil
            } else {
                stageWindowHovered = false
                stageWindowFocused = false
                stageInteracting = false
            }
        }
        .onChange(of: excludeWatched) { queuePreparation.cancelIfMismatch(excludeWatched: excludeWatched, maxAgeYears: selectedAgeFilter) }
        .onChange(of: ageFiltersJSON) { queuePreparation.cancelIfMismatch(excludeWatched: excludeWatched, maxAgeYears: selectedAgeFilter) }
        .onExitCommand { if stage { stage = false } }
        .onDisappear { stopPlayback() }
        .onAppear {
            if NativeUIEnvironment.isFixture, !library.isOpen { library.openDemo() }
            else if restoresRecentLibrary, !library.isOpen {
                library.reopenRecentLibrary()
                if library.isOpen { startupLibraryGeneration = library.generation }
            }
        }
        .task(id: libraryGeneration, priority: .utility) {
            guard !Task.isCancelled, startupLibraryGeneration == libraryGeneration, libraryGeneration == library.generation else { return }
            startupLibraryGeneration = nil
            guard !library.snapshot.playlists.isEmpty else { return }
            let services = NativePersonalImportServices.live(allowKeychainInteraction: false)
            guard let fetch = try? await services.playlistFetcher(), libraryGeneration == library.generation, !Task.isCancelled else { return }
            await library.refreshPlaylistsOnStartup(fetchPlaylist: fetch, didRefresh: updateListeningQueue)
        }
        .task(id: library.message) { await dismissMessageLater() }
    }

    private var pageBackground: some View {
        ZStack(alignment: .top) {
            NativeUIStyle.background
            RadialGradient(colors: [.white.opacity(0.09), .clear], center: .top, startRadius: 0, endRadius: 650).frame(height: 600)
        }.ignoresSafeArea()
    }

    private func navigationBar(_ metrics: NativePlayerLayout) -> some View {
        HStack(spacing: 8) {
            Button(action: goHome) {
                HStack(spacing: 8) {
                    Image(systemName: "shuffle").font(.system(size: 15, weight: .semibold)).frame(width: 30, height: 30)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                    Text("TubeShuffle").font(.system(size: 15, weight: .bold))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Your playlists").accessibilityLabel("TubeShuffle, your playlists")
            Spacer(minLength: 8)
            if let job = library.refreshJob, job.isRunning, !showsHome {
                NativeHoverActionButton(
                    symbol: "arrow.triangle.2.circlepath",
                    label: "Updating playlists",
                    helpText: job.summaryLine,
                    badge: "\(job.completedCount)/\(job.totalCount)",
                    active: true,
                    spinning: true,
                    compact: true,
                    action: goHome
                )
            } else if library.busy {
                ProgressView().controlSize(.small)
            }
            if !showsHome {
                NativeHoverActionButton(
                    symbol: "square.grid.2x2",
                    label: "Playlists",
                    helpText: "Back to your playlists",
                    compact: true,
                    action: goHome
                ).accessibilityIdentifier("library.playlists")
            }
            if library.isOpen && !library.isDemo {
                NativeHoverActionButton(
                    symbol: "plus",
                    label: "Import",
                    helpText: "Import YouTube playlist (⌘L)",
                    compact: true,
                    action: presentPlaylistImport
                ).disabled(library.busy || library.isRefreshJobRunning)
            }
            NativeHoverActionButton(
                symbol: "slider.horizontal.3",
                label: "Preferences",
                helpText: "Preferences (⌘,)",
                compact: true
            ) { showingPreferences = true }
                .accessibilityIdentifier("library.preferences")
            Menu { libraryActions } label: {
                HStack(spacing: 5) {
                    Image(systemName: "folder").font(.system(size: 12, weight: .semibold))
                    if !metrics.narrow {
                        Text("Library").font(.system(size: 12, weight: .medium))
                    }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.65)
                }
                .padding(.horizontal, 10).frame(height: 30)
                .background(Color.white.opacity(0.065), in: Capsule())
                .overlay(Capsule().strokeBorder(NativeUIStyle.border))
            }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityIdentifier("library.menu").help("Library files, sync and account")
                .nativeBounds("libraryAction")
        }.foregroundStyle(.white.opacity(0.86)).padding(.horizontal, metrics.narrow ? 12 : 28).frame(height: metrics.navigationHeight)
            .background(.black.opacity(0.45)).overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
            .nativeBounds("navigation")
    }

    @ViewBuilder private var libraryActions: some View {
        Group {
            Button("Import YouTube playlist…", action: presentPlaylistImport)
                .disabled(library.isRefreshJobRunning)
                .keyboardShortcut("l", modifiers: .command)
            Button(library.isRefreshJobRunning ? "Updating all playlists…" : "Update all playlists") {
                performLibraryAction(.updateAll)
            }
                .disabled(!library.isOpen || library.isDemo || library.snapshot.playlists.isEmpty || library.isRefreshJobRunning)
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button("New library…") { performLibraryAction(.createLibrary) }.keyboardShortcut("n", modifiers: .command)
            Button("Open library…") { performLibraryAction(.openLibrary) }.keyboardShortcut("o", modifiers: .command)
            Divider()
            Button("Import JSON…") { performLibraryAction(.importJSON) }.disabled(!library.isOpen).keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Export library…") { performLibraryAction(.exportJSON) }.disabled(!library.isOpen).keyboardShortcut("e", modifiers: [.command, .shift])
            if library.isOpen { Button("Close library") { performLibraryAction(.closeLibrary) } }
            Divider()
            Button("Preferences…") { showingPreferences = true }.keyboardShortcut(",", modifiers: .command)
            Button("Shortcuts & media keys") { showingShortcuts = true }
            Button("Account…") { performLibraryAction(.account) }.disabled(NativeUIEnvironment.isFixture)
        }.disabled(library.busy)
    }

    // MARK: Home

    private func homePage(_ metrics: NativePlayerLayout) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                if let listening {
                    NativeMiniPlayer(coordinator: listening.coordinator, session: listening, showArtwork: showArtwork,
                                     demo: library.isDemo, open: returnToPlayer)
                } else if let resume = resumableQueue {
                    resumeCard(playlist: resume.playlist, index: resume.index, count: resume.count)
                }
                if library.isOpen {
                    libraryHeader(metrics)
                    if let job = library.refreshJob {
                        NativeRefreshJobBanner(
                            job: job,
                            cancel: { library.cancelRefreshAllJob() },
                            rerun: { startUpdateAllJob() },
                            dismiss: { library.dismissRefreshAllJob() }
                        )
                    }
                    playlistCollection
                } else { welcome }
                footer
            }
            .frame(width: metrics.contentWidth, alignment: .leading)
            .padding(.top, metrics.pageTopInset).padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }.scrollIndicators(.visible).background { pageBackground }.nativeBounds("home")
    }

    private var resumableQueue: (playlist: LibraryPlaylist, index: Int, count: Int)? {
        guard listening == nil, let saved = library.savedQueue,
              let playlist = library.snapshot.playlists.first(where: { $0.id == PlaylistID(saved.playlistID) }) else { return nil }
        return (playlist, saved.index, saved.occurrenceIDs.count)
    }

    private func resumeCard(playlist: LibraryPlaylist, index: Int, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: 17, weight: .medium)).frame(width: 40, height: 40)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text("Continue where you left off").font(.system(size: 13, weight: .semibold))
                Text("\(playlist.title) · Track \(index + 1) of \(count)").font(.system(size: 11))
                    .foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            NativeHoverActionButton(symbol: "play.fill", label: "Resume", helpText: "Resume saved queue", prominent: true, compact: true, action: resumeQueue)
        }.padding(12).modifier(NativeCard(radius: 18)).nativeBounds("resume")
    }

    private func libraryHeader(_ metrics: NativePlayerLayout) -> some View {
        let layout = metrics.narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        let runningJob = library.refreshJob?.isRunning == true ? library.refreshJob : nil
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text("My Playlists").font(.system(size: metrics.narrow ? 24 : 28, weight: .bold)).tracking(-0.7)
                Text(librarySubtitle).font(.system(size: 12)).foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(NativePlaylistLayoutMode.allCases, id: \.rawValue) { option in
                        NativeSegmentedOptionButton(
                            symbol: option.symbol,
                            label: option.title,
                            selected: selectedPlaylistLayout == option,
                            iconOnly: true,
                            compact: true
                        ) { playlistLayout = option.rawValue }
                    }
                }
                .padding(3)
                .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(NativeUIStyle.border))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Playlist display mode")

                if !library.isDemo {
                    NativeHoverActionButton(
                        symbol: "arrow.triangle.2.circlepath",
                        label: runningJob != nil ? "Updating…" : "Update all",
                        helpText: "Run a background job to update every playlist from YouTube (⌘⇧R)",
                        badge: runningJob.map { "\($0.completedCount)/\($0.totalCount)" },
                        active: runningJob != nil,
                        spinning: runningJob != nil,
                        action: startUpdateAllJob
                    )
                    .disabled(library.busy || library.snapshot.playlists.isEmpty || library.isRefreshJobRunning)
                    .accessibilityIdentifier("library.updateAll")

                    NativeHoverActionButton(
                        symbol: "plus",
                        label: "Import playlist",
                        helpText: "Add a public YouTube playlist (⌘L)",
                        prominent: true,
                        action: presentPlaylistImport
                    )
                    .disabled(library.busy || library.isRefreshJobRunning)
                    .accessibilityIdentifier("library.importYouTube")
                }
            }
        }.padding(18).modifier(NativeCard(radius: 22)).nativeBounds("libraryHeader")
    }

    private var librarySubtitle: String {
        if library.isDemo { return "Demo · sample videos · changes stay in memory" }
        let count = library.snapshot.playlists.count
        return "\(count) playlist\(count == 1 ? "" : "s") · \(library.location)"
    }

    private var homeEntries: [HomeEntry] {
        var counts: [PlaylistID: Int] = [:]
        var first: [PlaylistID: (position: Int, video: String)] = [:]
        for item in library.snapshot.occurrences {
            counts[item.playlistId, default: 0] += 1
            if let known = first[item.playlistId], known.position <= item.position { continue }
            first[item.playlistId] = (item.position, item.youtubeId)
        }
        return library.snapshot.playlists
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map { HomeEntry(playlist: $0, count: counts[$0.id] ?? 0, firstVideoID: first[$0.id]?.video ?? "") }
    }

    @ViewBuilder private var playlistCollection: some View {
        let entries = homeEntries
        if entries.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "music.note.list").font(.system(size: 30)).foregroundStyle(NativeUIStyle.secondary)
                Text("No playlists yet").font(.system(size: 18, weight: .semibold))
                Text("Import a public YouTube playlist to start listening.").font(.callout).foregroundStyle(NativeUIStyle.secondary)
                if !library.isDemo {
                    Button("Import your first playlist", action: presentPlaylistImport)
                        .buttonStyle(NativeActionStyle(prominent: true)).disabled(library.busy || library.isRefreshJobRunning)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 48).modifier(NativeCard())
        } else if selectedPlaylistLayout == .list {
            VStack(spacing: 2) {
                ForEach(Array(entries.enumerated()), id: \.element.playlist.id) { offset, entry in
                    if offset > 0 {
                        Rectangle().fill(NativeUIStyle.border).frame(height: 1).padding(.horizontal, 12)
                    }
                    NativePlaylistRow(
                        playlist: entry.playlist, count: entry.count, firstVideoID: entry.firstVideoID,
                        showArtwork: showArtwork, demo: library.isDemo,
                        session: listening?.playlist.id == entry.playlist.id ? listening?.coordinator : nil,
                        refreshing: library.refreshing == entry.playlist.id,
                        canRefresh: !library.isDemo && !library.busy && !library.isRefreshJobRunning,
                        canRemove: !library.busy,
                        inOrder: playsInOrder,
                        filterBadge: filterBadgeText(for: entry.playlist.id, includeWatched: false),
                        open: { openPlaylist(entry.playlist.id) },
                        refresh: { refreshPlaylist(entry.playlist.id) },
                        remove: { playlistToRemove = entry.playlist }
                    )
                }
            }
            .padding(8)
            .modifier(NativeCard(radius: 20))
            .nativeBounds("playlistList")
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], alignment: .leading, spacing: 16) {
                ForEach(entries, id: \.playlist.id) { entry in
                    NativePlaylistCard(
                        playlist: entry.playlist, count: entry.count, firstVideoID: entry.firstVideoID,
                        showArtwork: showArtwork, demo: library.isDemo,
                        session: listening?.playlist.id == entry.playlist.id ? listening?.coordinator : nil,
                        refreshing: library.refreshing == entry.playlist.id,
                        canRefresh: !library.isDemo && !library.busy && !library.isRefreshJobRunning,
                        canRemove: !library.busy,
                        inOrder: playsInOrder,
                        filterBadge: filterBadgeText(for: entry.playlist.id, includeWatched: false),
                        open: { openPlaylist(entry.playlist.id) },
                        refresh: { refreshPlaylist(entry.playlist.id) },
                        remove: { playlistToRemove = entry.playlist }
                    )
                }
            }.nativeBounds("playlistGrid")
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Your music. A different order.").font(.system(size: 34, weight: .bold)).tracking(-1)
            Text("Open the library with your playlists, or create a new one on this Mac. TubeShuffle opens it again automatically next time.")
                .font(.system(size: 15)).foregroundStyle(NativeUIStyle.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Open library…") { performLibraryAction(.openLibrary) }.buttonStyle(NativeActionStyle(prominent: true))
                    .accessibilityIdentifier("welcome.openLibrary")
                Button("Create library…") { performLibraryAction(.createLibrary) }.buttonStyle(NativeActionStyle())
                    .accessibilityIdentifier("welcome.createLibrary")
            }.disabled(library.busy)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(32).padding(.vertical, 30).modifier(NativeCard()).nativeBounds("welcome")
    }

    private var footer: some View {
        HStack {
            Text(library.isDemo ? "Demo library · sample videos · changes stay in memory" : "Library content and listening history stay on this Mac")
            Spacer(minLength: 0)
        }.font(.system(size: 11)).foregroundStyle(.white.opacity(0.35)).padding(.top, 4)
    }

    // MARK: Playlist page

    private func playlistPage(_ playlist: LibraryPlaylist, metrics: NativePlayerLayout, viewportHeight: CGFloat) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical) {
                VStack(alignment: stage ? .center : .leading, spacing: metrics.sectionSpacing) {
                    if !stage { playlistHeading(playlist, metrics: metrics, scroll: scroll) }
                    playerColumns(metrics, playlist: playlist, scroll: scroll).id("player")
                    if !stage {
                        shufflePanel(playlist, metrics: metrics, scroll: scroll).frame(width: metrics.playerWidth).id("shuffle")
                        suggestionsPanel
                        footer
                    }
                }
                .frame(width: metrics.contentWidth, alignment: stage ? .center : .leading)
                .padding(.top, stage ? metrics.inset : metrics.pageTopInset)
                .padding(.bottom, stage ? metrics.inset : 28)
                .frame(maxWidth: .infinity, minHeight: stage ? viewportHeight : nil, alignment: stage ? .center : .top)
            }.scrollIndicators(stage && !stageChromeVisible ? .never : .visible)
        }
    }

    private func playlistHeading(_ playlist: LibraryPlaylist, metrics: NativePlayerLayout, scroll: ScrollViewProxy) -> some View {
        let layout = metrics.narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        let refreshingThis = library.refreshing == playlist.id
        let matching = filteredOccurrences.count
        let filterText = filterBadgeText(for: playlist.id)
        return layout {
            HStack(spacing: metrics.narrow ? 8 : 12) {
                NativeHoverActionButton(symbol: "arrow.left", label: "Playlists", helpText: "Back to your playlists",
                                        compact: metrics.compactChrome, action: goHome)
                VStack(alignment: .leading, spacing: metrics.compactChrome ? 3 : 4) {
                    Text(playlist.title).font(.system(size: metrics.compactChrome ? 20 : 24, weight: .bold)).tracking(-0.5).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(playlist.channelTitle ?? "Local playlist")
                        Text("·")
                        Text(hasActiveFilter ? "\(matching) of \(occurrences.count) videos" : "\(occurrences.count) videos")
                    }.font(.system(size: metrics.compactChrome ? 11 : 12)).foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                if !metrics.horizontal {
                    NativeHoverActionButton(symbol: "list.bullet", label: "Queue", helpText: "Scroll to queue",
                                            compact: metrics.compactChrome) { scroll.scrollTo("queue", anchor: .top) }
                }
                NativeHoverActionButton(
                    symbol: hasActiveFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
                    label: "Filter",
                    helpText: "Filter tracks by publication date or watched status",
                    badge: filterText,
                    active: hasActiveFilter,
                    compact: metrics.compactChrome
                ) { showingFilterPopover.toggle() }
                    .accessibilityIdentifier("playlist.filter")
                    .popover(isPresented: $showingFilterPopover, arrowEdge: .bottom) {
                        NativeQueueFilterPopover(
                            maxAgeYears: ageFilterBinding(for: playlist.id),
                            excludeWatched: $excludeWatched,
                            totalCount: occurrences.count,
                            matchingCount: matching,
                            inOrder: playsInOrder
                        ) {
                            showingFilterPopover = false
                            scroll.scrollTo("player", anchor: .top)
                            startQueue(playlist)
                        }
                    }
                if !library.isDemo {
                    NativeHoverActionButton(
                        symbol: "arrow.clockwise",
                        label: refreshingThis ? "Refreshing…" : "Refresh",
                        helpText: "Get tracks added to or removed from this playlist on YouTube (⌘R)",
                        spinning: refreshingThis,
                        compact: metrics.compactChrome
                    ) { refreshPlaylist(playlist.id) }
                        .disabled(library.busy || library.isRefreshJobRunning || showsHome)
                        .keyboardShortcut("r", modifiers: .command)
                        .accessibilityIdentifier("playlist.refresh")
                }
                NativeHoverActionButton(
                    symbol: queueSymbol,
                    label: queuePreparation.busy ? (playsInOrder ? "Preparing…" : "Shuffling…") : (playsInOrder ? "Play in order" : "Shuffle"),
                    helpText: playsInOrder ? "Play matching tracks in playlist order" : "Shuffle matching tracks and start listening",
                    prominent: true,
                    spinning: queuePreparation.busy,
                    compact: metrics.compactChrome
                ) { scroll.scrollTo("player", anchor: .top); startQueue(playlist) }
                    .disabled(matching == 0 || queuePreparation.busy)
                    .accessibilityIdentifier("playlist.shuffle")
                Menu {
                    if !library.isDemo, let url = URL(string: "https://www.youtube.com/playlist?list=\(playlist.youtubeId)") {
                        Link("Open on YouTube", destination: url)
                        Divider()
                    }
                    Button(role: .destructive) { playlistToRemove = playlist } label: {
                        Label("Remove from library", systemImage: "trash")
                    }.disabled(library.busy)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.78))
                        .frame(width: metrics.compactChrome ? 30 : 34, height: metrics.compactChrome ? 30 : 34)
                        .background(Color.white.opacity(0.065), in: Circle())
                        .overlay(Circle().strokeBorder(NativeUIStyle.border))
                }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("More playlist options")
                    .accessibilityLabel("More actions for \(playlist.title)")
            }
        }.frame(height: metrics.headingHeight).nativeBounds("heading")
    }

    private func playerColumns(_ metrics: NativePlayerLayout, playlist: LibraryPlaylist, scroll: ScrollViewProxy) -> some View {
        let layout = metrics.horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: stage ? .center : .leading, spacing: 20))
        let idleItems = filteredOccurrences
        let activeFilter = filterBadgeText(for: playlist.id)
        let clearAction: (() -> Void)? = hasActiveFilter ? { clearFilters(for: playlist) } : nil
        return layout {
            Group {
                if let listening {
                    NativeLiveDeck(coordinator: listening.coordinator, session: listening, showArtwork: $showArtwork, focus: $focus,
                        stage: $stage, metrics: metrics, demo: library.isDemo, restart: { restartPlayback(listening, automatically: $0) },
                        covered: showsHome, stageChromeVisible: stageChromeVisible,
                        onStageInteractionChanged: { stageInteracting = $0 })
                        .id(listening.id)
                } else {
                    NativeIdleDeck(item: idleItems.first, count: idleItems.count, showArtwork: $showArtwork, focus: $focus,
                        stage: $stage, metrics: metrics, demo: library.isDemo, stageChromeVisible: stageChromeVisible) {
                            beginSession(items: idleItems, playlist: playlist, index: 0, autoplay: true, inOrder: true,
                                         maxAgeYears: selectedAgeFilter, excludeWatched: excludeWatched)
                        }
                }
            }
            .frame(width: metrics.stageDeckWidth)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.88), value: stageChromeVisible)
            .nativeBounds("deck")
            if !stage {
                Group {
                    if let listening {
                        NativeLiveQueue(coordinator: listening.coordinator, session: listening, showArtwork: showArtwork, demo: library.isDemo,
                                        height: metrics.horizontal ? metrics.deckHeight : 420,
                                        filterLabel: activeFilter, clearFilter: clearAction,
                                        revealPlayer: { scroll.scrollTo("player", anchor: .top) })
                    } else {
                        NativeQueueCard(items: idleItems, currentIndex: nil, showArtwork: showArtwork, demo: library.isDemo,
                            height: metrics.horizontal ? metrics.deckHeight : 420, canSelect: !library.busy,
                            filterLabel: activeFilter, clearFilter: clearAction) { index in
                                scroll.scrollTo("player", anchor: .top)
                                beginSession(items: idleItems, playlist: playlist, index: index, autoplay: true, inOrder: true,
                                             maxAgeYears: selectedAgeFilter, excludeWatched: excludeWatched)
                            }
                    }
                }.frame(width: metrics.queueWidth).id("queue")
            }
        }.frame(width: metrics.contentWidth, alignment: stage ? .center : .leading)
    }

    private func shufflePanel(_ playlist: LibraryPlaylist, metrics: NativePlayerLayout, scroll: ScrollViewProxy) -> some View {
        let activeAge = ageFilter(for: playlist.id)
        let matching = filteredOccurrences.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Queue & Filter").font(.system(size: 13, weight: .semibold))
                Spacer()
                if hasActiveFilter {
                    Text("\(matching) of \(occurrences.count) matching")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NativeUIStyle.secondary)
                }
            }
            HStack(spacing: 4) {
                shuffleChoice("Normal", subtitle: "True random", symbol: "shuffle", value: 0, playlist: playlist, scroll: scroll)
                shuffleChoice("Smart", subtitle: "Smoother flow", symbol: "sparkles", value: 1, playlist: playlist, scroll: scroll)
                shuffleChoice("In order", subtitle: "Playlist order", symbol: "list.number", value: Self.inOrderMode, playlist: playlist, scroll: scroll)
            }.fixedSize(horizontal: false, vertical: true)
                .padding(4).background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(NativeUIStyle.border))
                .nativeBounds("queueModes")
            Rectangle().fill(NativeUIStyle.border).frame(height: 1)
            let filterLayout = metrics.narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            filterLayout {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 11)).foregroundStyle(NativeUIStyle.secondary)
                    quickAgeChip("All", years: nil, active: activeAge, playlist: playlist, scroll: scroll)
                    ForEach(NativeQueueFilterPopover.agePresets, id: \.self) { years in
                        quickAgeChip("< \(years)y", years: years, active: activeAge, playlist: playlist, scroll: scroll)
                    }
                    if let activeAge, !NativeQueueFilterPopover.agePresets.contains(activeAge) {
                        quickAgeChip("< \(activeAge)y", years: activeAge, active: activeAge, playlist: playlist, scroll: scroll)
                    }
                }
                if !metrics.narrow { Spacer(minLength: 8) }
                HStack(spacing: 8) {
                    Text("Skip watched").font(.system(size: 12, weight: .medium)).foregroundStyle(NativeUIStyle.secondary)
                    Toggle("", isOn: $excludeWatched).toggleStyle(NativeSwitch()).accessibilityLabel("Skip watched")
                }
            }
        }.padding(16).modifier(NativeCard())
    }

    private func quickAgeChip(_ title: String, years: Int?, active: Int?, playlist: LibraryPlaylist, scroll: ScrollViewProxy) -> some View {
        let selected = active == years
        return Button(title) {
            setAgeFilter(years, for: playlist.id)
            if listening?.playlist.id == playlist.id {
                let matching = LibraryQueueBuilder.filteredOccurrences(snapshot: library.snapshot, playlistId: playlist.id,
                                                                       excludeWatched: excludeWatched, maxAgeYears: years)
                if matching.isEmpty {
                    library.message = emptyFilterMessage(maxAgeYears: years, excludeWatched: excludeWatched)
                } else {
                    scroll.scrollTo("player", anchor: .top)
                    startQueue(playlist, ageFilter: .set(years))
                }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: selected ? .semibold : .medium))
        .padding(.horizontal, 9).frame(height: 26)
        .foregroundStyle(selected ? .black : .white.opacity(0.80))
        .background(selected ? Color.white : Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(selected ? Color.clear : NativeUIStyle.border))
        .disabled(occurrences.isEmpty || queuePreparation.busy)
        .help(years.map { "Only include videos published within the last \($0) year\($0 == 1 ? "" : "s")" } ?? "Include videos from any publication date")
    }

    // Like the website, choosing a mode shuffles again straight away; In order
    // starts again from the playlist's first track.
    private func shuffleChoice(_ title: String, subtitle: String, symbol: String, value: Int, playlist: LibraryPlaylist, scroll: ScrollViewProxy) -> some View {
        Button {
            mode = value
            scroll.scrollTo("player", anchor: .top)
            startQueue(playlist, mode: value)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                }
                Text(subtitle).font(.system(size: 10)).opacity(0.62).lineLimit(1)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(10)
                .foregroundStyle(mode == value ? Color.black : Color.white)
                .background(mode == value ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(filteredOccurrences.isEmpty || queuePreparation.busy)
            .accessibilityAddTraits(mode == value ? .isSelected : [])
            .help(value == Self.inOrderMode ? "Play the playlist in its own order" : "Shuffle with \(title)")
    }

    private var suggestionsPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Daily Suggestions").font(.system(size: 18, weight: .bold)).tracking(-0.3)
                Spacer()
                if !library.isDemo && !NativeUIEnvironment.isFixture {
                    NativeHoverActionButton(
                        symbol: "sparkles",
                        label: suggestionsBusy ? "Finding…" : "Find suggestions",
                        helpText: "Find daily video suggestions based on this playlist",
                        spinning: suggestionsBusy,
                        compact: true,
                        action: loadSuggestions
                    ).disabled(suggestionsBusy || account.busy)
                }
            }
            if suggestions.isEmpty {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "sparkles").foregroundStyle(Color.yellow.opacity(0.8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("A little inspiration for your next listen").font(.system(size: 13, weight: .medium))
                        Text(suggestionsMessage ?? (library.isDemo || NativeUIEnvironment.isFixture ? "Suggestions are off in the demo. Your sample queue is ready to explore." : "Uses a few track titles and artists to search YouTube."))
                            .font(.system(size: 12)).foregroundStyle(NativeUIStyle.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }.padding(14).background(Color.yellow.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.yellow.opacity(0.10)))
            } else {
                // Play next adds to the queue of this playlist, once it is playing.
                let session = listening?.playlist.id == selected ? listening : nil
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180))], spacing: 16) {
                    ForEach(Array(suggestions.prefix(5).enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 8) {
                            NativeArtwork(videoID: item.youtubeId, thumbnail: item.thumbnail, bundledDemo: library.isDemo).frame(height: 110)
                            Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(2, reservesSpace: true)
                            Text(item.channelTitle).font(.system(size: 11)).foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
                            NativeSuggestionPlayNext(suggestion: item, session: session) {
                                library.message = "The player is busy. Choose Play next again in a moment."
                            }
                            if NativeListeningSession.isPlayable(item),
                               let url = URL(string: "https://www.youtube.com/watch?v=\(item.youtubeId)") { Link("Open on YouTube ↗", destination: url).font(.system(size: 12)) }
                        }
                    }
                }
                Text("Play next adds a suggestion to the queue that is playing, after the current track. Suggestions are not added to this playlist, its history or export.")
                    .font(.caption).foregroundStyle(NativeUIStyle.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(20).modifier(NativeCard()).nativeBounds("suggestions")
    }

    // MARK: Sheets and messages

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Shortcuts & media keys").font(.title2.bold())
            ForEach([("Play / pause", "⌘⌥P"), ("Previous / next", "⌘⌥← / →"), ("Refresh playlist", "⌘R"), ("Update all playlists", "⌘⇧R"), ("Preferences", "⌘,"), ("Zoom in / out", "⌘+ / ⌘−"), ("Actual size", "⌘0"), ("Leave Stage", "Esc"), ("Import YouTube playlist", "⌘L"), ("New / open library", "⌘N / ⌘O"), ("Import / export JSON", "⌘⇧I / ⌘⇧E")], id: \.0) { label, keys in
                HStack { Text(label); Spacer(); Text(keys).foregroundStyle(NativeUIStyle.secondary).monospaced() }
            }
            Text("System media keys use the same player controls. Playback must be ready first.").font(.caption).foregroundStyle(NativeUIStyle.secondary)
            Button("Done") { showingShortcuts = false }.buttonStyle(NativeActionStyle(prominent: true)).frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(28).frame(width: sheetWidth(440)).background(NativeUIStyle.background)
    }

    private func notice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
            Text(message).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            NativeIconButton(symbol: "xmark", label: "Dismiss message") { library.message = nil }
        }.padding(14).background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(NativeUIStyle.border))
            .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
            .padding(.horizontal, 12).nativeBounds("notice")
    }

    // Messages fade after a while, like the website's toasts, but never while a
    // sheet that shows the same message is open.
    private func dismissMessageLater() async {
        guard library.message != nil else { return }
        try? await Task.sleep(nanoseconds: 10_000_000_000)
        // A sheet may still be showing this message; it goes once the sheet closes.
        while !Task.isCancelled, showingImport || showingAccount || showingPreferences || library.pendingImport != nil {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        guard !Task.isCancelled else { return }
        library.message = nil
    }

    private var playlistImport: some View {
        NativePlaylistImportView(library: library, account: account, input: $playlistInput,
            fixtureMode: NativeUIEnvironment.isFixture, width: sheetWidth(540),
            createLibrary: { leaveImport(for: .createLibrary) }, openLibrary: { leaveImport(for: .openLibrary) },
            openApp: { leaveImport(for: .ordinaryApp) },
            cancel: { showingImport = false }, imported: { _ in
                // The new playlist appears in the grid; playback (if any) continues.
                playlistInput = ""; showingImport = false; goHome()
            }, observeBounds: observeBounds)
    }

    private func presentPlaylistImport() {
        performLibraryAction(.importPlaylist)
    }

    // Library changes reset the page through the generation change, so a
    // cancelled file panel leaves the current playlist and playback alone.
    private func performLibraryAction(_ action: LibraryAction) {
        guard !library.busy else { return }
        switch action {
        case .importPlaylist:
            guard !library.isRefreshJobRunning else { return }
            library.message = nil; showingImport = true
        case .updateAll: startUpdateAllJob()
        case .createLibrary: Task { await library.createLibrary() }
        case .openLibrary: Task { await library.openLibrary() }
        case .importJSON: library.previewImport()
        case .exportJSON: library.exportLibrary()
        case .closeLibrary: stopPlayback(); library.closeAndForgetLibrary()
        case .account: showingAccount = true
        case .preferences: showingPreferences = true
        }
    }

    private func continueAfterPreferences() {
        guard openShortcutsAfterPreferences else { return }
        openShortcutsAfterPreferences = false
        DispatchQueue.main.async { showingShortcuts = true }
    }

    private func leaveImport(for step: ImportNextStep) {
        importNextStep = step
        showingImport = false
    }

    private func continuePlaylistImport() {
        let step = importNextStep
        importNextStep = nil
        switch step {
        case .createLibrary:
            Task { await library.createLibrary(); reopenImportAfterFilePanel() }
        case .openLibrary:
            Task { await library.openLibrary(); reopenImportAfterFilePanel() }
        case .ordinaryApp:
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            configuration.arguments = []
            Task {
                do { _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) }
                catch { library.message = "The regular app could not be opened. Launch Open TubeShuffle.command from the delivery folder." }
            }
        case nil: break
        }
    }

    private func reopenImportAfterFilePanel() {
        // The import sheet returns once the file panel has closed; presenting it
        // on the next turn lets the panel's sheet finish leaving the window.
        DispatchQueue.main.async { showingImport = true }
    }

    @ViewBuilder private var transferPreview: some View {
        if let preview = library.pendingImport {
            VStack(alignment: .leading, spacing: 16) {
                Text("Review transfer").font(.title2.bold())
                Text("\(preview.source.snapshot.playlists.count) playlists · \(preview.source.snapshot.occurrences.count) occurrences · \(preview.source.snapshot.history.count) history events")
                Text("\(preview.source.omittedOrphans.count) orphan history events will be omitted.").fontWeight(.semibold)
                ForEach(preview.disclosures, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                if !preview.source.omittedOrphans.isEmpty {
                    ScrollView { VStack(alignment: .leading) { ForEach(Array(preview.source.omittedOrphans.prefix(20).enumerated()), id: \.offset) { _, item in Text("\(item.id): \(item.reason)").font(.caption).textSelection(.enabled) } } }.frame(maxHeight: 100)
                    if preview.source.omittedOrphans.count > 20 { Text("Only the first 20 omissions are shown.").font(.caption) }
                }
                if !preview.mayCreateFreshLibrary { Label("This library is not empty. Create a new library to import this file.", systemImage: "exclamationmark.circle") }
                HStack { Spacer(); Button("Cancel") { library.pendingImport = nil }; Button("Import into empty library") { library.confirmImport(); goHome() }.disabled(!preview.mayCreateFreshLibrary || library.isDemo).buttonStyle(.borderedProminent) }
            }.padding(24).frame(width: sheetWidth(620))
        }
    }

    // MARK: Navigation and playback

    private func selectPage(_ id: PlaylistID?) {
        if selected != id { suggestions = []; suggestionsMessage = nil }
        selected = id
    }

    private func goHome() {
        stage = false
        showingHome = true
        // Without playback there is nothing to keep mounted under the grid.
        if listening == nil { queuePreparation.cancel(); selectPage(nil) }
    }

    private func returnToPlayer() {
        guard listening != nil else { return }
        showingHome = false
    }

    /// Opening a playlist shuffles it and starts listening, like the website.
    /// Opening the playlist that is already playing just returns to it.
    private func openPlaylist(_ id: PlaylistID) {
        guard let target = library.snapshot.playlists.first(where: { $0.id == id }) else { return }
        if let listening, listening.playlist.id == id { selectPage(id); showingHome = false; return }
        stopPlayback()
        selectPage(id)
        showingHome = false
        guard library.snapshot.occurrences.contains(where: { $0.playlistId == id }) else { return }
        startQueue(target)
    }

    private func refreshPlaylist(_ id: PlaylistID) {
        guard !library.busy, !library.isRefreshJobRunning, !library.isDemo else { return }
        let source = NativeImportPlaylistSource(account: account)
        Task {
            if let outcome = await library.refreshPlaylist(id, account: source) { updateListeningQueue(outcome) }
        }
    }

    private func startUpdateAllJob() {
        guard library.isOpen, !library.isDemo, !library.busy, !library.isRefreshJobRunning, !library.snapshot.playlists.isEmpty else { return }
        let source = NativeImportPlaylistSource(account: account)
        library.startRefreshAllJob(account: source, didRefresh: updateListeningQueue)
    }

    private func confirmRemovePlaylist(_ target: LibraryPlaylist) {
        if listening?.playlist.id == target.id { stopPlayback() }
        guard library.removePlaylist(target.id) else { return }
        setAgeFilter(nil, for: target.id)
        if selected == target.id {
            stage = false
            showingFilterPopover = false
            selectPage(nil)
            showingHome = true
        }
    }

    private enum AgeFilterOverride { case inherit, set(Int?) }

    private func clearFilters(for playlist: LibraryPlaylist) {
        setAgeFilter(nil, for: playlist.id)
        excludeWatched = false
        if listening?.playlist.id == playlist.id {
            startQueue(playlist, ageFilter: .set(nil), excludeWatchedOverride: false)
        }
    }

    private func updateListeningQueue(_ outcome: NativePlaylistRefreshOutcome) {
        let id = outcome.playlist.id
        guard outcome.changesTracks, let listening, listening.playlist.id == id else { return }
        let current = library.snapshot.occurrences.filter { $0.playlistId == id }
        if !listening.applyRefresh(playlist: outcome.playlist, occurrences: current, added: outcome.added) {
            library.message = (library.message.map { $0 + " " } ?? "") + "Shuffle again to bring the changes into the queue that is playing."
        }
    }

    private func stopPlayback() { queuePreparation.cancel(); listening?.coordinator.stop(); listening = nil }
    private func restartPlayback(_ failedSession: NativeListeningSession, automatically: Bool) {
        guard listening === failedSession, !automatically || !queuePreparation.busy,
              let replacement = failedSession.restarted(in: library, automatically: automatically) else { return }
        queuePreparation.cancel()
        listening = replacement
    }
    private func resumeQueue() {
        guard let saved = library.savedQueue,
              let playlist = library.snapshot.playlists.first(where: { $0.id == PlaylistID(saved.playlistID) }) else { return }
        do {
            let items = try saved.resolve(in: library.snapshot)
            selectPage(playlist.id)
            showingHome = false
            beginSession(items: items, playlist: playlist, index: saved.index, autoplay: false)
        } catch { library.message = "The saved queue no longer matches this library. No occurrence identities were inferred." }
    }
    private func startQueue(_ playlist: LibraryPlaylist, mode requested: Int? = nil,
                            ageFilter requestedAgeOverride: AgeFilterOverride = .inherit,
                            excludeWatchedOverride: Bool? = nil) {
        let epoch = library.generation, selectedID = selected
        let requestedMode = requested ?? mode
        let requestedExclusion = excludeWatchedOverride ?? excludeWatched
        let requestedAge: Int?
        switch requestedAgeOverride {
        case .inherit: requestedAge = ageFilter(for: playlist.id)
        case .set(let years): requestedAge = years
        }
        let sessionID = listening?.id
        Task {
            guard epoch == library.generation, selected == selectedID, listening?.id == sessionID else { return }
            while let current = library.snapshot.playlists.first(where: { $0.id == playlist.id }) {
                let items = await queuePreparation.prepare(snapshot: library.snapshot, playlist: current.id,
                    mode: Self.queueMode(requestedMode), excludeWatched: requestedExclusion, maxAgeYears: requestedAge)
                // A newer shuffle supersedes this one inside the preparation itself.
                guard let items, epoch == library.generation, selected == selectedID, listening?.id == sessionID,
                      excludeWatched == requestedExclusion, ageFilter(for: current.id) == requestedAge else { return }
                // A refresh can finish while the queue is being prepared.
                guard library.snapshot.playlists.contains(current) else { continue }
                beginSession(items: items, playlist: current, index: 0, autoplay: true,
                             inOrder: requestedMode == Self.inOrderMode,
                             maxAgeYears: requestedAge, excludeWatched: requestedExclusion)
                return
            }
        }
    }
    /// Stored values of the queue mode preference: 0 Normal, 1 Smart, 2 In order.
    private static let inOrderMode = 2
    private static func queueMode(_ value: Int) -> LibraryQueueBuilder.Mode {
        switch value {
        case 1: return .smart
        case inOrderMode: return .inOrder
        default: return .normal
        }
    }
    private var playsInOrder: Bool { mode == Self.inOrderMode }
    private var queueSymbol: String { playsInOrder ? "list.number" : "shuffle" }
    private func emptyFilterMessage(maxAgeYears: Int?, excludeWatched: Bool) -> String {
        if let years = maxAgeYears, excludeWatched {
            return "No unwatched videos from the last \(years) year\(years == 1 ? "" : "s"). Try relaxing the filter or refreshing the playlist."
        }
        if let years = maxAgeYears {
            return "No videos published in the last \(years) year\(years == 1 ? "" : "s"). Try a wider age range or refreshing the playlist."
        }
        return "No tracks match this filter. Try turning Skip watched off."
    }
    private func beginSession(items: [LibraryOccurrence], playlist: LibraryPlaylist, index: Int, autoplay: Bool,
                              inOrder: Bool = false, maxAgeYears: Int? = nil, excludeWatched: Bool = false) {
        guard !items.isEmpty else {
            library.message = emptyFilterMessage(maxAgeYears: maxAgeYears, excludeWatched: excludeWatched)
            return
        }
        guard items.allSatisfy({ $0.youtubeId.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil }) else {
            library.message = "This queue contains an ID that cannot be played. No occurrences were silently skipped."; return
        }
        // A new queue keeps the volume chosen in the one it replaces.
        let volume = listening?.coordinator.volume ?? 1
        stopPlayback()
        listening = NativeListeningSession(items: items, playlist: playlist, library: library, index: index, autoplay: autoplay,
                                           volume: volume, inOrder: inOrder, maxAgeYears: maxAgeYears, excludeWatched: excludeWatched)
    }

    private func loadSuggestions() {
        guard let playlist, !suggestionsBusy else { return }
        let epoch = library.generation, selectedID = selected
        let seeds = occurrences.prefix(5).map { SuggestionSeed.minimal(title: $0.title, channelTitle: $0.channelTitle, duration: $0.duration) }
        suggestionsBusy = true
        Task {
            let result = await account.fetchSuggestions(.init(playlistId: playlist.youtubeId, seeds: seeds))
            suggestionsBusy = false
            guard epoch == library.generation, selectedID == selected else { return }
            suggestions = result?.suggestions ?? []
            suggestionsMessage = result == nil ? account.message : "No suggestions today. Try again tomorrow."
        }
    }
}

struct NativeWindowAttachment: NSViewRepresentable {
    let attached: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView { let view = WindowTrackingView(); view.attached = attached; return view }
    func updateNSView(_ view: NSView, context: Context) { if let window = view.window { attached(window) } }
}
