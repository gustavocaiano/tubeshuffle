import SwiftUI

/// One saved playlist in Cards view on the home grid. Clicking the card opens
/// and starts listening; hover reveals subtle quick actions and the menu holds
/// refresh, YouTube link and removal.
struct NativePlaylistCard: View {
    let playlist: LibraryPlaylist
    let count: Int
    let firstVideoID: String
    let showArtwork: Bool
    let demo: Bool
    /// The player of the queue taken from this playlist, if one is playing or paused.
    let session: PlayerCoordinator?
    let refreshing: Bool
    let canRefresh: Bool
    let canRemove: Bool
    /// The chosen queue mode is In order, so opening plays instead of shuffling.
    var inOrder = false
    /// Optional active age filter badge for this playlist (e.g. "< 5y").
    var filterBadge: String? = nil
    let open: () -> Void
    let refresh: () -> Void
    let remove: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var playing: Bool { session != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 10) {
                    artwork.frame(height: 118).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playlist.title).font(.system(size: 14, weight: .semibold)).lineLimit(2, reservesSpace: true)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text(playlist.channelTitle ?? "YouTube playlist").font(.system(size: 11))
                                .foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
                            if let filterBadge {
                                Text(filterBadge)
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                        }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("\(playlist.title), \(count) videos")
                .accessibilityHint(playing ? "Returns to the playlist that is playing."
                    : inOrder ? "Plays this playlist in order from its first track." : "Shuffles this playlist and starts listening.")
            HStack(spacing: 6) {
                NativeHoverActionButton(
                    symbol: playing ? "waveform" : (inOrder ? "list.number" : "shuffle"),
                    label: playing ? "Now playing" : (inOrder ? "Play in order" : "Shuffle & Play"),
                    prominent: playing || hovered,
                    compact: true,
                    action: open
                ).disabled(count == 0 && !playing)
                Spacer(minLength: 4)
                if !demo {
                    NativeHoverActionButton(
                        symbol: "arrow.clockwise",
                        label: refreshing ? "Updating…" : "Refresh",
                        helpText: "Refresh tracks from YouTube",
                        spinning: refreshing,
                        compact: true,
                        action: refresh
                    ).disabled(!canRefresh)
                }
                Menu {
                    if !demo {
                        Button(refreshing ? "Refreshing…" : "Refresh from YouTube", action: refresh).disabled(!canRefresh)
                        if let url = URL(string: "https://www.youtube.com/playlist?list=\(playlist.youtubeId)") {
                            Link("Open on YouTube", destination: url)
                        }
                        Divider()
                    }
                    Button(role: .destructive, action: remove) {
                        Label("Remove from library", systemImage: "trash")
                    }.disabled(!canRemove)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.065), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.10)))
                }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("More actions for \(playlist.title)")
            }
        }
        .padding(12)
        .modifier(NativeCard(radius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(hovered ? 0.22 : 0), lineWidth: 1))
        .onHover { inside in
            if reduceMotion { hovered = inside }
            else { withAnimation(.easeOut(duration: 0.16)) { hovered = inside } }
        }
        .contextMenu {
            Button(playing ? "Open player" : (inOrder ? "Play in order" : "Shuffle & Play"), action: open)
                .disabled(count == 0 && !playing)
            if !demo {
                Button("Refresh from YouTube", action: refresh).disabled(!canRefresh)
                if let url = URL(string: "https://www.youtube.com/playlist?list=\(playlist.youtubeId)") {
                    Link("Open on YouTube", destination: url)
                }
            }
            Divider()
            Button(role: .destructive, action: remove) {
                Label("Remove from library", systemImage: "trash")
            }.disabled(!canRemove)
        }
    }

    private var artwork: some View {
        ZStack(alignment: .bottomTrailing) {
            if showArtwork {
                NativeArtwork(videoID: firstVideoID, thumbnail: playlist.thumbnail ?? "", bundledDemo: demo, radius: 14)
            } else {
                ZStack {
                    Color.white.opacity(0.06)
                    Image(systemName: "music.note.list").font(.title2).foregroundStyle(.white.opacity(0.35))
                }.clipShape(RoundedRectangle(cornerRadius: 14))
            }
            Text("\(count) videos").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.72), in: Capsule()).padding(8)
            if refreshing || playing {
                HStack(spacing: 6) {
                    if refreshing {
                        ProgressView().controlSize(.small)
                        Text("Updating").font(.system(size: 10, weight: .semibold))
                    } else if let session {
                        NativePlaybackState(coordinator: session)
                    }
                }.padding(.horizontal, 8).padding(.vertical, 5).background(.black.opacity(0.72), in: Capsule())
                    .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// Compact list row representation of one saved playlist when List layout is selected.
struct NativePlaylistRow: View {
    let playlist: LibraryPlaylist
    let count: Int
    let firstVideoID: String
    let showArtwork: Bool
    let demo: Bool
    let session: PlayerCoordinator?
    let refreshing: Bool
    let canRefresh: Bool
    let canRemove: Bool
    var inOrder = false
    var filterBadge: String? = nil
    let open: () -> Void
    let refresh: () -> Void
    let remove: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var playing: Bool { session != nil }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    if showArtwork {
                        NativeArtwork(videoID: firstVideoID, thumbnail: playlist.thumbnail ?? "", bundledDemo: demo, radius: 9)
                            .frame(width: 48, height: 36)
                            .overlay {
                                if refreshing {
                                    ZStack { Color.black.opacity(0.55); ProgressView().controlSize(.small) }
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                } else if playing {
                                    ZStack { Color.black.opacity(0.45); Image(systemName: "waveform").font(.system(size: 14, weight: .bold)) }
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                }
                            }
                    } else {
                        ZStack {
                            Color.white.opacity(0.07)
                            if refreshing { ProgressView().controlSize(.small) }
                            else { Image(systemName: playing ? "waveform" : "music.note.list").font(.system(size: 14)).foregroundStyle(.white.opacity(playing ? 1 : 0.65)) }
                        }.frame(width: 38, height: 36).clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(playlist.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            if let session {
                                NativePlaybackState(coordinator: session)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                            if let filterBadge {
                                Text(filterBadge)
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.white.opacity(0.12), in: Capsule())
                            }
                        }
                        Text("\(playlist.channelTitle ?? "YouTube playlist") · \(count) video\(count == 1 ? "" : "s")")
                            .font(.system(size: 11)).foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(playlist.title), \(count) videos")
            .accessibilityHint(playing ? "Returns to the playlist that is playing."
                : inOrder ? "Plays this playlist in order from its first track." : "Shuffles this playlist and starts listening.")

            HStack(spacing: 6) {
                NativeHoverActionButton(
                    symbol: playing ? "waveform" : (inOrder ? "list.number" : "shuffle"),
                    label: playing ? "Open" : (inOrder ? "Play" : "Shuffle"),
                    prominent: playing || hovered,
                    compact: true,
                    action: open
                ).disabled(count == 0 && !playing)
                if !demo {
                    NativeHoverActionButton(
                        symbol: "arrow.clockwise",
                        label: refreshing ? "Updating…" : "Refresh",
                        helpText: "Refresh tracks from YouTube",
                        spinning: refreshing,
                        compact: true,
                        action: refresh
                    ).disabled(!canRefresh)
                }
                NativeHoverActionButton(
                    symbol: "trash",
                    label: "Remove",
                    helpText: "Remove this playlist from your local library",
                    destructive: true,
                    compact: true,
                    action: remove
                ).disabled(!canRemove)
                if !demo, let url = URL(string: "https://www.youtube.com/playlist?list=\(playlist.youtubeId)") {
                    Menu {
                        Link("Open on YouTube", destination: url)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .frame(width: 28, height: 30)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("More actions for \(playlist.title)")
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Color.white.opacity(hovered ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 12))
        .onHover { inside in
            if reduceMotion { hovered = inside }
            else { withAnimation(.easeOut(duration: 0.14)) { hovered = inside } }
        }
        .contextMenu {
            Button(playing ? "Open player" : (inOrder ? "Play in order" : "Shuffle & Play"), action: open)
                .disabled(count == 0 && !playing)
            if !demo {
                Button("Refresh from YouTube", action: refresh).disabled(!canRefresh)
                if let url = URL(string: "https://www.youtube.com/playlist?list=\(playlist.youtubeId)") {
                    Link("Open on YouTube", destination: url)
                }
            }
            Divider()
            Button(role: .destructive, action: remove) {
                Label("Remove from library", systemImage: "trash")
            }.disabled(!canRemove)
        }
    }
}

/// Shows live progress and per-playlist diff results for an Update All job.
struct NativeRefreshJobBanner: View {
    let job: NativeRefreshAllJob
    let cancel: () -> Void
    let rerun: () -> Void
    let dismiss: () -> Void
    @State private var expanded = true

    private var statusColor: Color {
        if job.isRunning { return .white }
        if job.failedCount > 0 { return Color(red: 1, green: 0.62, blue: 0.42) }
        if job.cancelled || job.skippedCount > 0 { return .yellow.opacity(0.85) }
        return Color(red: 0.48, green: 0.90, blue: 0.64)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if job.isRunning {
                    ProgressView().controlSize(.small).frame(width: 18, height: 18)
                } else {
                    Image(systemName: job.failedCount > 0 ? "exclamationmark.triangle.fill" : (job.cancelled ? "stop.circle.fill" : "checkmark.circle.fill"))
                        .font(.system(size: 16)).foregroundStyle(statusColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.isRunning ? "Updating all playlists" : "Playlist update job")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    Text(job.summaryLine)
                        .font(.system(size: 13, weight: .medium)).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    NativeHoverActionButton(
                        symbol: expanded ? "chevron.up" : "chevron.down",
                        label: expanded ? "Hide details" : "Details",
                        compact: true
                    ) { expanded.toggle() }
                    if job.isRunning {
                        NativeHoverActionButton(symbol: "xmark", label: "Stop", destructive: true, compact: true, action: cancel)
                    } else {
                        NativeHoverActionButton(symbol: "arrow.clockwise", label: "Run again", compact: true, action: rerun)
                        NativeHoverActionButton(symbol: "xmark", label: "Dismiss", compact: true, action: dismiss)
                    }
                }
            }
            if job.isRunning {
                ProgressView(value: Double(job.completedCount), total: Double(max(1, job.totalCount)))
                    .tint(.white)
            }
            if expanded {
                Rectangle().fill(NativeUIStyle.border).frame(height: 1)
                ScrollView(.vertical) {
                    VStack(spacing: 6) {
                        ForEach(job.entries) { entry in
                            HStack(spacing: 8) {
                                entryIcon(entry.status).frame(width: 16)
                                Text(entry.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(entry.detailText)
                                    .font(.system(size: 11, weight: isHighlighted(entry.status) ? .semibold : .regular))
                                    .foregroundStyle(entryTextColor(entry.status))
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }.frame(maxHeight: min(180, max(32, CGFloat(job.entries.count) * 28)))
            }
        }
        .padding(14)
        .modifier(NativeCard(radius: 18))
        .nativeBounds("refreshJob")
    }

    private func isHighlighted(_ status: NativeRefreshAllJob.Entry.Status) -> Bool {
        if case .updated = status { return true }
        return false
    }

    private func entryTextColor(_ status: NativeRefreshAllJob.Entry.Status) -> Color {
        switch status {
        case .pending, .upToDate, .cancelled: return NativeUIStyle.secondary
        case .running: return .white
        case .updated: return Color(red: 0.56, green: 0.94, blue: 0.70)
        case .skipped: return .yellow.opacity(0.85)
        case .failed: return Color(red: 1, green: 0.54, blue: 0.50)
        }
    }

    @ViewBuilder
    private func entryIcon(_ status: NativeRefreshAllJob.Entry.Status) -> some View {
        switch status {
        case .pending:
            Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(.white.opacity(0.35))
        case .running:
            ProgressView().controlSize(.mini)
        case .upToDate:
            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.50))
        case .updated:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color(red: 0.56, green: 0.94, blue: 0.70))
        case .skipped:
            Image(systemName: "minus.circle").font(.system(size: 12)).foregroundStyle(.yellow.opacity(0.85))
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color(red: 1, green: 0.54, blue: 0.50))
        case .cancelled:
            Image(systemName: "xmark.circle").font(.system(size: 11)).foregroundStyle(.white.opacity(0.40))
        }
    }
}

/// Consolidated local preferences sheet (⌘,).
struct NativePreferencesView: View {
    @Binding var playlistLayout: String
    @Binding var mode: Int
    @Binding var excludeWatched: Bool
    @Binding var showArtwork: Bool
    @Binding var focus: Bool
    @Binding var zoom: Double
    let width: CGFloat
    let openShortcuts: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var selectedLayout: NativePlaylistLayoutMode {
        NativePlaylistLayoutMode(rawValue: playlistLayout) ?? .cards
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Preferences", systemImage: "slider.horizontal.3").font(.title3.bold())
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(NativeActionStyle(prominent: true))
                    .keyboardShortcut(.cancelAction)
            }

            VStack(alignment: .leading, spacing: 10) {
                preferenceRow(title: "Playlists view", subtitle: "Show playlists as cards or a list.") {
                    HStack(spacing: 3) {
                        ForEach(NativePlaylistLayoutMode.allCases, id: \.rawValue) { option in
                            NativeSegmentedOptionButton(
                                symbol: option.symbol,
                                label: option.title,
                                selected: selectedLayout == option,
                                compact: true
                            ) { playlistLayout = option.rawValue }
                        }
                    }.padding(3).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(NativeUIStyle.border))
                }

                Rectangle().fill(NativeUIStyle.border).frame(height: 1)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Default queue order").font(.system(size: 13, weight: .medium))
                    HStack(spacing: 3) {
                        modeChip("Normal", symbol: "shuffle", value: 0)
                        modeChip("Smart", symbol: "sparkles", value: 1)
                        modeChip("In order", symbol: "list.number", value: 2)
                    }.padding(3).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(NativeUIStyle.border))
                }

                Rectangle().fill(NativeUIStyle.border).frame(height: 1)

                preferenceRow(title: "Skip watched tracks", subtitle: "Exclude completed tracks from new queues.") {
                    Toggle("", isOn: $excludeWatched).toggleStyle(NativeSwitch()).accessibilityLabel("Skip watched tracks")
                }

                preferenceRow(title: "Show artwork", subtitle: "Display thumbnails across the app.") {
                    Toggle("", isOn: $showArtwork).toggleStyle(NativeSwitch()).accessibilityLabel("Show artwork")
                }

                preferenceRow(title: "Focus mode", subtitle: "Hide video for a quieter listening view.") {
                    Toggle("", isOn: $focus).toggleStyle(NativeSwitch()).accessibilityLabel("Focus mode")
                }

                Rectangle().fill(NativeUIStyle.border).frame(height: 1)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Interface zoom").font(.system(size: 13, weight: .medium))
                    HStack(spacing: 6) {
                        ForEach(NativeInterfaceZoom.levels, id: \.self) { level in
                            let selected = abs(NativeInterfaceZoom.clamped(zoom) - level) < 0.01
                            Button("\(Int(round(level * 100)))%") { zoom = level }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 10).frame(height: 26)
                                .foregroundStyle(selected ? .black : .white.opacity(0.75))
                                .background(selected ? Color.white : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
            .padding(14)
            .modifier(NativeCard(radius: 16))

            HStack {
                Button { dismiss(); openShortcuts() } label: {
                    Label("Shortcuts & media keys", systemImage: "keyboard")
                }.buttonStyle(NativeActionStyle())
                Spacer()
                Text("Preferences stay on this Mac.").font(.caption).foregroundStyle(NativeUIStyle.secondary)
            }
        }
        .padding(20)
        .frame(width: width)
        .background(NativeUIStyle.background)
        .foregroundStyle(.white)
        .tint(.white)
    }

    private func modeChip(_ title: String, symbol: String, value: Int) -> some View {
        NativeSegmentedOptionButton(symbol: symbol, label: title, selected: mode == value, compact: true) {
            mode = value
        }
    }

    private func preferenceRow<Control: View>(title: String, subtitle: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(NativeUIStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
    }
}

