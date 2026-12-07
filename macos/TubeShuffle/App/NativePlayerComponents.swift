import AppKit
import SwiftUI
import WebKit

struct NativePlayerViewControls: View {
    @Binding var showArtwork: Bool
    @Binding var focus: Bool
    @Binding var stage: Bool
    var compact = false
    var stacked = false
    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(spacing: 3) {
                NativeSegmentedOptionButton(symbol: "video", label: "Video", selected: !focus, compact: compact) { focus = false }
                NativeSegmentedOptionButton(symbol: "headphones", label: "Focus", selected: focus, compact: compact) { focus = true }
            }.padding(3).background(.black.opacity(0.30), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(NativeUIStyle.border))
            HStack(spacing: 6) {
                if !stacked { Spacer(minLength: 4) }
                NativeHoverActionButton(
                    symbol: showArtwork ? "photo" : "photo.slash",
                    label: showArtwork ? "Hide artwork" : "Show artwork",
                    helpText: showArtwork ? "Hide thumbnails" : "Show thumbnails",
                    active: showArtwork,
                    compact: true
                ) { showArtwork.toggle() }
                NativeHoverActionButton(
                    symbol: stage ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    label: stage ? "Exit Stage" : "Stage",
                    helpText: stage ? "Return to queue (Esc)" : "Expand player (Esc to exit)",
                    active: stage,
                    compact: true
                ) { stage.toggle() }
            }
        }
        .frame(height: stacked ? 70 : (compact ? 34 : 38))
        .nativeBounds("viewControls")
    }
}

struct NativeFocusArtwork: View {
    let item: LibraryOccurrence?
    let demo: Bool
    var body: some View {
        NativeArtwork(videoID: item?.youtubeId ?? "", thumbnail: item?.thumbnail ?? "", bundledDemo: demo, radius: 12)
            .frame(width: 80, height: 80).nativeBounds("focusArtwork")
            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }
}

struct NativeNowPlaying: View {
    let caption: String
    let title: String
    let channel: String
    var publishedAt: String? = nil
    var compact = false
    var body: some View {
        let published = PublicationDate.shortLabel(publishedAt)
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            Text(caption).font(.system(size: compact ? 9 : 10)).foregroundStyle(.white.opacity(0.45))
            Text(title).font(.system(size: compact ? 15 : 17, weight: .semibold)).tracking(-0.3).lineLimit(1)
            HStack(spacing: 6) {
                Text(channel).lineLimit(1)
                if let published {
                    Text("·")
                    HStack(spacing: 3) {
                        Image(systemName: "calendar").font(.system(size: compact ? 9 : 10))
                        Text(published)
                    }.lineLimit(1).fixedSize()
                }
            }.font(.system(size: compact ? 11 : 12)).foregroundStyle(NativeUIStyle.secondary)
        }.frame(maxWidth: .infinity, minHeight: compact ? 48 : 64, maxHeight: compact ? 48 : 64, alignment: .leading)
    }
}

/// Centered track metadata for Stage mode. At rest (`chromeVisible == false`) it
/// shows only the author/channel name; when revealed it fades in the track
/// counter, title, and publication date.
struct NativeStageNowPlaying: View {
    let caption: String
    let title: String
    let channel: String
    var publishedAt: String? = nil
    let chromeVisible: Bool
    var compact = false

