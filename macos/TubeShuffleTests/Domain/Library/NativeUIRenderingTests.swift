import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import TubeShuffle

@MainActor
final class NativeUIRenderingTests: XCTestCase {
    #if DEBUG
    func testImportSheetAfterCreatingLibraryCanCancel() async throws {
        let action = "import.cancel"
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("tubeshuffle-import-sheet-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let library = NativeLibraryModel()
        let preferenceName = "tubeshuffle-import-sheet-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: preferenceName))
        var bounds: [String: CGRect] = [:]
        var panelTitles: [String] = []
        library.answerFilePanelForTesting = { panel in
            panelTitles.append(panel.title)
            return base.appendingPathComponent("New synthetic library", isDirectory: true)
        }
        let root = NativeLibraryView(library: library, preferences: preferences, initialImportForTesting: "PLSyntheticImport0001") {
            if $0.keys.contains(where: { $0.hasPrefix("import.") }) { bounds = $0 }
        }
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 828, height: 900), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer {
            window.close(); library.closeLibrary()
            preferences.removePersistentDomain(forName: preferenceName)
            try? FileManager.default.removeItem(at: base)
        }
        func waitUntil(_ condition: () -> Bool) async throws -> Bool {
            for _ in 0..<50 {
                if condition() { return true }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            return condition()
        }
        func click(_ name: String) throws {
            let sheet = try XCTUnwrap(window.attachedSheet)
            let rect = try XCTUnwrap(bounds[name])
            let content = try XCTUnwrap(sheet.contentView)
            let location = NSPoint(x: rect.midX, y: content.isFlipped ? rect.midY : content.bounds.height - rect.midY)
            let point = content.convert(location, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
                sheet.sendEvent(event)
            }
        }
        let initialReady = try await waitUntil { window.attachedSheet != nil && bounds["import.createLibrary"] != nil }
        XCTAssertTrue(initialReady)
        let initialSheet = try XCTUnwrap(window.attachedSheet).windowNumber
        try click("import.createLibrary")
        let importReady = try await waitUntil {
            library.isOpen && window.attachedSheet != nil && window.attachedSheet?.windowNumber != initialSheet && bounds[action] != nil
        }
        XCTAssertTrue(importReady, "The synthetic library and import sheet should be ready")
        XCTAssertEqual(panelTitles, ["Create an empty local library"], "Exactly one create panel should be asked for")
        try click(action)
        let transitioned = try await waitUntil { window.attachedSheet == nil }
        XCTAssertTrue(transitioned, "\(action) should dismiss the import sheet after the file panel")
    }
    #endif

    func testCancelStopsAnInFlightImportAndDiscardsLateResponse() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tubeshuffle-cancel-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let library = try NativeLibraryModel(store: NativeLocalLibraryStore.createNew(at: directory), at: directory)
        let configuration = try NativeAccountConfiguration(supabaseOrigin: XCTUnwrap(URL(string: "https://example.supabase.co")),
            publishableKey: "sb_publishable_synthetic", applicationAPIOrigin: XCTUnwrap(URL(string: "https://personal.example")))
        let transport = DelayedPersonalImportTransport()
        let token = PersonalImportToken.encode(Data(repeating: 7, count: 32))
        let account = NativeAccountModel(personalImport: .init(configuration: { configuration }, token: { _ in token },
            client: { try APIClient(origin: $0, transport: transport) }))
        var bounds: [String: CGRect] = [:]
        var cancelled = false, imported = false
        let root = NativePlaylistImportView(library: library, account: account, input: .constant("PLSyntheticImport0001"),
            fixtureMode: false, width: 448, createLibrary: {}, openLibrary: {}, openApp: {},
            cancel: { cancelled = true }, imported: { _ in imported = true }, observeBounds: { bounds = $0 })
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 448, height: 620), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer { window.close(); library.closeLibrary(); try? FileManager.default.removeItem(at: directory) }
        func click(_ name: String) throws {
            let rect = try XCTUnwrap(bounds[name])
            let location = NSPoint(x: rect.midX, y: host.isFlipped ? rect.midY : host.bounds.height - rect.midY)
            let point = host.convert(location, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
                window.sendEvent(event)
            }
        }
        for _ in 0..<50 where bounds["import.submit"] == nil { try await Task.sleep(nanoseconds: 100_000_000) }
        try click("import.submit")
        for _ in 0..<50 {
            if await transport.started { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let started = await transport.started
        XCTAssertTrue(started)
        XCTAssertTrue(library.busy)
        try click("import.cancel")
        XCTAssertTrue(cancelled, "Cancel must remain usable during an import")
        await transport.release()
        for _ in 0..<50 where library.busy { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertFalse(library.busy)
        XCTAssertFalse(imported)
        XCTAssertEqual(library.snapshot, .empty, "A late response must not write a cancelled import")
    }

    func testPlaylistImportAndAccountSheetsFitTheMinimumWindow() async throws {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("tubeshuffle-import-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        let directory = output.appendingPathComponent("Disposable library", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let local = try NativeLibraryModel(store: NativeLocalLibraryStore.createNew(at: directory), at: directory)
        defer { local.closeLibrary() }
        let empty = NativeLibraryModel()
        let account = NativeAccountModel()
        let configured = NativeAccountModel()
        let anchor = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        anchor.isReleasedWhenClosed = false
        defer { anchor.close() }
        configured.attach(anchor)
        XCTAssertTrue(configured.loadTubeShuffleSetup())
        configured.configure()
        XCTAssertTrue(configured.configured)
        XCTAssertEqual(configured.state, .signedOut)
        func importer(_ library: NativeLibraryModel, input: String = "", fixture: Bool = false) -> AnyView {
            AnyView(NativePlaylistImportView(library: library, account: account, input: .constant(input), fixtureMode: fixture, width: 448,
                createLibrary: {}, openLibrary: {}, openApp: {}, cancel: {}, imported: { _ in }))
        }
        local.message = "The playlist API is unavailable. Check your account, access, quota or connection; no local playlist was changed."
        let cases: [(String, AnyView)] = [
            ("fixture", importer(empty, fixture: true)),
            ("choose-library", importer(empty, input: "https://youtube.com/watch?v=ScMzIvxBSi4")),
            ("local-account-and-error", importer(local, input: "https://www.youtube.com/playlist?list=PLSyntheticImport0001")),
            ("account-setup", AnyView(NativeAccountView(account: account, localPlaylist: nil, demo: false, width: 448))),
            ("account-sign-in", AnyView(NativeAccountView(account: configured, localPlaylist: nil, demo: false, width: 448))),
            ("preferences", AnyView(NativePreferencesView(playlistLayout: .constant("cards"), mode: .constant(0),
                                                          excludeWatched: .constant(false), showArtwork: .constant(true),
                                                          focus: .constant(false), zoom: .constant(1), width: 448, openShortcuts: {})))
        ]
        var measurements: [[String: Any]] = []
        for (name, root) in cases {
            let host = NSHostingView(rootView: root.preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 448, height: 620), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderBack(nil)
            try await Task.sleep(nanoseconds: 150_000_000)
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            XCTAssertEqual(size.width, 448, accuracy: 1, name)
            XCTAssertGreaterThan(size.height, 100, name)
            XCTAssertLessThanOrEqual(size.height, 620, "\(name): sheet exceeds the 480 × 680 window")
            window.setContentSize(size)
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent(name + ".png"))
            measurements.append(["case": name, "width": size.width, "height": size.height, "liveAccountOrNetwork": false])
            window.close()
        }
        try JSONSerialization.data(withJSONObject: measurements, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("measurements.json"))
        print("NATIVE_IMPORT_CAPTURE_DIR=\(output.path)")
    }

    func testRealNativeLayoutAndArtworkAtDesktopAndCompactSizes() async throws {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("tubeshuffle-ui-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        var measurements: [[String: Any]] = []
        // These render real SwiftUI views. The media region in live cases uses a
        // static bundled fixture instead of YouTube; no audio/network claim.
        for (name, size, live, focus, stage, stageControls, artwork, zoom) in [
            ("ready-1280x860", NSSize(width: 1280, height: 860), false, false, false, nil as Bool?, true, 1.0),
            ("paused-1280x860", NSSize(width: 1280, height: 860), true, false, false, nil, true, 1.0),
            ("paused-1100x720", NSSize(width: 1100, height: 720), true, false, false, nil, true, 1.0),
            ("paused-760x680", NSSize(width: 760, height: 680), true, false, false, nil, true, 1.0),
            ("focus-1100x720", NSSize(width: 1100, height: 720), true, true, false, nil, true, 1.0),
            ("stage-1100x720", NSSize(width: 1100, height: 720), true, false, true, false, true, 1.0),
            ("stage-revealed-1100x720", NSSize(width: 1100, height: 720), true, false, true, true, true, 1.0),
            ("paused-1600x1000", NSSize(width: 1600, height: 1000), true, false, false, nil, true, 1.0),
            ("paused-480x680", NSSize(width: 480, height: 680), true, false, false, nil, true, 1.0),
            ("focus-480x680", NSSize(width: 480, height: 680), true, true, false, nil, true, 1.0),
            ("focus-no-artwork-480x680", NSSize(width: 480, height: 680), true, true, false, nil, false, 1.0),
            ("ready-focus-480x680", NSSize(width: 480, height: 680), false, true, false, nil, true, 1.0),
            ("zoom80-480x680", NSSize(width: 480, height: 680), true, false, false, nil, true, 0.8),
            ("zoom125-480x800", NSSize(width: 480, height: 800), true, false, false, nil, true, 1.25),
            ("focus-zoom125-480x680", NSSize(width: 480, height: 680), true, true, false, nil, true, 1.25),
            ("stage-focus-480x680", NSSize(width: 480, height: 680), true, true, true, false, true, 1.0),
            ("stage-focus-revealed-480x680", NSSize(width: 480, height: 680), true, true, true, true, true, 1.0)
        ] {
            let library = NativeLibraryModel()
            library.openDemo()
            let preferences = try XCTUnwrap(UserDefaults(suiteName: "tubeshuffle-ui-render-\(UUID().uuidString)"))
            preferences.set(focus, forKey: "native.focus")
            preferences.set(artwork, forKey: "native.showArtwork")
            preferences.set(zoom, forKey: "native.interfaceZoom")
            let fixture = NativeLibraryFixture.snapshot
            let session: NativeListeningSession? = live ? NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
                testHooks: .init(load: { _, _ in }, progress: { _ in (0, 100) }, draw: { 0.5 })) : nil
            var bounds: [String: CGRect] = [:]
            let root = NativeLibraryView(library: library, preferences: preferences, session: session, stage: stage,
                                         stageControlsVisibleForTesting: stageControls) { bounds = $0 }
            let host = NSHostingView(rootView: root)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.setContentSize(size)
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
            if let session {
                let url = try XCTUnwrap(Bundle.main.url(forResource: fixture.occurrences[0].youtubeId, withExtension: "jpg", subdirectory: "DemoArtwork"))
                let image = try Data(contentsOf: url).base64EncodedString()
                session.coordinator.player.webView.loadHTMLString("<html><body style='margin:0;background:black'><img style='width:100%;height:100%;object-fit:contain' src='data:image/jpeg;base64,\(image)'></body></html>", baseURL: URL(string: "https://com.tubeshuffle.playbacklab/"))
                var loaded = false
                for _ in 0..<30 {
                    loaded = (try? await session.coordinator.player.webView.evaluateJavaScript("document.images.length === 1 && document.images[0].complete")) as? Bool == true
                    if loaded { break }
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                XCTAssertTrue(loaded, "Static image must load through the real navigation policy")
                session.coordinator.player.onEvent?(.ready(1))
                session.coordinator.player.onEvent?(.state(1, 2))
            }
            try await Task.sleep(nanoseconds: 350_000_000)
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let media = try XCTUnwrap(bounds["media"], name)
            let video = try XCTUnwrap(bounds["video"] ?? bounds["media"], name)
            let transport = try XCTUnwrap(bounds["transport"], name)
            let deck = try XCTUnwrap(bounds["deck"], name)
            for (key, rect) in bounds {
                if focus && key == "video" { continue } // Retained native view is actually hidden.
                XCTAssertGreaterThanOrEqual(rect.minX, -1, "\(name) \(key) overflow left")
                XCTAssertLessThanOrEqual(rect.maxX, size.width + 1, "\(name) \(key) overflow right")
            }
            XCTAssertGreaterThanOrEqual(media.minY, 0, name)
            if focus {
                if let session { XCTAssertTrue(session.coordinator.player.webView.isHiddenOrHasHiddenAncestor, name) }
                if artwork {
                    let thumbnail = try XCTUnwrap(bounds["focusArtwork"], name)
                    XCTAssertEqual(thumbnail.width, 80 * zoom, accuracy: 1, name)
                    XCTAssertEqual(thumbnail.height, thumbnail.width, accuracy: 1, name)
                } else { XCTAssertNil(bounds["focusArtwork"], name) }
            } else {
                if let session { XCTAssertFalse(session.coordinator.player.webView.isHiddenOrHasHiddenAncestor, name) }
                XCTAssertGreaterThanOrEqual(video.height, 199, name)
                XCTAssertEqual(video.width / video.height, 16 / 9, accuracy: 0.01, name)
            }
            XCTAssertLessThanOrEqual(transport.maxY, size.height, "\(name): transport below viewport")
            XCTAssertLessThanOrEqual(deck.maxY, size.height, "\(name): deck below viewport")
            XCTAssertGreaterThan(transport.minY, media.maxY, name)
            if stage, let revealed = stageControls {
                XCTAssertNotNil(bounds["stage.author"], name)
                XCTAssertNotNil(bounds["stage.progressBar"], name)
                if revealed {
                    XCTAssertNotNil(bounds["viewControls"], name)
                    XCTAssertNotNil(bounds["stage.title"], name)
                    XCTAssertNotNil(bounds["stage.transportButtons"], name)
                } else {
                    XCTAssertNil(bounds["viewControls"], "\(name): resting Stage must hide view controls")
                    XCTAssertNil(bounds["stage.title"], "\(name): resting Stage must show only author text")
                    XCTAssertNil(bounds["stage.transportButtons"], "\(name): resting Stage must hide transport buttons")
                }
            }
            // Keep the exact geometry asserted above; scrolling for an additional
            // capture updates the live preference dictionary asynchronously.
            let initialBounds = bounds
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: output.appendingPathComponent(name + ".png"), options: .withoutOverwriting)
            if name == "paused-1280x860" || name == "paused-760x680", let scroll = firstScrollView(host) {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: 540))
                scroll.reflectScrolledClipView(scroll.contentView)
                try await Task.sleep(nanoseconds: 150_000_000)
                host.layoutSubtreeIfNeeded()
                let lower = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: lower)
                try XCTUnwrap(lower.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent("lower-" + name + ".png"))
                measurements.append(["case": "lower-" + name, "width": size.width, "height": size.height,
                    "media": "Static bundled image in the real WKWebView; synthetic paused event",
                    "boundsCoordinateSpace": "Content viewport after scrolling down 540 points; offscreen upper content is expected",
                    "initialViewportAssertionsPassed": false,
                    "bounds": bounds.mapValues { ["x": $0.minX, "y": $0.minY, "width": $0.width, "height": $0.height] }])
            }
            measurements.append(["case": name, "width": size.width, "height": size.height, "zoom": zoom, "focus": focus, "artwork": artwork,
                "media": live ? "Static bundled image in the real WKWebView; synthetic paused event" : "Real idle view, bundled demo artwork", "boundsCoordinateSpace": "Initial unscrolled content viewport",
                "initialViewportAssertionsPassed": true,
                "bounds": initialBounds.mapValues { ["x": $0.minX, "y": $0.minY, "width": $0.width, "height": $0.height] }])
            session?.coordinator.stop()
            window.close()
            library.closeLibrary()
        }
        try JSONSerialization.data(withJSONObject: measurements, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("measurements.json"))
        print("NATIVE_UI_CAPTURE_DIR=\(output.path)")
    }

    // Real views with static bundled artwork and no media: the three queue
    // modes and suggestion cards fit, and a suggestion played next is queued.
    func testQueueModesAndSuggestionsWithPlayNextFitAndRender() async throws {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("tubeshuffle-ui-play-next-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        let suggestions = try ["jNQXAC9IVRw", "dQw4w9WgXcQ", "aqz-KE-bpKQ"].enumerated().map {
            try syntheticSuggestion($0.element, title: "Suggestion \($0.offset + 1) with a synthetic title long enough to wrap")
        }
        for (name, size, mode) in [("play-next-1280x860", NSSize(width: 1280, height: 860), 0),
                                   ("play-next-in-order-480x680", NSSize(width: 480, height: 680), 2)] {
            let library = NativeLibraryModel()
            library.openDemo()
            let fixture = NativeLibraryFixture.snapshot
            let preferences = try XCTUnwrap(UserDefaults(suiteName: "tubeshuffle-ui-play-next-\(UUID().uuidString)"))
            preferences.set(mode, forKey: "native.shuffleMode")
            let session = NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
                testHooks: .init(load: { _, _ in XCTFail("Rendering must not load media") }, progress: { _ in (0, 100) }, draw: { 0.5 }))
            var bounds: [String: CGRect] = [:]
            let root = NativeLibraryView(library: library, preferences: preferences, session: session,
                                         suggestionsForTesting: suggestions) { bounds = $0 }
            let host = NSHostingView(rootView: root)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.setContentSize(size)
            window.orderBack(nil)
            defer { session.coordinator.stop(); window.close(); library.closeLibrary() }
            try await Task.sleep(nanoseconds: 250_000_000)
            host.layoutSubtreeIfNeeded()
            session.coordinator.player.onEvent?(.ready(1))
            XCTAssertTrue(session.coordinator.canReplaceQueue, name)
            XCTAssertTrue(session.playNext(suggestions[1]), name)
            XCTAssertEqual(session.coordinator.queue[1].videoID, suggestions[1].youtubeId, name)
            try await Task.sleep(nanoseconds: 250_000_000)
            host.layoutSubtreeIfNeeded()
            let modes = try XCTUnwrap(bounds["queueModes"], name)
            let panel = try XCTUnwrap(bounds["suggestions"], name)
            for (key, rect) in [("queueModes", modes), ("suggestions", panel)] {
                XCTAssertGreaterThanOrEqual(rect.minX, -1, "\(name) \(key) overflows left")
                XCTAssertLessThanOrEqual(rect.maxX, size.width + 1, "\(name) \(key) overflows right")
            }
            XCTAssertGreaterThan(modes.height, 40, name)
            if let scroll = firstScrollView(host), let document = scroll.documentView {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, document.frame.height - scroll.contentView.bounds.height)))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent(name + ".png"))
        }
        print("NATIVE_PLAY_NEXT_CAPTURE_DIR=\(output.path)")
    }

    private func firstScrollView(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.firstScrollView($0) }.first
    }

    func testDemoArtworkAndValidatedFallbackAreAvailable() throws {
        for item in NativeLibraryFixture.snapshot.occurrences {
            let url = try XCTUnwrap(Bundle.main.url(forResource: item.youtubeId, withExtension: "jpg", subdirectory: "DemoArtwork"))
            XCTAssertNotNil(NSImage(contentsOf: url))
            XCTAssertEqual(NativeArtwork.url(thumbnail: "", videoID: item.youtubeId)?.host, "i.ytimg.com")
        }
        XCTAssertNil(NativeArtwork.url(thumbnail: "http://untrusted.test/image", videoID: "invalid"))
        XCTAssertNil(NativeArtwork.url(thumbnail: "https://name:secret@i.ytimg.com/image", videoID: "invalid"))
    }

    func testQueueRowUsesCurrentOrderAndRespectsDisabledSelection() async throws {
        let items = Array(NativeLibraryFixture.snapshot.occurrences.prefix(2))
        let state = QueueInteractionState()
        let host = NSHostingView(rootView: QueueInteractionView(state: state, items: items))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 500, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer { window.close() }
        func clickFirstRow() throws {
            let point = host.convert(NSPoint(x: 160, y: host.isFlipped ? 85 : host.bounds.height - 85), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
                window.sendEvent(event)
            }
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        try clickFirstRow()
        XCTAssertEqual(state.selections, [items[0].id])
        state.reversed = true
        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        try clickFirstRow()
        XCTAssertEqual(state.selections, [items[0].id, items[1].id])
        state.enabled = false
        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        try clickFirstRow()
        XCTAssertEqual(state.selections.count, 2, "Disabled rows must not accept selection")
    }

    func testLargeQueueUpdatesKeepTheMainActorResponsive() async throws {
        let playlist = PlaylistID("synthetic-playlist")
        let description = String(repeating: "synthetic description ", count: 450)
        let tags = Array(repeating: "synthetic-tag", count: 12)
        let items = (0..<3_000).map { index in
            LibraryOccurrence(id: OccurrenceID("synthetic-\(index)"), playlistId: playlist,
                youtubeId: "ScMzIvxBSi4", title: "Synthetic title \(index)", channelTitle: "Synthetic artist",
                thumbnail: "", duration: 180, position: index, viewCount: nil, likeCount: nil,
                description: description, tags: tags, categoryId: nil, publishedAt: nil)
        }
        let state = QueueStressState()
        let host = NSHostingView(rootView: QueueStressView(state: state, items: items))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 500, height: 650),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(nanoseconds: 300_000_000)
        host.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        let start = ProcessInfo.processInfo.systemUptime
        for tick in 1...3 {
            state.tick = tick
            try await Task.sleep(nanoseconds: 150_000_000)
            host.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        XCTAssertLessThan(elapsed, 4, "Repeated queue updates must not block the UI for multiple seconds")
    }

    func testWebKitTerminationReplacesPlayerOnceAndOffersBrowserFallback() async throws {
        let library = NativeLibraryModel()
        library.openDemo()
        let fixture = NativeLibraryFixture.snapshot
        let preferenceName = "tubeshuffle-ui-recovery-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: preferenceName))
        let session = NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
            index: 1, volume: 0.4, testHooks: .init(load: { _, _ in XCTFail("Recovery should keep the selected occurrence") },
                progress: { _ in (0, 100) }, draw: { 0.5 }))
        let savedQueue = try XCTUnwrap(library.savedQueue)
        var bounds: [String: CGRect] = [:]
        var openedURLs: [URL] = []
        let root = NativeLibraryView(library: library, preferences: preferences, session: session) { bounds = $0 }
            .environment(\.openURL, OpenURLAction { url in
                openedURLs.append(url)
                return .handled
            })
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 680),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.close()
            library.closeLibrary()
            preferences.removePersistentDomain(forName: preferenceName)
        }
        let original = session.coordinator.player.webView
        original.navigationDelegate?.webViewWebContentProcessDidTerminate?(original)
        for _ in 0..<50 {
            if let player = webViews(in: host).first, player !== original { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        let replacement = try XCTUnwrap(webViews(in: host).first)
        XCTAssertFalse(replacement === original)
        XCTAssertNil(original.navigationDelegate)
        XCTAssertNil(session.coordinator.player.onEvent)
        XCTAssertEqual(library.savedQueue, savedQueue)

        replacement.navigationDelegate?.webViewWebContentProcessDidTerminate?(replacement)
        for _ in 0..<50 where bounds["playback.openYouTube"] == nil {
            try await Task.sleep(for: .milliseconds(30))
        }
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(webViews(in: host).first === replacement, "A second failure must stop automatic reloads")
        let fallback = try XCTUnwrap(bounds["playback.openYouTube"])
        XCTAssertLessThanOrEqual(fallback.maxX, 480)
        XCTAssertLessThanOrEqual(fallback.maxY, 680)
        XCTAssertNotNil(bounds["playback.tryAgain"])
        func click(_ rect: CGRect) throws {
            let position = NSPoint(x: rect.midX, y: host.isFlipped ? rect.midY : host.bounds.height - rect.midY)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: host.convert(position, to: nil), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
                window.sendEvent(event)
            }
        }
        XCTAssertTrue(openedURLs.isEmpty, "A failure must never open the browser without an action")
        try click(fallback)
        XCTAssertEqual(openedURLs.last?.absoluteString, "https://www.youtube.com/watch?v=\(fixture.occurrences[1].youtubeId)")
        XCTAssertEqual(library.savedQueue, savedQueue)

        window.setContentSize(NSSize(width: 1180, height: 860))
        for _ in 0..<50 {
            if let row = bounds["queue.track.2"], row.minY >= 0, row.maxY <= 860, row.minX > 480 { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        try click(XCTUnwrap(bounds["queue.track.2"]))
        XCTAssertEqual(openedURLs.map(\.absoluteString), [1, 2].map { "https://www.youtube.com/watch?v=\(fixture.occurrences[$0].youtubeId)" })
        XCTAssertEqual(library.savedQueue?.index, 2)
        XCTAssertEqual(library.savedQueue?.occurrenceIDs, savedQueue.occurrenceIDs)
        XCTAssertEqual(library.snapshot.history, fixture.history)
    }

    func testRetryPlaysTheSelectedTrackWhenTheReplacementIsReady() async throws {
        let library = NativeLibraryModel()
        library.openDemo()
        let fixture = NativeLibraryFixture.snapshot
        let played = expectation(description: "The replacement receives Play")
        let session = NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
            testHooks: .init(load: { _, _ in XCTFail("Retry should start at the selected track") },
                progress: { _ in (0, 100) }, draw: { 0.5 }, play: { generation in
                    XCTAssertEqual(generation, 1)
                    played.fulfill()
                }))
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        session.coordinator.attach(window: window)
        session.coordinator.player.onEvent?(.webContentTerminated)
        XCTAssertTrue(session.coordinator.selectForBrowser(2))
        let retry = try XCTUnwrap(session.restarted(in: library, automatically: false))
        defer { retry.coordinator.stop(); library.closeLibrary() }
        XCTAssertEqual(retry.coordinator.index, 2)
        XCTAssertFalse(retry.coordinator.ready)
        retry.coordinator.attach(window: window)
        retry.coordinator.player.onEvent?(.ready(1))
        await fulfillment(of: [played], timeout: 2)
    }

    func testResizeFocusAndZoomKeepTheExistingPlayerAndOccurrence() async throws {
        let library = NativeLibraryModel()
        library.openDemo()
        let fixture = NativeLibraryFixture.snapshot
        let preferences = try XCTUnwrap(UserDefaults(suiteName: "tubeshuffle-ui-retention-\(UUID().uuidString)"))
        var loads = 0
        let session = NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
            testHooks: .init(load: { _, _ in loads += 1 }, progress: { _ in (0, 100) }, draw: { 0.5 }))
        let host = NSHostingView(rootView: NativeLibraryView(library: library, preferences: preferences, session: session))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { session.coordinator.stop(); window.close(); library.closeLibrary() }
        for (width, height, focus, zoom) in [(1280, 860, false, 1.0), (480, 680, false, 0.8), (480, 800, false, 1.25), (480, 680, true, 1.25), (1100, 720, true, 1.0), (1600, 1000, false, 1.0)] {
            preferences.set(focus, forKey: "native.focus")
            preferences.set(zoom, forKey: "native.interfaceZoom")
            window.setContentSize(NSSize(width: width, height: height))
            try await Task.sleep(nanoseconds: 150_000_000)
            host.layoutSubtreeIfNeeded()
            let players = webViews(in: host)
            XCTAssertEqual(players.count, 1)
            XCTAssertTrue(players.first === session.coordinator.player.webView)
            XCTAssertTrue(session.coordinator.player.webView.window === window)
            XCTAssertEqual(session.coordinator.player.webView.isHiddenOrHasHiddenAncestor, focus)
            XCTAssertEqual(session.coordinator.queueState.expectedGeneration, 1)
            XCTAssertEqual(session.coordinator.index, 0)
            XCTAssertFalse(session.coordinator.recoveryRequired)
        }
        XCTAssertEqual(loads, 0, "Layout, Focus and zoom must not request a media reload")
    }

    func testStageRestingAndRevealedRetainWebViewAndRevealRecovery() async throws {
        let library = NativeLibraryModel()
        library.openDemo()
        let fixture = NativeLibraryFixture.snapshot
        var loads = 0
        let session = NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
            testHooks: .init(load: { _, _ in loads += 1 }, progress: { _ in (48, 127) }, draw: { 0.5 }))
        let state = StageRevealTestState()
        var bounds: [String: CGRect] = [:]
        let size = NSSize(width: 480, height: 680)
        let host = NSHostingView(rootView: StageRevealTestHost(state: state, session: session, size: size) { bounds = $0 })
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { session.coordinator.stop(); window.close(); library.closeLibrary() }

        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        let restingVideo = try XCTUnwrap(bounds["video"])
        XCTAssertNil(bounds["viewControls"])
        XCTAssertNil(bounds["stage.title"])
        XCTAssertNil(bounds["stage.transportButtons"])
        XCTAssertNotNil(bounds["stage.author"])
        XCTAssertNotNil(bounds["stage.progressBar"])
        XCTAssertEqual(webViews(in: host).count, 1)
        XCTAssertTrue(webViews(in: host).first === session.coordinator.player.webView)

        state.chromeVisible = true
        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        let revealedVideo = try XCTUnwrap(bounds["video"])
        XCTAssertNotNil(bounds["viewControls"])
        XCTAssertNotNil(bounds["stage.title"])
        XCTAssertNotNil(bounds["stage.transportButtons"])
        XCTAssertEqual(revealedVideo.width, restingVideo.width, accuracy: 1)
        XCTAssertEqual(revealedVideo.height, restingVideo.height, accuracy: 1)
        XCTAssertEqual(webViews(in: host).count, 1)
        XCTAssertTrue(webViews(in: host).first === session.coordinator.player.webView)

        state.chromeVisible = false
        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        XCTAssertNil(bounds["viewControls"])
        XCTAssertNil(bounds["stage.transportButtons"])
        XCTAssertEqual(loads, 0, "Toggling Stage chrome must not request a media reload")

        session.coordinator.player.onEvent?(.webContentTerminated)
        try await Task.sleep(nanoseconds: 200_000_000)
        host.layoutSubtreeIfNeeded()
        XCTAssertNotNil(bounds["viewControls"], "Recovery state must reveal Stage controls even when unfocused")
        XCTAssertNotNil(bounds["playback.tryAgain"])
    }

    func testCommandZoomWithWebViewFocusedAndWindowCloseStopsThePlayer() async throws {
        let library = NativeLibraryModel()
        library.openDemo()
        let fixture = NativeLibraryFixture.snapshot
        let preferences = try XCTUnwrap(UserDefaults(suiteName: "tubeshuffle-ui-zoom-\(UUID().uuidString)"))
        let session = NativeListeningSession(items: fixture.occurrences, playlist: fixture.playlists[0], library: library,
            testHooks: .init(load: { _, _ in XCTFail("Zoom must not reload media") }, progress: { _ in (0, 100) }, draw: { 0.5 }))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 800), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: NativeLibraryView(library: library, preferences: preferences, session: session))
        window.contentView = host
        window.orderBack(nil)
        defer { session.coordinator.stop(); window.close(); library.closeLibrary() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 150_000_000)
        window.makeFirstResponder(session.coordinator.player.webView)
        for (characters, modifiers, expected) in [
            ("-", NSEvent.ModifierFlags.command, 0.9),
            ("-", .command, 0.8), ("-", .command, 0.8),
            ("=", .command, 0.9), ("+", [.command, .shift], 1.0),
            ("+", .command, 1.1), ("+", .command, 1.25), ("+", .command, 1.25),
            ("0", .command, 1.0), ("-", [], 1.0), ("-", [.command, .option], 1.0)
        ] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: 0))
            NSApp.sendEvent(event)
            try await Task.sleep(nanoseconds: 80_000_000)
            XCTAssertEqual(preferences.double(forKey: "native.interfaceZoom"), expected, accuracy: 0.001, characters)
        }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        window.beginSheet(sheet, completionHandler: { _ in })
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "-", charactersIgnoringModifiers: "-", isARepeat: false, keyCode: 0))
        NSApp.sendEvent(event)
        XCTAssertEqual(preferences.double(forKey: "native.interfaceZoom"), 1)
        window.endSheet(sheet); sheet.close()
        window.close()
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertNil(session.coordinator.player.onEvent, "Closing the native window must tear down the media bridge")
        XCTAssertNil(session.coordinator.onNaturalCompletion)
        XCTAssertFalse(session.coordinator.canTransport)
        XCTAssertFalse(library.isOpen)
    }

    private func webViews(in view: NSView) -> [WKWebView] {
        if let player = view as? WKWebView { return [player] }
        return view.subviews.flatMap { webViews(in: $0) }
    }

    func testVolumeUsesAcceptedGenerationAndDoesNotInventPlayback() async {
        var commands: [(Double, Int)] = []
        let completed = expectation(description: "volume command")
        let hooks = PlayerCoordinator.TestHooks(load: { _, _ in }, progress: { _ in (0, 100) }, draw: { 0.5 }, volume: { value, generation in
            commands.append((value, generation)); completed.fulfill()
        })
        let subject = PlayerCoordinator(testHooks: hooks)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        subject.attach(window: window)
        subject.setVolume(0.2)
        XCTAssertTrue(commands.isEmpty)
        subject.player.onEvent?(.ready(1))
        subject.player.onEvent?(.state(1, 2))
        subject.setVolume(0.4)
        await fulfillment(of: [completed], timeout: 1)
        XCTAssertEqual(commands.first?.0, 0.4)
        XCTAssertEqual(commands.first?.1, 1)
        XCTAssertFalse(subject.isPlaying)
        XCTAssertEqual(subject.volume, 0.4)
        subject.stop()
        withExtendedLifetime(window) {}
    }
}