/// Says whether a card's player is playing or paused, following it as it changes.
private struct NativePlaybackState: View {
    @ObservedObject var coordinator: PlayerCoordinator

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: coordinator.isPlaying ? "waveform" : "pause.fill")
            Text(coordinator.isPlaying ? "Playing" : "Paused").font(.system(size: 10, weight: .semibold))
        }
    }
}

/// Shown above the playlists while music plays, so browsing never hides what
/// is playing. It controls the same coordinator as the player page.
struct NativeMiniPlayer: View {
    @ObservedObject var coordinator: PlayerCoordinator
    let session: NativeListeningSession
    let showArtwork: Bool
    let demo: Bool
    let open: () -> Void

    var body: some View {
        let current = coordinator.queue[coordinator.index]
        let occurrence = session.displayOccurrence(for: current)
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    if showArtwork {
                        NativeArtwork(videoID: current.videoID, thumbnail: occurrence?.thumbnail ?? "", bundledDemo: demo, radius: 10)
                            .frame(width: 46, height: 46)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Now playing · \(session.playlist.title) · Track \(coordinator.index + 1) of \(coordinator.queue.count)")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.50)).lineLimit(1)
                        Text(current.title ?? current.videoID).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(current.channel ?? session.playlist.title).font(.system(size: 11))
                            .foregroundStyle(NativeUIStyle.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Back to the player").accessibilityLabel("Now playing: \(current.title ?? current.videoID). Back to the player.")
            Button { coordinator.isPlaying ? coordinator.pause() : coordinator.play() } label: {
                Image(systemName: coordinator.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .semibold))
                    .offset(x: coordinator.isPlaying ? 0 : 1).foregroundStyle(.black).frame(width: 34, height: 34).background(.white, in: Circle())
            }.buttonStyle(.plain).disabled(!coordinator.canTransport)
                .help(coordinator.isPlaying ? "Pause" : "Play").accessibilityLabel(coordinator.isPlaying ? "Pause" : "Play")
            NativeIconButton(symbol: "forward.end", label: "Next track", action: coordinator.next).disabled(!coordinator.canNext)
            NativeHoverActionButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Open player", helpText: "Return to the player", compact: true, action: open)
        }.padding(12).modifier(NativeCard(radius: 18)).nativeBounds("miniPlayer")
    }
}