    var body: some View {
        let published = PublicationDate.shortLabel(publishedAt)
        VStack(spacing: chromeVisible ? (compact ? 3 : 4) : 0) {
            if chromeVisible {
                Text(caption)
                    .font(.system(size: compact ? 9 : 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .transition(.opacity)
                Text(title)
                    .font(.system(size: compact ? 15 : 16, weight: .semibold))
                    .tracking(-0.3)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .nativeBounds("stage.title")
                    .transition(.opacity)
            }
            HStack(spacing: 6) {
                Text(channel)
                    .font(.system(size: chromeVisible ? (compact ? 11 : 12) : 13, weight: chromeVisible ? .regular : .medium))
                    .foregroundStyle(chromeVisible ? NativeUIStyle.secondary : .white.opacity(0.80))
                    .lineLimit(1)
                    .nativeBounds("stage.author")
                if chromeVisible, let published {
                    Text("·")
                        .font(.system(size: compact ? 11 : 12))
                        .foregroundStyle(NativeUIStyle.secondary)
                    HStack(spacing: 3) {
                        Image(systemName: "calendar").font(.system(size: compact ? 9 : 10))
                        Text(published)
                    }
                    .font(.system(size: compact ? 11 : 12))
                    .foregroundStyle(NativeUIStyle.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// Sleek capsule progress bar for Stage mode. At rest (`minimal == true`) it
/// shows a thin glowing track without thumb or timestamps; when revealed it
/// widens into a scrubbable bar with timestamps below.
struct NativeStyledProgressBar: View {
    let elapsed: Double
    let duration: Double
    let canSeek: Bool
    let minimal: Bool
    var occurrence: Int = 0
    var idleDurationText: String? = nil
    var onScrubbingChanged: ((Bool) -> Void)? = nil
    var onSeek: ((_ seconds: Double, _ occurrence: Int) -> Void)? = nil

    @State private var seeking = false
    @State private var seekValue: Double = 0
    @State private var seekOccurrence: Int?
    @State private var hoveringBar = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var safeDuration: Double { duration.isFinite && duration > 0 ? duration : 0 }
    private var displayedElapsed: Double {
        let raw = seeking ? seekValue : elapsed
        guard raw.isFinite else { return 0 }
        return safeDuration > 0 ? min(safeDuration, max(0, raw)) : max(0, raw)
    }
    private var fraction: CGFloat {
        guard safeDuration > 0 else { return 0 }
        return CGFloat(min(1, max(0, displayedElapsed / safeDuration)))
    }
    private var interactive: Bool { !minimal && canSeek && safeDuration > 0 && onSeek != nil }
    private var trackHeight: CGFloat {
        if minimal { return 3.5 }
        return (hoveringBar || seeking) && interactive ? 6 : 5
    }
    private var thumbDiameter: CGFloat { seeking ? 12 : (hoveringBar ? 11 : 10) }

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let fillWidth = max(0, min(width, width * fraction))
                let thumbHalf = thumbDiameter / 2
                let thumbCenterX = min(max(thumbHalf, fillWidth), max(thumbHalf, width - thumbHalf))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(minimal ? 0.12 : 0.16))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.05), lineWidth: 0.5))
                        .frame(height: trackHeight)
                    if fillWidth > 0 {
                        Capsule()
                            .fill(LinearGradient(colors: [.white.opacity(0.74), .white], startPoint: .leading, endPoint: .trailing))
                            .frame(width: min(width, max(trackHeight, fillWidth)), height: trackHeight)
                            .shadow(color: .white.opacity(minimal ? 0.28 : 0.22), radius: minimal ? 5 : 4, y: 0)
                    }
                    if interactive {
                        Circle()
                            .fill(Color.white)
                            .frame(width: thumbDiameter, height: thumbDiameter)
                            .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
                            .position(x: thumbCenterX, y: geometry.size.height / 2)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard interactive else { return }
                            if !seeking {
                                seeking = true
                                seekOccurrence = occurrence
                                onScrubbingChanged?(true)
                            } else if seekOccurrence != occurrence {
                                return
                            }
                            let ratio = min(1, max(0, Double(value.location.x / width)))
                            seekValue = ratio * safeDuration
                        }
                        .onEnded { value in
                            guard seeking else { return }
                            let targetOccurrence = seekOccurrence
                            let ratio = min(1, max(0, Double(value.location.x / width)))
                            let finalSeconds = ratio * safeDuration
                            seeking = false
                            seekOccurrence = nil
                            onScrubbingChanged?(false)
                            if let targetOccurrence, targetOccurrence == occurrence {
                                onSeek?(finalSeconds, targetOccurrence)
                            }
                        }
                )
            }
            .frame(height: minimal ? 14 : 18)
            .onHover { inside in
                guard !minimal else { hoveringBar = false; return }
                if reduceMotion { hoveringBar = inside }
                else { withAnimation(.easeOut(duration: 0.14)) { hoveringBar = inside } }
            }
            if !minimal {
                HStack {
                    Text(nativeTimeLabel(displayedElapsed))
                    Spacer(minLength: 8)
                    Text(idleDurationText ?? nativeTimeLabel(safeDuration))
                }
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.50))
                .frame(height: 13)
                .transition(.opacity)
            }
        }
        .onChange(of: occurrence) { _, _ in
            if seeking {
                seeking = false
                seekOccurrence = nil
                onScrubbingChanged?(false)
            }
        }
        .onChange(of: minimal) { _, isMinimal in
            if isMinimal { hoveringBar = false }
        }
        .onDisappear {
            if seeking {
                seeking = false
                seekOccurrence = nil
                onScrubbingChanged?(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(nativeTimeLabel(displayedElapsed)) of \(idleDurationText ?? nativeTimeLabel(safeDuration))")
        .accessibilityAdjustableAction { direction in
            guard interactive else { return }
            let delta: Double = direction == .increment ? 5 : -5
            let target = min(safeDuration, max(0, displayedElapsed + delta))
            onSeek?(target, occurrence)
        }
        .nativeBounds("stage.progressBar")
    }
}

/// Sleek capsule volume slider for revealed Stage mode; commits on release to
/// avoid flooding the embedded player bridge during drags.
struct NativeStyledVolumeControl: View {
    let volume: Double
    let enabled: Bool
    var onAdjustingChanged: ((Bool) -> Void)? = nil
    let onChange: (Double) -> Void

    @State private var dragging = false
    @State private var dragValue: Double = 1
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Double {
        let raw = dragging ? dragValue : volume
        return raw.isFinite ? min(1, max(0, raw)) : 1
    }

    private var speakerSymbol: String {
        if shown <= 0.001 { return "speaker.slash" }
        if shown < 0.45 { return "speaker.wave.1" }
        return "speaker.wave.2"
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: speakerSymbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NativeUIStyle.secondary)
                .frame(width: 14)
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let fillWidth = width * CGFloat(shown)
                let trackHeight: CGFloat = (hovered || dragging) && enabled ? 4.5 : 3.5
                let thumbSize: CGFloat = dragging ? 10 : 9
                let thumbHalf = thumbSize / 2
                let thumbX = min(max(thumbHalf, fillWidth), max(thumbHalf, width - thumbHalf))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16)).frame(height: trackHeight)
                    if fillWidth > 0 {
                        Capsule().fill(Color.white.opacity(0.86))
                            .frame(width: min(width, max(trackHeight, fillWidth)), height: trackHeight)
                    }
                    if (hovered || dragging) && enabled {
                        Circle().fill(Color.white)
                            .frame(width: thumbSize, height: thumbSize)
                            .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                            .position(x: thumbX, y: geometry.size.height / 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard enabled else { return }
                            if !dragging {
                                dragging = true
                                onAdjustingChanged?(true)
                            }
                            dragValue = min(1, max(0, Double(value.location.x / width)))
                        }
                        .onEnded { value in
                            guard dragging else { return }
                            let next = min(1, max(0, Double(value.location.x / width)))
                            dragging = false
                            onAdjustingChanged?(false)
                            onChange(next)
                        }
                )
            }
            .frame(width: 84, height: 18)
            .onHover { inside in
                if reduceMotion { hovered = inside }
                else { withAnimation(.easeOut(duration: 0.14)) { hovered = inside } }
            }
        }
        .opacity(enabled ? 1 : 0.4)
        .onDisappear {
            if dragging {
                dragging = false
                onAdjustingChanged?(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int((shown * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            let delta = direction == .increment ? 0.1 : -0.1
            onChange(min(1, max(0, shown + delta)))
        }
    }
}

struct NativeStageTransport: View {
    @ObservedObject var coordinator: PlayerCoordinator
    let minimal: Bool
    var compact = false
    var progressMaxWidth: CGFloat? = nil
    var onInteractionChanged: ((Bool) -> Void)? = nil

    @State private var scrubbingProgress = false
    @State private var adjustingVolume = false

    private func reportInteraction() {
        onInteractionChanged?(scrubbingProgress || adjustingVolume)
    }

    var body: some View {
        VStack(spacing: compact ? 8 : 10) {
            NativeStyledProgressBar(
                elapsed: coordinator.elapsed,
                duration: coordinator.duration,
                canSeek: coordinator.canSeek,
                minimal: minimal,
                occurrence: coordinator.occurrence,
                onScrubbingChanged: { active in
                    scrubbingProgress = active
                    reportInteraction()
                },
                onSeek: { seconds, occurrence in
                    coordinator.seek(to: seconds, occurrence: occurrence)
                }
            )
            .frame(maxWidth: progressMaxWidth ?? .infinity)

            if !minimal {
                HStack(spacing: 14) {
                    NativeIconButton(symbol: "backward.end", label: "Previous track") { coordinator.select(max(0, coordinator.index - 1)) }
                        .disabled(!coordinator.canTransport || coordinator.index == 0)
                        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    Button { coordinator.isPlaying ? coordinator.pause() : coordinator.play() } label: {
                        Image(systemName: coordinator.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .offset(x: coordinator.isPlaying ? 0 : 1)
                            .foregroundStyle(.black)
                            .frame(width: compact ? 36 : 40, height: compact ? 36 : 40)
                            .background(.white, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!coordinator.canTransport)
                    .keyboardShortcut("p", modifiers: [.command, .option])
                    .help(coordinator.isPlaying ? "Pause" : "Play")
                    .accessibilityLabel(coordinator.isPlaying ? "Pause" : "Play")
                    NativeIconButton(symbol: "forward.end", label: "Next track", action: coordinator.next)
                        .disabled(!coordinator.canNext)
                        .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                }
                .frame(height: compact ? 36 : 40)
                .nativeBounds("stage.transportButtons")
                .transition(.opacity)

                NativeStyledVolumeControl(
                    volume: coordinator.volume,
                    enabled: coordinator.canTransport,
                    onAdjustingChanged: { active in
                        adjustingVolume = active
                        reportInteraction()
                    },
                    onChange: { coordinator.setVolume($0) }
                )
                .frame(height: 18)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .onDisappear {
            if scrubbingProgress || adjustingVolume {
                scrubbingProgress = false
                adjustingVolume = false
                onInteractionChanged?(false)
            }
        }
    }
}

struct NativeIdleDeck: View {
    let item: LibraryOccurrence?
    let count: Int
    @Binding var showArtwork: Bool
    @Binding var focus: Bool
    @Binding var stage: Bool
    let metrics: NativePlayerLayout
    let demo: Bool
    var stageChromeVisible = true
    let play: () -> Void

    var body: some View {
        let stageMinimal = stage && !stageChromeVisible
        let progressMaxWidth: CGFloat? = stageMinimal
            ? (focus ? min(260, metrics.stageDeckWidth - metrics.cardInset * 2) : metrics.videoWidth)
            : nil
        let idleDurationText = item.map { $0.duration > 0 ? nativeTimeLabel($0.duration) : "—" } ?? "—"
        VStack(alignment: stage ? .center : .leading, spacing: stage ? (stageMinimal ? 12 : 10) : (metrics.compactChrome ? 8 : 12)) {
            if !stage || !stageMinimal {
                NativePlayerViewControls(showArtwork: $showArtwork, focus: $focus, stage: $stage, compact: metrics.compactChrome, stacked: metrics.stackedViewControls)
                    .transition(.opacity)
            }
            ZStack {
                if focus {
                    if showArtwork { NativeFocusArtwork(item: item, demo: demo) }
                } else if showArtwork, let item {
                    NativeArtwork(videoID: item.youtubeId, thumbnail: item.thumbnail, bundledDemo: demo, radius: 14)
                    LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                }
                if !focus && !stageMinimal { Button(action: play) {
                    Image(systemName: "play.fill").font(.system(size: 24, weight: .semibold)).offset(x: 2)
                        .foregroundStyle(.black).frame(width: 64, height: 64).background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.30), radius: 16, y: 4)
                }.buttonStyle(.plain).help("Play this playlist").accessibilityLabel("Play this playlist in its displayed order").disabled(count == 0) }
            }.frame(width: focus ? metrics.stageDeckWidth - metrics.cardInset * 2 : metrics.videoWidth, height: metrics.mediaHeight)
                .background(focus ? Color.clear : Color.black).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(stageMinimal && !focus ? 0.10 : 0), lineWidth: 1))
                .accessibilityIdentifier("player.viewport").nativeBounds("media").frame(maxWidth: .infinity)
            if stage {
                NativeStageNowPlaying(
                    caption: "Ready to listen · \(count) videos",
                    title: item?.title ?? "Your next listen starts here",
                    channel: item?.channelTitle ?? "Choose a playlist from your library",
                    publishedAt: item?.publishedAt,
                    chromeVisible: !stageMinimal,
                    compact: metrics.compactChrome
                )
                VStack(spacing: metrics.compactChrome ? 8 : 10) {
                    NativeStyledProgressBar(
                        elapsed: 0,
                        duration: item?.duration ?? 0,
                        canSeek: false,
                        minimal: stageMinimal,
                        idleDurationText: idleDurationText
                    )
                    .frame(maxWidth: progressMaxWidth ?? .infinity)
                    if !stageMinimal {
                        HStack(spacing: 14) {
                            Image(systemName: "backward.end").foregroundStyle(.white.opacity(0.25)).frame(width: 36)
                            Button(action: play) {
                                Image(systemName: "play.fill").offset(x: 1)
                                    .frame(width: metrics.compactChrome ? 36 : 40, height: metrics.compactChrome ? 36 : 40)
                                    .foregroundStyle(.black).background(.white, in: Circle())
                            }
                            .buttonStyle(.plain).help("Play this playlist")
                            .accessibilityLabel("Play this playlist in its displayed order").disabled(count == 0)
                            Image(systemName: "forward.end").foregroundStyle(.white.opacity(0.25)).frame(width: 36)
                        }
                        .frame(height: metrics.compactChrome ? 36 : 40)
                        .nativeBounds("stage.transportButtons")
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
                .nativeBounds("transport")
            } else {
                NativeNowPlaying(caption: "Ready to listen · \(count) videos", title: item?.title ?? "Your next listen starts here", channel: item?.channelTitle ?? "Choose a playlist from your library", publishedAt: item?.publishedAt, compact: metrics.compactChrome)
                VStack(spacing: metrics.compactChrome ? 6 : 8) {
                    Rectangle().fill(NativeUIStyle.border).frame(height: 1)
                    HStack(spacing: 10) {
                        Text("0:00")
                        Capsule().fill(.white.opacity(0.15)).frame(height: 4)
                        Text(idleDurationText)
                    }.font(.system(size: 10)).monospacedDigit().foregroundStyle(NativeUIStyle.secondary).frame(height: metrics.compactChrome ? 18 : 22)
                    HStack {
                        Spacer()
                        Image(systemName: "backward.end").foregroundStyle(.white.opacity(0.25)).frame(width: 36)
                        Button(action: play) { Image(systemName: "play.fill").offset(x: 1).frame(width: metrics.compactChrome ? 36 : 42, height: metrics.compactChrome ? 36 : 42).foregroundStyle(.black).background(.white, in: Circle()) }
                            .buttonStyle(.plain).help("Play this playlist").accessibilityLabel("Play this playlist in its displayed order").disabled(count == 0)
                        Image(systemName: "forward.end").foregroundStyle(.white.opacity(0.25)).frame(width: 36)
                        Spacer()
                    }
                }.frame(height: metrics.transportHeight).nativeBounds("transport")
            }
        }
        .padding(metrics.cardInset)
        .background(RoundedRectangle(cornerRadius: 26).fill(NativeUIStyle.card).opacity(stageMinimal ? 0 : 1))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(NativeUIStyle.border, lineWidth: 1).opacity(stageMinimal ? 0 : 1))
        .shadow(color: .black.opacity(stageMinimal ? 0 : 0.18), radius: 16, y: 8)
    }
}

struct NativeLiveDeck: View {
    @ObservedObject var coordinator: PlayerCoordinator
    @Environment(\.openURL) private var openURL
    let session: NativeListeningSession
    @Binding var showArtwork: Bool
    @Binding var focus: Bool
    @Binding var stage: Bool
    let metrics: NativePlayerLayout
    let demo: Bool
    let restart: (_ automatically: Bool) -> Void
    var covered = false
    var stageChromeVisible = true
    var onStageInteractionChanged: ((Bool) -> Void)? = nil

    private var current: PlayerCoordinator.Item { coordinator.queue[coordinator.index] }
    var body: some View {
        let stageMinimal = stage && !stageChromeVisible && coordinator.recovery == nil
        let progressMaxWidth: CGFloat? = stageMinimal
            ? (focus ? min(260, metrics.stageDeckWidth - metrics.cardInset * 2) : metrics.videoWidth)
            : nil
        let trimmedChannel = current.channel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (trimmedChannel?.isEmpty == false ? trimmedChannel! : session.playlist.title)
        VStack(alignment: stage ? .center : .leading, spacing: stage ? (stageMinimal ? 12 : 10) : (metrics.compactChrome ? 8 : 12)) {
            if !stage || !stageMinimal {
                NativePlayerViewControls(showArtwork: $showArtwork, focus: $focus, stage: $stage, compact: metrics.compactChrome, stacked: metrics.stackedViewControls)
                    .transition(.opacity)
            }
            // Same NSViewRepresentable identity in Video, Focus, Stage and resize.
            // Focus uses real native hiding; no page visibility override or playback command.
            ZStack {
                NativePlayerWebView(player: coordinator.player, hidden: focus, covered: covered)
                    .frame(width: metrics.videoWidth, height: metrics.videoHeight)
                    .background(focus ? Color.clear : Color.black).clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(stageMinimal && !focus ? 0.10 : 0), lineWidth: 1))
                    .accessibilityIdentifier("player.viewport").accessibilityHidden(focus).nativeBounds("video")
                if focus && showArtwork {
                    NativeFocusArtwork(item: session.displayOccurrence(for: current), demo: demo)
                }
            }.frame(height: metrics.mediaHeight).frame(maxWidth: .infinity).clipped().nativeBounds("media")
            let position = "Track \(coordinator.index + 1) of \(coordinator.queue.count)"
            let currentOccurrence = session.displayOccurrence(for: current)
            if stage {
                NativeStageNowPlaying(
                    caption: coordinator.recoveryRequired ? position : "Now playing · \(position)",
                    title: current.title ?? current.videoID,
                    channel: author,
                    publishedAt: currentOccurrence?.publishedAt,
                    chromeVisible: !stageMinimal,
                    compact: metrics.compactChrome
                )
            } else {
                NativeNowPlaying(caption: coordinator.recoveryRequired ? position : "Now playing · \(position)",
                    title: current.title ?? current.videoID, channel: author,
                    publishedAt: currentOccurrence?.publishedAt, compact: metrics.compactChrome)
            }
            if let recovery = coordinator.recovery {
                VStack(alignment: stage ? .center : .leading, spacing: 8) {
                    Text(recovery.message).font(.system(size: 12)).foregroundStyle(NativeUIStyle.secondary)
                        .multilineTextAlignment(stage ? .center : .leading)
                    HStack(spacing: 12) {
                        Button("Retry playback") { restart(false) }
                            .buttonStyle(NativeActionStyle()).nativeBounds("playback.tryAgain")
                        if youtubeWatchURL(current.videoID) != nil {
                            Button("Play in browser") {
                                if let url = browserPlaybackURL(coordinator, index: coordinator.index) { openURL(url) }
                            }.buttonStyle(NativeActionStyle()).nativeBounds("playback.openYouTube")
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: stage ? .center : .leading)
            } else if stage {
                NativeStageTransport(
                    coordinator: coordinator,
                    minimal: stageMinimal,
                    compact: metrics.compactChrome,
                    progressMaxWidth: progressMaxWidth,
                    onInteractionChanged: onStageInteractionChanged
                )
                .nativeBounds("transport")
            } else {
                NativeTransport(coordinator: coordinator, compact: metrics.compactChrome, stackedVolume: metrics.stackedVolume)
                    .frame(height: metrics.transportHeight).nativeBounds("transport")
            }
        }
        .padding(metrics.cardInset)
        .background(RoundedRectangle(cornerRadius: 26).fill(NativeUIStyle.card).opacity(stageMinimal ? 0 : 1))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(NativeUIStyle.border, lineWidth: 1).opacity(stageMinimal ? 0 : 1))
        .shadow(color: .black.opacity(stageMinimal ? 0 : 0.18), radius: 16, y: 8)
        .background(NativeWindowAttachment { coordinator.attach(window: $0) })
        .onChange(of: !covered && session.canRestartAutomatically, initial: true) { _, canRestart in
            if canRestart { restart(true) }
        }
    }
}

struct NativeTransport: View {
    @ObservedObject var coordinator: PlayerCoordinator
    var compact = false
    var stackedVolume = false
    @State private var seeking = false
    @State private var seekValue: Double = 0
    @State private var seekOccurrence: Int?
    @State private var volumeValue: Double = 1
    @State private var changingVolume = false

    var body: some View {
        VStack(spacing: compact ? 6 : 8) {
            Rectangle().fill(NativeUIStyle.border).frame(height: 1)
            HStack(spacing: 10) {
                Text(nativeTimeLabel(seeking ? seekValue : coordinator.elapsed)).frame(width: 30)
                Slider(value: Binding(get: { seeking ? seekValue : coordinator.elapsed }, set: { value in
                    seekValue = value
                    if !seeking { coordinator.seek(to: value, occurrence: coordinator.occurrence) }
                }), in: 0...max(1, coordinator.duration), onEditingChanged: { editing in
                    if editing { seekValue = coordinator.elapsed; seekOccurrence = coordinator.occurrence; seeking = true }
                    else { seeking = false; if let occurrence = seekOccurrence { coordinator.seek(to: seekValue, occurrence: occurrence) }; seekOccurrence = nil }
                }).disabled(!coordinator.canSeek).accessibilityLabel("Playback position")
                Text(nativeTimeLabel(coordinator.duration)).frame(width: 30)
            }.font(.system(size: 10)).monospacedDigit().foregroundStyle(NativeUIStyle.secondary).frame(height: compact ? 18 : 22)
            ZStack {
                HStack(spacing: 12) {
                    NativeIconButton(symbol: "backward.end", label: "Previous track") { coordinator.select(max(0, coordinator.index - 1)) }
                        .disabled(!coordinator.canTransport || coordinator.index == 0).keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    Button { coordinator.isPlaying ? coordinator.pause() : coordinator.play() } label: {
                        Image(systemName: coordinator.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 17, weight: .semibold))
                            .offset(x: coordinator.isPlaying ? 0 : 1).foregroundStyle(.black).frame(width: compact ? 36 : 42, height: compact ? 36 : 42).background(.white, in: Circle())
                    }.buttonStyle(.plain).disabled(!coordinator.canTransport)
                        .keyboardShortcut("p", modifiers: [.command, .option]).help(coordinator.isPlaying ? "Pause" : "Play")
                        .accessibilityLabel(coordinator.isPlaying ? "Pause" : "Play")
                    NativeIconButton(symbol: "forward.end", label: "Next track", action: coordinator.next)
                        .disabled(!coordinator.canNext).keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                }
                HStack {
                    Spacer()
                    if !stackedVolume { volume }
                }
            }.frame(height: compact ? 36 : 42)
            if stackedVolume { volume.frame(maxWidth: .infinity, alignment: .trailing).frame(height: 20) }
        }.onChange(of: coordinator.occurrence) { seekOccurrence = nil; seeking = false }
    }

    private var volume: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.wave.2").font(.system(size: 11)).foregroundStyle(NativeUIStyle.secondary)
            Slider(value: Binding(get: { changingVolume ? volumeValue : coordinator.volume }, set: { value in
                volumeValue = value
                if !changingVolume { coordinator.setVolume(value) }
            }), in: 0...1, onEditingChanged: { editing in
                if editing { volumeValue = coordinator.volume; changingVolume = true }
                else { changingVolume = false; coordinator.setVolume(volumeValue) }
            }).frame(width: 70).disabled(!coordinator.canTransport).accessibilityLabel("Volume")
        }.fixedSize()
    }
}