@MainActor
private struct StageRevealTestHost: View {
    @ObservedObject var state: StageRevealTestState
    let session: NativeListeningSession
    let size: NSSize
    let observeBounds: ([String: CGRect]) -> Void

    var body: some View {
        let metrics = NativePlayerLayout(width: size.width, height: size.height, stage: state.stage, focus: state.focus, showArtwork: state.showArtwork, scale: 1)
        NativeLiveDeck(
            coordinator: session.coordinator,
            session: session,
            showArtwork: $state.showArtwork,
            focus: $state.focus,
            stage: $state.stage,
            metrics: metrics,
            demo: true,
            restart: { _ in },
            stageChromeVisible: state.chromeVisible
        )
        .frame(width: metrics.stageDeckWidth)
        .frame(width: size.width, height: size.height, alignment: .center)
        .coordinateSpace(name: "native.window")
        .onPreferenceChange(NativeUIBounds.self) { observeBounds($0) }
    }
}

@MainActor
private final class StageRevealTestState: ObservableObject {
    @Published var chromeVisible = false
    @Published var focus = false
    @Published var showArtwork = true
    @Published var stage = true
}

@MainActor
private final class QueueInteractionState: ObservableObject {
    @Published var reversed = false
    @Published var enabled = true
    var selections: [OccurrenceID] = []
}

