import Foundation

// Pure queue construction: indices always refer to the filtered occurrence array,
// not to YouTube IDs or positions in the original snapshot.
enum LibraryQueueBuilder {
    /// `inOrder` does not shuffle: the queue keeps the playlist's own order.
    enum Mode { case normal, smart, inOrder }

    /// Returns the occurrences of `playlistId` that pass the active filters,
    /// preserving snapshot order. When `maxAgeYears` is set, only videos with a
    /// valid `publishedAt` within the last `maxAgeYears` years are kept.
    static func filteredOccurrences(snapshot: LibrarySnapshot, playlistId: PlaylistID?,
                                    excludeWatched: Bool, maxAgeYears: Int? = nil,
                                    referenceDate: Date = Date()) -> [LibraryOccurrence] {
        guard let playlistId = playlistId,
              snapshot.playlists.contains(where: { $0.id == playlistId }) else { return [] }
        let base = excludeWatched
            ? snapshot.unwatchedOccurrences(for: playlistId)
            : snapshot.occurrences.filter { $0.playlistId == playlistId }
        guard let maxAgeYears, maxAgeYears > 0 else { return base }
        return base.filter {
            PublicationDate.isWithinLastYears(maxAgeYears, publishedAt: $0.publishedAt, referenceDate: referenceDate)
        }
    }

    /// Each value returned by `draw` must be finite and in [0, 1).
    static func build(snapshot: LibrarySnapshot, playlistId: PlaylistID?, mode: Mode,
                      excludeWatched: Bool, maxAgeYears: Int? = nil,
                      referenceDate: Date = Date(), draw: () -> Double) -> [LibraryOccurrence] {
        let candidates = filteredOccurrences(snapshot: snapshot, playlistId: playlistId,
                                             excludeWatched: excludeWatched, maxAgeYears: maxAgeYears,
                                             referenceDate: referenceDate)
        let indices: [Int]
        switch mode {
        case .normal:
            indices = ShuffleV1.randomShuffle(count: candidates.count, draw: draw)
        case .smart:
            indices = ShuffleV1.smartShuffle(candidates.map(energyInput), draw: draw)
        case .inOrder:
            // Playlist positions, as the playlist page lists them; ties keep
            // their library order. Nothing is drawn.
            indices = candidates.indices.sorted {
                let lhs = candidates[$0].position, rhs = candidates[$1].position
                return lhs == rhs ? $0 < $1 : lhs < rhs
            }
        }
        // Fail explicitly if the algorithm ever violates its permutation contract.
        precondition(indices.count == candidates.count && Set(indices) == Set(candidates.indices),
                     "Shuffle must return a permutation of candidate indices")
        return indices.map { candidates[$0] }
    }

    static func energyInput(_ occurrence: LibraryOccurrence) -> EnergyTrackInput {
        EnergyTrackInput(title: occurrence.title, channelTitle: occurrence.channelTitle,
                         description: occurrence.description, tags: occurrence.tags,
                         categoryId: occurrence.categoryId, duration: occurrence.duration)
    }
}
