import XCTest
@testable import TubeShuffle

final class LibraryQueueBuilderTests: XCTestCase {
    private func playlist(_ id: String = "p") -> LibraryPlaylist {
        LibraryPlaylist(id: PlaylistID(id), youtubeId: "yt", title: "Playlist", description: nil,
                        thumbnail: nil, channelTitle: nil, videoCount: 0, createdAt: "", updatedAt: "")
    }

    private func occurrence(_ id: String, playlist: String = "p", title: String = "Title",
                            channel: String = "Channel", description: String? = nil,
                            tags: [String]? = nil, category: String? = nil,
                            duration: Double = 0, position: Int = 42,
                            publishedAt: String? = "date") -> LibraryOccurrence {
        LibraryOccurrence(id: OccurrenceID(id), playlistId: PlaylistID(playlist), youtubeId: "same-video",
                          title: title, channelTitle: channel, thumbnail: "thumb", duration: duration,
                          position: position, viewCount: 123, likeCount: 45, description: description,
                          tags: tags, categoryId: category, publishedAt: publishedAt)
    }

    private func watched(_ id: String, playlist: String = "p", completed: Bool = true) -> LibraryHistoryEvent {
        LibraryHistoryEvent(id: HistoryID("event-" + id), playlistId: PlaylistID(playlist),
                            videoId: OccurrenceID(id), watchedAt: "", watchedSeconds: 1, completed: completed)
    }