@MainActor
private struct QueueInteractionView: View {
    @ObservedObject var state: QueueInteractionState
    let items: [LibraryOccurrence]
    var body: some View {
        let displayed = state.reversed ? Array(items.reversed()) : items
        NativeQueueCard(items: displayed, currentIndex: nil, showArtwork: false, demo: true, height: 400,
                        canSelect: state.enabled, select: { state.selections.append(displayed[$0].id) })
    }
}

@MainActor
private final class QueueStressState: ObservableObject {
    @Published var tick = 0
}

@MainActor
private struct QueueStressView: View {
    @ObservedObject var state: QueueStressState
    let items: [LibraryOccurrence]
    var body: some View {
        NativeQueueCard(items: items.map { $0 }, currentIndex: state.tick, showArtwork: false, demo: true,
                        height: 500, canSelect: true, status: "Synthetic \(state.tick)", select: { _ in })
    }
}

private actor DelayedPersonalImportTransport: APITransport {
    private(set) var started = false
    private var pending: CheckedContinuation<(Data, URLResponse), Never>?
    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        started = true
        return await withCheckedContinuation { continuation in
            pending = continuation
        }
    }
    func release() {
        let url = URL(string: "https://personal.example/api/youtube/playlist")!
        let body = Data(#"{"id":"PLSyntheticImport0001","title":"Synthetic","description":null,"thumbnail":null,"channelTitle":null,"videoCount":0,"videos":[]}"#.utf8)
        pending?.resume(returning: (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [:])!))
        pending = nil
    }
}