struct NativeLiveQueue: View {
    @ObservedObject var coordinator: PlayerCoordinator
    @Environment(\.openURL) private var openURL
    let session: NativeListeningSession
    let showArtwork: Bool
    let demo: Bool
    let height: CGFloat
    var filterLabel: String? = nil
    var clearFilter: (() -> Void)? = nil
    var revealPlayer: () -> Void
    var body: some View {
        let playsInBrowser = coordinator.canSelectForBrowser && !session.canRestartAutomatically
        NativeQueueCard(items: coordinator.queue.compactMap { session.displayOccurrence(for: $0) },
            currentIndex: coordinator.index, showArtwork: showArtwork, demo: demo, height: height,
            canSelect: coordinator.canTransport || playsInBrowser, playsInBrowser: playsInBrowser,
            status: coordinator.recoveryRequired ? nil : coordinator.status,
            suggested: Set(session.suggestionsByItem.keys.map { NativeListeningSession.displayID(forItem: $0) }),
            filterLabel: filterLabel,
            clearFilter: clearFilter,
            select: { index in
                if playsInBrowser {
                    if let url = browserPlaybackURL(coordinator, index: index) { openURL(url) }
                } else {
                    revealPlayer()
                    coordinator.select(index)
                }
            })
    }
}

/// Puts a daily suggestion right after the track that is playing, like the
/// website's Next. Without a queue playing there is nothing to put it after.
struct NativeSuggestionPlayNext: View {
    let suggestion: SuggestedVideoDTO
    let session: NativeListeningSession?
    /// The player was busy, so the queue did not change.
    let refused: () -> Void
    fileprivate static let symbol = "text.line.first.and.arrowtriangle.forward"