    func testNormalShuffleFiltersOccurrencesWithoutDeduplicatingOrMutating() {
        let a = occurrence("a"), b = occurrence("b"), c = occurrence("c")
        let other = occurrence("other", playlist: "other")
        let snapshot = LibrarySnapshot(playlists: [playlist(), playlist("other")],
                                       occurrences: [a, other, b, c], history: [watched("b"), watched("c", completed: false)])
        let before = snapshot
        var draws = 0
        let all = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .normal,
                                            excludeWatched: false) { draws += 1; return 0 }
        XCTAssertEqual(all, [b, c, a])
        XCTAssertEqual(draws, 2)
        draws = 0
        let unwatched = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .normal,
                                                  excludeWatched: true) { draws += 1; return 0 }
        XCTAssertEqual(unwatched, [c, a])
        XCTAssertEqual(draws, 1)
        XCTAssertEqual(snapshot, before)
    }

    func testSmartUsesFilteredIndicesAndAllMetadata() {
        let a = occurrence("a", title: "hard", duration: 120)
        let b = occurrence("b", title: "sad", duration: 500)
        let c = occurrence("c", title: "chill", duration: 300)
        let snapshot = LibrarySnapshot(playlists: [playlist()], occurrences: [a, b, c], history: [watched("b")])
        let before = snapshot
        let result = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .smart,
                                               excludeWatched: true) { 0 }
        XCTAssertEqual(result, [c, a])
        XCTAssertEqual(Set(result.map(\.id)), Set([a.id, c.id]))
        XCTAssertEqual(snapshot, before)

        let rich = occurrence("rich", title: "Ti\u{301}tle", channel: "Canal", description: "Descrição",
                              tags: ["alegre", "lofi"], category: "10", duration: 123)
        let input = LibraryQueueBuilder.energyInput(rich)
        XCTAssertEqual(Array(input.title.unicodeScalars), Array(rich.title.unicodeScalars))
        XCTAssertEqual(input.channelTitle, rich.channelTitle)
        XCTAssertEqual(input.description, rich.description)
        XCTAssertEqual(input.tags, rich.tags)
        XCTAssertEqual(input.categoryId, rich.categoryId)
        XCTAssertEqual(input.duration, rich.duration)
    }

    func testSmartDrawsAreDeterministicWithWatchedFilterDisabled() {
        let a = occurrence("a"), b = occurrence("b"), c = occurrence("c")
        let snapshot = LibrarySnapshot(playlists: [playlist()], occurrences: [a, b, c], history: [watched("b")])
        var draws = 0
        let result = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .smart,
                                               excludeWatched: false) { draws += 1; return 0 }
        XCTAssertEqual(result, [b, c, a])
        XCTAssertEqual(draws, 2)
    }

    func testSmartMatchesShuffleV1OnFilteredCandidatesWithVariedDraws() {
        let hype1 = occurrence("hype1", title: "hard")
        let chill1 = occurrence("chill1", title: "chill")
        let sad1 = occurrence("sad1", title: "sad")
        let hype2 = occurrence("hype2", title: "hype")
        let chill2 = occurrence("chill2", title: "calm")
        let sad2 = occurrence("sad2", title: "lonely")
        let excluded = occurrence("excluded", title: "party")
        let other = occurrence("other", playlist: "other", title: "hard")
        let candidates = [hype1, chill1, sad1, hype2, chill2, sad2]
        let snapshot = LibrarySnapshot(playlists: [playlist(), playlist("other")],
                                       occurrences: [hype1, excluded, chill1, other, sad1, hype2, chill2, sad2],
                                       history: [watched("excluded"), watched("chill1", completed: false)])
        let inputs = candidates.map {
            EnergyTrackInput(title: $0.title, channelTitle: $0.channelTitle, description: $0.description,
                             tags: $0.tags, categoryId: $0.categoryId, duration: $0.duration)
        }
        XCTAssertEqual(Set(inputs.map { ShuffleV1.classify($0).bucket }), Set([.hype, .chill, .melancholy]))

        let values = [0.12, 0.76, 0.49, 0.94]
        var expectedDraws = 0
        let indices = ShuffleV1.smartShuffle(inputs) {
            defer { expectedDraws += 1 }
            return values[expectedDraws % values.count]
        }
        var actualDraws = 0
        let actual = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .smart,
                                               excludeWatched: true) {
            defer { actualDraws += 1 }
            return values[actualDraws % values.count]
        }
        XCTAssertEqual(actual, indices.map { candidates[$0] })
        XCTAssertEqual(expectedDraws, 3)
        XCTAssertEqual(actualDraws, expectedDraws)
    }

    func testInOrderFollowsPlaylistPositionsWithoutDrawing() {
        // Library order differs from playlist order, as after a refresh adds tracks.
        let first = occurrence("first", position: 0), second = occurrence("second", position: 1)
        let third = occurrence("third", position: 2), tiedA = occurrence("tied-a", position: 3)
        let tiedB = occurrence("tied-b", position: 3), other = occurrence("other", playlist: "other", position: 0)
        let snapshot = LibrarySnapshot(playlists: [playlist(), playlist("other")],
                                       occurrences: [third, tiedB, other, first, tiedA, second],
                                       history: [watched("second"), watched("third", completed: false)])
        let before = snapshot
        let failDraw: () -> Double = { XCTFail("In order must not shuffle"); return 0 }
        XCTAssertEqual(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .inOrder,
                                                 excludeWatched: false, draw: failDraw),
                       [first, second, third, tiedB, tiedA], "Equal positions keep their library order")
        XCTAssertEqual(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: .inOrder,
                                                 excludeWatched: true, draw: failDraw),
                       [first, third, tiedB, tiedA], "Skip watched leaves out completed tracks only")
        XCTAssertEqual(snapshot, before)
    }

    func testNoSelectionMissingPlaylistEmptyAndAllWatchedConsumeNoDraws() {
        let a = occurrence("a")
        let snapshot = LibrarySnapshot(playlists: [playlist()], occurrences: [a], history: [watched("a")])
        let emptyPlaylist = LibrarySnapshot(playlists: [playlist()], occurrences: [], history: [])
        let orphan = LibrarySnapshot(playlists: [], occurrences: [a], history: [])
        let failDraw: () -> Double = { XCTFail("Unexpected draw"); return 0 }
        for mode in [LibraryQueueBuilder.Mode.normal, .smart, .inOrder] {
            XCTAssertTrue(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: nil, mode: mode, excludeWatched: false, draw: failDraw).isEmpty)
            XCTAssertTrue(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("missing"), mode: mode, excludeWatched: false, draw: failDraw).isEmpty)
            XCTAssertTrue(LibraryQueueBuilder.build(snapshot: .empty, playlistId: PlaylistID("p"), mode: mode, excludeWatched: false, draw: failDraw).isEmpty)
            XCTAssertTrue(LibraryQueueBuilder.build(snapshot: emptyPlaylist, playlistId: PlaylistID("p"), mode: mode, excludeWatched: false, draw: failDraw).isEmpty)
            XCTAssertTrue(LibraryQueueBuilder.build(snapshot: orphan, playlistId: PlaylistID("p"), mode: mode, excludeWatched: false, draw: failDraw).isEmpty)
            XCTAssertTrue(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: mode, excludeWatched: true, draw: failDraw).isEmpty)
        }
    }

    func testExactUnicodePlaylistAndOccurrenceIdentity() {
        let composed = "\u{e9}", decomposed = "e\u{301}"
        let a = occurrence(composed, playlist: composed)
        let b = occurrence(decomposed, playlist: composed)
        let c = occurrence(composed, playlist: decomposed)
        let snapshot = LibrarySnapshot(playlists: [playlist(composed), playlist(decomposed)], occurrences: [a, b, c],
                                       history: [watched(composed, playlist: composed)])
        for mode in [LibraryQueueBuilder.Mode.normal, .smart, .inOrder] {
            XCTAssertEqual(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID(composed), mode: mode, excludeWatched: true) { 0 }, [b])
            XCTAssertEqual(LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID(decomposed), mode: mode, excludeWatched: true) { 0 }, [c])
        }
    }

    func testPublicationDateParsingFormattingAndAgeCutoff() throws {
        XCTAssertEqual(PublicationDate.shortLabel("2020-01-02T00:00:00.000Z"), "Jan 2, 2020")
        XCTAssertEqual(PublicationDate.shortLabel("2024-11-30T23:59:59Z"), "Nov 30, 2024")
        XCTAssertEqual(PublicationDate.shortLabel("2020-01-02T01:00:00+02:00"), "Jan 1, 2020")
        XCTAssertNil(PublicationDate.shortLabel(nil))
        XCTAssertNil(PublicationDate.shortLabel("not-a-date"))
        XCTAssertNil(PublicationDate.shortLabel("2020-02-31T00:00:00Z"))
        XCTAssertNil(PublicationDate.shortLabel("2020-01-02T00:00:00-00:00"))

        let reference = try XCTUnwrap(PublicationDate.parse("2026-11-30T12:00:00.000Z"))
        XCTAssertTrue(PublicationDate.isWithinLastYears(5, publishedAt: "2021-11-30T12:00:00.000Z", referenceDate: reference))
        XCTAssertFalse(PublicationDate.isWithinLastYears(5, publishedAt: "2021-11-30T11:59:59.000Z", referenceDate: reference))
        XCTAssertTrue(PublicationDate.isWithinLastYears(5, publishedAt: "2025-05-01T00:00:00.000Z", referenceDate: reference))
        XCTAssertFalse(PublicationDate.isWithinLastYears(5, publishedAt: "2018-01-01T00:00:00.000Z", referenceDate: reference))
        XCTAssertFalse(PublicationDate.isWithinLastYears(5, publishedAt: nil, referenceDate: reference))
    }

    func testMaxAgeYearsFilterCombinesWithModesAndSkipWatched() throws {
        let reference = try XCTUnwrap(PublicationDate.parse("2026-11-30T12:00:00.000Z"))
        let recentA = occurrence("recent-a", position: 0, publishedAt: "2025-06-15T12:00:00.000Z")
        let recentB = occurrence("recent-b", position: 1, publishedAt: "2022-03-10T18:00:00.000Z")
        let old = occurrence("old", position: 2, publishedAt: "2019-01-01T00:00:00.000Z")
        let unknown = occurrence("unknown", position: 3, publishedAt: nil)
        let snapshot = LibrarySnapshot(playlists: [playlist()],
                                       occurrences: [recentA, recentB, old, unknown],
                                       history: [watched("recent-a")])

        for mode in [LibraryQueueBuilder.Mode.normal, .smart, .inOrder] {
            let within5 = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: mode,
                                                    excludeWatched: false, maxAgeYears: 5, referenceDate: reference) { 0 }
            XCTAssertEqual(Set(within5.map(\.id)), Set([recentA.id, recentB.id]))

            let unwatchedWithin5 = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: mode,
                                                             excludeWatched: true, maxAgeYears: 5, referenceDate: reference) { 0 }
            XCTAssertEqual(unwatchedWithin5, [recentB])

            let failDraw: () -> Double = { XCTFail("Empty age-filtered pool consumes no draws"); return 0 }
            let within1 = LibraryQueueBuilder.build(snapshot: snapshot, playlistId: PlaylistID("p"), mode: mode,
                                                    excludeWatched: false, maxAgeYears: 1, referenceDate: reference, draw: failDraw)
            XCTAssertTrue(within1.isEmpty)
        }
    }
}
