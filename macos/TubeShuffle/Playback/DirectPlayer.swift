import AppKit
import WebKit
import CoreFoundation

// The retained player view. While another page is drawn over it (the playlist grid
// during playback) it stays mounted and visible to WebKit, but must not take clicks
// meant for what is on top: SwiftUI's allowsHitTesting does not reach AppKit hit testing.
final class CoverableWebView: WKWebView {
    var ignoresMouse = false
    override func hitTest(_ point: NSPoint) -> NSView? { ignoresMouse ? nil : super.hitTest(point) }
}

// Owns one web view for the coordinator's lifetime. Generations attribute callbacks
// to coordinator loads, not authenticated remote video identity; the top-level API
// script can still forge messages. Main-frame/origin checks remain essential.
//
// Later items load into the same iframe. Since Safari 27.3, WebKit refuses to start
// audible playback in a hidden page (window minimized or covered, app hidden, Focus)
// without a click, unless that same document was playing within the last 10 seconds.
// A new iframe per item never qualifies: the queue would advance without playing.
@MainActor
final class DirectPlayer: NSObject, WKNavigationDelegate {
    enum Event { case iframeReady, ready(Int), state(Int, Int), error(Int, Int), autoplayBlocked(Int), webContentTerminated, failure }
    var onEvent: ((Event) -> Void)?
    let webView: CoverableWebView
    /// Volume (0...1) the player starts at; later items keep the last one set.
    var initialVolume: Double = 1
    /// Tests replace YouTube's API with a local stand-in.
    var apiScript = "https://www.youtube.com/iframe_api"
    private let proxy = MessageProxy()
    private let origin = "https://com.tubeshuffle.playbacklab"
    private var initialNavigation = true
    private enum Lifecycle { case idle, started, stopped }
    private var lifecycle = Lifecycle.idle
    // Generation 1 is the initial fixture. The coordinator supplies strictly larger
    // generations for later items, before issuing commands for that occurrence.
    private(set) var generation = 1
    private let maximumGeneration = 9_007_199_254_740_991

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = CoverableWebView(frame: .zero, configuration: configuration)
        super.init()
        proxy.owner = self
        configuration.userContentController.add(proxy, name: "events")
        webView.navigationDelegate = self
    }

    func start(videoID: String) -> Bool {
        guard lifecycle == .idle else { return false }
        guard videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil,
              Bundle.main.bundleIdentifier == "com.tubeshuffle.playbacklab",
              let base = URL(string: origin + "/") else { onEvent?(.failure); return false }
        lifecycle = .started
        let startingVolume = Int((min(1, max(0, initialVolume.isFinite ? initialVolume : 1)) * 100).rounded())
        webView.loadHTMLString("""
        <!doctype html><html><head><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body,#container {width:100%;height:100%;margin:0} #container iframe {display:block;width:100%;height:100%;border:0}</style></head>
        <body><div id="container"></div><script>
        let player = null, currentGeneration = 0, currentVideo = '', playerReady = false, switching = false, desiredVolume = \(startingVolume);
        function emit(type,value,generation) { window.webkit.messageHandlers.events.postMessage({type:type,value:value,generation:generation}); }
        function load(generation, videoId, autoplay) {
          if (!Number.isSafeInteger(generation) || generation <= currentGeneration) throw new Error('stale generation');
          currentGeneration = generation;
          currentVideo = videoId;
          switching = playerReady;
          if (switching) player.loadVideoById(videoId);
          else createPlayer(autoplay);
        }
        function createPlayer(autoplay) {
          if (player) { player.destroy(); player = null; }
          const container = document.getElementById('container');
          container.replaceChildren();
          const node = document.createElement('div');
          node.id = 'player-' + currentGeneration;
          container.appendChild(node);
          player = new YT.Player(node.id, {width:'100%',height:'100%',videoId:currentVideo,
            playerVars:{origin:'\(origin)',playsinline:1},
            events:{onReady:e=>{ if (e.target !== player) return; playerReady = true; player.setVolume(desiredVolume); emit('ready',null,currentGeneration); if (autoplay) player.playVideo(); },
              onStateChange:e=>forward('state',e.data,e.target),
              onError:e=>forward('error',e.data,e.target),
              onAutoplayBlocked:e=>forward('autoplayBlocked',null,e.target)}});
        }
        // After a load, callbacks can still be about the previous video. The new item
        // is ready, and its callbacks count, once the iframe names the video it asked for.
        function forward(type,value,target) {
          if (target !== player) return;
          if (switching) {
            if (!String(player.getVideoUrl()).includes(currentVideo)) return;
            switching = false;
            emit('ready',null,currentGeneration);
          }
          emit(type,value,currentGeneration);
        }
        function onYouTubeIframeAPIReady() {
          emit('iframeReady',null,null);
          load(1,'\(videoID)',false);
        }
        function command(kind,generation,value) {
          if (generation !== currentGeneration || !playerReady || switching) throw new Error('stale or not ready');
          if (kind === 'play') player.playVideo();
          else if (kind === 'pause') player.pauseVideo();
          else if (kind === 'seek') player.seekTo(value,true);
          else if (kind === 'volume') { desiredVolume = value; player.setVolume(value); }
          // YouTube drops both values on every load; 0 means not known yet.
          else if (kind === 'time') return player.getCurrentTime() || 0;
          else if (kind === 'duration') return player.getDuration() || 0;
          else throw new Error('unknown command');
        }
        </script><script src="\(apiScript)" onerror="emit('failure',null,null)"></script></body></html>
        """, baseURL: base)
        return true
    }

    func stop() {
        guard lifecycle != .stopped else { return }
        lifecycle = .stopped
        onEvent = nil
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "events")
        webView.navigationDelegate = nil
        webView.loadHTMLString("<html><body></body></html>", baseURL: nil)
    }

    private func evaluate(_ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { [weak self] value, error in
                if let error {
                    if DirectPlayer.isProcessTermination(error) { self?.onEvent?(.webContentTerminated) }
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: value)
                }
            }
        }
    }
    func play(generation: Int) async throws {
        guard generation == self.generation else { throw BridgeError.invalid }
        _ = try await evaluate("command('play',\(generation))")
    }
    func pause(generation: Int) async throws {
        guard generation == self.generation else { throw BridgeError.invalid }
        _ = try await evaluate("command('pause',\(generation))")
    }
    func setVolume(_ volume: Double, generation: Int) async throws {
        guard generation == self.generation, volume.isFinite, (0...1).contains(volume) else { throw BridgeError.invalid }
        _ = try await evaluate("command('volume',\(generation),\(volume * 100))")
    }
    func load(videoID: String, generation: Int) async throws {
        guard generation > self.generation, generation <= maximumGeneration,
              videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { throw BridgeError.invalid }
        self.generation = generation
        _ = try await evaluate("load(\(generation),'\(videoID)',true)")
    }
    func seek(to value: Double, generation: Int) async throws {
        guard generation == self.generation, value.isFinite && value >= 0 else { throw BridgeError.invalid }
        _ = try await evaluate("command('seek',\(generation),\(value))")
    }
    func getCurrentTime(generation: Int) async throws -> Double { try await number("time", generation: generation) }
    func getDuration(generation: Int) async throws -> Double { try await number("duration", generation: generation) }
    private func number(_ name: String, generation: Int) async throws -> Double {
        guard generation == self.generation else { throw BridgeError.invalid }
        guard let value = try await evaluate("command('\(name)',\(generation))") as? NSNumber,
              CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite else { throw BridgeError.invalid }
        return value.doubleValue
    }
    private enum BridgeError: Error { case invalid }

    fileprivate func receive(_ message: WKScriptMessage) {
        let frame = message.frameInfo, security = frame.securityOrigin
        guard message.webView === webView, message.name == "events", frame.isMainFrame,
              security.protocol == "https", security.host == "com.tubeshuffle.playbacklab",
              security.port == 0 || security.port == 443,
              let body = message.body as? [String: Any], Set(body.keys) == Set(["type", "value", "generation"]),
              let type = body["type"] as? String else { return }
        if type == "iframeReady" || type == "failure" {
            guard body["value"] is NSNull, body["generation"] is NSNull else { return }
            onEvent?(type == "iframeReady" ? .iframeReady : .failure)
            return
        }
        guard let number = body["generation"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
              number.doubleValue.rounded() == number.doubleValue,
              number.doubleValue == Double(generation) else { return }
        switch type {
        case "ready", "autoplayBlocked":
            guard body["value"] is NSNull else { return }
            switch type {
            case "ready": onEvent?(.ready(generation))
            default: onEvent?(.autoplayBlocked(generation))
            }
        case "state", "error":
            guard let value = body["value"] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                  value.doubleValue.isFinite, value.doubleValue.rounded() == value.doubleValue,
                  value.doubleValue >= -1, value.doubleValue <= 1000 else { return }
            let code = value.intValue
            guard type != "state" || [-1, 0, 1, 2, 3, 5].contains(code) else { return }
            onEvent?(type == "state" ? .state(generation, code) : .error(generation, code))
        default: return
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let target = action.targetFrame else { decisionHandler(.cancel); return }
        if target.isMainFrame {
            let allowed = initialNavigation && url.absoluteString == origin + "/"
            if allowed { initialNavigation = false }
            decisionHandler(allowed ? .allow : .cancel)
        } else { decisionHandler(url.scheme == "https" || url.absoluteString == "about:blank" ? .allow : .cancel) }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { initialNavigation = false }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { navigationFailed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { navigationFailed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onEvent?(.webContentTerminated) }

    private func navigationFailed(_ error: Error) {
        onEvent?(Self.isProcessTermination(error) ? .webContentTerminated : .failure)
    }

    private static func isProcessTermination(_ error: Error) -> Bool {
        (error as? WKError)?.code == .webContentProcessTerminated
    }

    deinit { webView.configuration.userContentController.removeScriptMessageHandler(forName: "events") }
}

private final class MessageProxy: NSObject, WKScriptMessageHandler {
    weak var owner: DirectPlayer?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        owner?.receive(message)
    }
}