    var body: some View {
        if let session {
            Live(suggestion: suggestion, session: session, coordinator: session.coordinator, refused: refused)
        } else {
            Button {} label: { Label("Play next", systemImage: Self.symbol).frame(maxWidth: .infinity) }
                .buttonStyle(NativeActionStyle(prominent: true)).disabled(true)
                .help("Start listening to this playlist to add suggestions to its queue")
        }
    }

    private struct Live: View {
        let suggestion: SuggestedVideoDTO
        let session: NativeListeningSession
        @ObservedObject var coordinator: PlayerCoordinator
        let refused: () -> Void

        private enum Placement { case available, upNext, current }

        // Where this suggestion is in the queue, as far as Play next is concerned.
        private var placement: Placement {
            func isThis(_ offset: Int) -> Bool {
                coordinator.queue.indices.contains(offset) && session.isSuggestion(coordinator.queue[offset])
                    && coordinator.queue[offset].videoID == suggestion.youtubeId
            }
            if isThis(coordinator.index) { return .current }
            return isThis(coordinator.index + 1) ? .upNext : .available
        }

        var body: some View {
            let placement = self.placement
            Button { if !session.playNext(suggestion) { refused() } } label: {
                switch placement {
                case .available: Label("Play next", systemImage: NativeSuggestionPlayNext.symbol).frame(maxWidth: .infinity)
                case .upNext: Label("Up next", systemImage: "checkmark").frame(maxWidth: .infinity)
                case .current: Label("Now playing", systemImage: "waveform").frame(maxWidth: .infinity)
                }
            }.buttonStyle(NativeActionStyle(prominent: placement == .available))
                .disabled(placement != .available || !coordinator.canReplaceQueue || !NativeListeningSession.isPlayable(suggestion))
                .help(placement == .available ? "Play after the current track" : "Already in the queue that is playing")
                .accessibilityLabel(placement == .available ? "Play \(suggestion.title) next" : "\(suggestion.title) is in the queue")
        }
    }
}

struct NativeQueueCard: View {
    let items: [LibraryOccurrence]
    let currentIndex: Int?
    let showArtwork: Bool
    let demo: Bool
    let height: CGFloat
    let canSelect: Bool
    var playsInBrowser = false
    var status: String? = nil
    /// Rows that are suggestions played next rather than playlist tracks.
    var suggested: Set<OccurrenceID> = []
    var filterLabel: String? = nil
    var clearFilter: (() -> Void)? = nil
    let select: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Queue").font(.system(size: 14, weight: .semibold))
                    Text(currentIndex.map { "Track \($0 + 1) of \(items.count)" } ?? (items.isEmpty ? "No matching tracks" : "Pick a track or shuffle to start"))
                        .font(.system(size: 10)).foregroundStyle(NativeUIStyle.secondary)
                    if playsInBrowser {
                        Text("Choose a track to play in your browser.")
                            .font(.system(size: 10)).foregroundStyle(NativeUIStyle.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text("\(items.count) videos").font(.system(size: 10, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.white.opacity(0.09), in: Capsule())
            }
            if let filterLabel {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 10, weight: .semibold))
                    Text(filterLabel).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    if let clearFilter {
                        Button(action: clearFilter) {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                .frame(width: 18, height: 18)
                                .background(.white.opacity(0.12), in: Circle())
                        }.buttonStyle(.plain).help("Clear filter").accessibilityLabel("Clear filter")
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(NativeUIStyle.border))
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            NativeQueueRow(item: item, index: index, active: currentIndex == index, suggested: suggested.contains(item.id),
                                           showArtwork: showArtwork, demo: demo, canSelect: canSelect, playsInBrowser: playsInBrowser,
                                           select: select).id(item.id)
                        }
                    }
                }.onChange(of: currentIndex) { index in
                    if let index, items.indices.contains(index) { proxy.scrollTo(items[index].id, anchor: .center) }
                }
            }
            if let status {
                Text(status.replacingOccurrences(of: "Playback: ", with: "")).font(.system(size: 10))
                    .foregroundStyle(NativeUIStyle.secondary).lineLimit(2).accessibilityLabel("Player status: \(status)")
            }
        }.padding(16).frame(height: height).modifier(NativeCard()).accessibilityIdentifier("player.queue").nativeBounds("queue")
    }
}

// Keep each row's captured state independent of the full queue. Otherwise
// SwiftUI can repeatedly compare every occurrence's metadata for every row.
private struct NativeQueueRow: View {
    let item: LibraryOccurrence
    let index: Int
    let active: Bool
    let suggested: Bool
    let showArtwork: Bool
    let demo: Bool
    let canSelect: Bool
    let playsInBrowser: Bool
    let select: (Int) -> Void

    var body: some View {
        let published = PublicationDate.shortLabel(item.publishedAt)
        HStack(spacing: 0) {
            Button { select(index) } label: {
                HStack(spacing: 10) {
                    if showArtwork {
                        NativeArtwork(videoID: item.youtubeId, thumbnail: item.thumbnail, bundledDemo: demo)
                            .frame(width: 46, height: 46)
                            .overlay { if active { Image(systemName: "waveform").font(.system(size: 18, weight: .bold)).shadow(color: .black, radius: 4) } }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.system(size: 12, weight: active ? .semibold : .regular)).lineLimit(2)
                            .foregroundStyle(.white.opacity(active ? 1 : 0.76)).frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(index + 1) · \(suggested ? "Suggestion · " : "")\(item.channelTitle)")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.46)).lineLimit(1)
                        if let published {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar").font(.system(size: 9))
                                Text(published)
                                if item.duration > 0 {
                                    Text("·")
                                    Text(nativeTimeLabel(item.duration)).monospacedDigit()
                                }
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(active ? 0.68 : 0.44))
                            .lineLimit(1)
                        } else if item.duration > 0 {
                            Text(nativeTimeLabel(item.duration))
                                .font(.system(size: 10)).monospacedDigit()
                                .foregroundStyle(.white.opacity(0.42)).lineLimit(1)
                        }
                    }
                }.padding(.leading, 10).padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!canSelect)
                .accessibilityLabel("\(index + 1). \(item.title), \(suggested ? "suggestion, " : "")\(item.channelTitle)\(published.map { ", published \($0)" } ?? "")")
                .accessibilityHint(playsInBrowser ? "Plays in your browser" : "")
                .accessibilityAddTraits(active ? .isSelected : [])
                #if DEBUG
                .nativeBounds("queue.track.\(index)")
                #endif
            Menu {
                Button(playsInBrowser ? "Play in browser" : "Play this track") { select(index) }.disabled(!canSelect)
                if !playsInBrowser, let url = youtubeWatchURL(item.youtubeId) {
                    Link("Open on YouTube", destination: url)
                }
            } label: { Image(systemName: "ellipsis").frame(width: 32, height: 40) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Actions for \(item.title)").padding(.trailing, 4)
        }
        .background(active ? Color.white.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(active ? Color.white.opacity(0.14) : .clear))
        .overlay(alignment: .leading) { if active { Capsule().fill(.white).frame(width: 3).padding(.vertical, 12) } }
    }
}

/// Popover for filtering a playlist's queue by video publication age and watched status.
struct NativeQueueFilterPopover: View {
    static let agePresets = [1, 2, 5, 10]

    @Binding var maxAgeYears: Int?
    @Binding var excludeWatched: Bool
    let totalCount: Int
    let matchingCount: Int
    let inOrder: Bool
    let apply: () -> Void
    @State private var customYears: Int

    init(maxAgeYears: Binding<Int?>, excludeWatched: Binding<Bool>, totalCount: Int, matchingCount: Int,
         inOrder: Bool, apply: @escaping () -> Void) {
        _maxAgeYears = maxAgeYears
        _excludeWatched = excludeWatched
        self.totalCount = totalCount
        self.matchingCount = matchingCount
        self.inOrder = inOrder
        self.apply = apply
        _customYears = State(initialValue: max(1, min(50, maxAgeYears.wrappedValue ?? 5)))
    }

    private var hasFilter: Bool { maxAgeYears != nil || excludeWatched }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Filter playlist", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(matchingCount) of \(totalCount)")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.white.opacity(0.10), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Published within").font(.system(size: 11, weight: .semibold)).foregroundStyle(NativeUIStyle.secondary)
                HStack(spacing: 6) {
                    ageChip("Any", years: nil)
                    ForEach(Self.agePresets, id: \.self) { years in
                        ageChip("< \(years)y", years: years)
                    }
                }
                HStack(spacing: 8) {
                    Text("Custom:").font(.system(size: 11)).foregroundStyle(NativeUIStyle.secondary)
                    Stepper(value: $customYears, in: 1...50) {
                        Text("< \(customYears) year\(customYears == 1 ? "" : "s")")
                            .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    }
                    .onChange(of: customYears) { _, value in
                        if maxAgeYears != nil { maxAgeYears = value }
                    }
                    Spacer(minLength: 4)
                    if maxAgeYears != customYears {
                        Button("Use") { maxAgeYears = customYears }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(.white.opacity(0.12), in: Capsule())
                    }
                }
            }

            Rectangle().fill(NativeUIStyle.border).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Skip watched").font(.system(size: 12, weight: .medium))
                    Text("Exclude completed tracks.").font(.system(size: 10)).foregroundStyle(NativeUIStyle.secondary)
                }
                Spacer()
                Toggle("", isOn: $excludeWatched).toggleStyle(NativeSwitch()).accessibilityLabel("Skip watched")
            }

            if matchingCount == 0 && maxAgeYears != nil {
                Text("Only videos with a known publication date match age filters. Refresh this playlist if dates are missing.")
                    .font(.system(size: 11)).foregroundStyle(.yellow.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                if hasFilter {
                    Button("Clear") { maxAgeYears = nil; excludeWatched = false }
                        .buttonStyle(NativeActionStyle())
                }
                Button(action: apply) {
                    Label(matchingCount == 0 ? "No matching tracks" : (inOrder ? "Play \(matchingCount) in order" : "Shuffle \(matchingCount) tracks"),
                          systemImage: inOrder ? "list.number" : "shuffle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NativeActionStyle(prominent: true))
                .disabled(matchingCount == 0)
            }
        }
        .padding(16)
        .frame(width: 310)
        .background(NativeUIStyle.background)
        .foregroundStyle(.white)
        .tint(.white)
    }

    private func ageChip(_ title: String, years: Int?) -> some View {
        let selected = maxAgeYears == years
        return Button(title) {
            maxAgeYears = years
            if let years { customYears = years }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: selected ? .semibold : .medium))
        .padding(.horizontal, 9).frame(height: 28)
        .foregroundStyle(selected ? .black : .white.opacity(0.82))
        .background(selected ? Color.white : Color.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(selected ? Color.clear : NativeUIStyle.border))
    }
}

@MainActor
private func browserPlaybackURL(_ coordinator: PlayerCoordinator, index: Int) -> URL? {
    guard coordinator.queue.indices.contains(index),
          let url = youtubeWatchURL(coordinator.queue[index].videoID),
          coordinator.selectForBrowser(index) else { return nil }
    return url
}

private func youtubeWatchURL(_ videoID: String) -> URL? {
    guard videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
    return URL(string: "https://www.youtube.com/watch?v=\(videoID)")
}

struct NativePlayerWebView: NSViewRepresentable {
    let player: DirectPlayer
    var hidden = false
    // Another page (the playlist grid) is drawn over the player: it keeps playing, but clicks go to that page.
    var covered = false
    func makeNSView(context: Context) -> WKWebView { player.webView.isHidden = hidden; player.webView.ignoresMouse = covered; return player.webView }
    func updateNSView(_ view: WKWebView, context: Context) { view.isHidden = hidden; player.webView.ignoresMouse = covered }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WKWebView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 480, height: proposal.height ?? 270)
    }
}
