import AMRKit
import AVFoundation
import SwiftUI
import UIKit

/// Muted seamless looping `.mp4` / HLS `.m3u8` Motion Artwork overlay matching PWA
/// `23-gestures-resize-and-motion-video.js` (`#player-motion-video` & `#standby-motion-video`).
struct MotionArtworkOverlayView: View {
    let videoURL: URL
    let headers: [String: String]
    let isPlaying: Bool
    var cornerRadius: CGFloat = 16
    var showBadge: Bool = false

    @State private var isReadyToDisplay = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LoopingPlayerUIViewRepresentable(
                videoURL: videoURL,
                headers: headers,
                isPlaying: isPlaying,
                isReady: $isReadyToDisplay
            )
            .opacity(isReadyToDisplay ? 1.0 : 0.0)
            .animation(.easeInOut(duration: 0.55), value: isReadyToDisplay)

            if showBadge && isReadyToDisplay {
                Text(AMRLocalization.string("motion.live_cover", en: "✦ LIVE ARTWORK", ru: "✦ ЖИВАЯ ОБЛОЖКА"))
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.62), in: Capsule())
                    .overlay(Capsule().stroke(Color(red: 0.39, green: 0.82, blue: 1.0).opacity(0.36), lineWidth: 1))
                    .padding(10)
                    .transition(.opacity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .allowsHitTesting(false)
    }
}

private struct LoopingPlayerUIViewRepresentable: UIViewRepresentable {
    let videoURL: URL
    let headers: [String: String]
    let isPlaying: Bool
    @Binding var isReady: Bool

    func makeUIView(context: Context) -> LoopingVideoContainerUIView {
        let view = LoopingVideoContainerUIView()
        view.configure(url: videoURL, headers: headers, isPlaying: isPlaying) { ready in
            Task { @MainActor in
                isReady = ready
            }
        }
        return view
    }

    func updateUIView(_ uiView: LoopingVideoContainerUIView, context: Context) {
        uiView.configure(url: videoURL, headers: headers, isPlaying: isPlaying) { ready in
            Task { @MainActor in
                if isReady != ready {
                    isReady = ready
                }
            }
        }
    }

    static func dismantleUIView(_ uiView: LoopingVideoContainerUIView, coordinator: ()) {
        uiView.teardown()
    }
}

private final class LoopingVideoContainerUIView: UIView {
    private struct PendingConfiguration {
        let url: URL
        let headers: [String: String]
        let onReadyChanged: @Sendable (Bool) -> Void
    }

    private let playerLayer = AVPlayerLayer()
    private var player: AVPlayer?
    private var readyObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    nonisolated(unsafe) private var lifecycleObservers: [NSObjectProtocol] = []
    private var currentURL: URL?
    private var pendingConfiguration: PendingConfiguration?
    private var shouldBePlaying = false
    private var isApplicationActive: Bool = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        playerLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(playerLayer)
        isApplicationActive = UIApplication.shared.applicationState == .active
        registerLifecycleObservers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for token in lifecycleObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }

    private func registerLifecycleObservers() {
        let nc = NotificationCenter.default
        lifecycleObservers.append(
            nc.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.suspendForInactiveState()
                }
            }
        )
        lifecycleObservers.append(
            nc.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.suspendForInactiveState()
                }
            }
        )
        lifecycleObservers.append(
            nc.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resumeForActiveState()
                }
            }
        )
    }

    /// Tears down `AVPlayer` synchronously before `runningboardd` transitions the process to background,
    /// preventing `FigApplicationStateMonitor err=-19431` and freeing hardware video decoders while locked.
    private func suspendForInactiveState() {
        isApplicationActive = false
        pendingConfiguration?.onReadyChanged(false)
        destroyPlayerInstance()
    }

    private func resumeForActiveState() {
        isApplicationActive = UIApplication.shared.applicationState == .active
        guard isApplicationActive, let config = pendingConfiguration else { return }
        configure(
            url: config.url,
            headers: config.headers,
            isPlaying: shouldBePlaying,
            onReadyChanged: config.onReadyChanged
        )
    }

    func configure(
        url: URL,
        headers: [String: String],
        isPlaying: Bool,
        onReadyChanged: @escaping @Sendable (Bool) -> Void
    ) {
        shouldBePlaying = isPlaying
        pendingConfiguration = PendingConfiguration(
            url: url,
            headers: headers,
            onReadyChanged: onReadyChanged
        )
        isApplicationActive = UIApplication.shared.applicationState == .active

        // Never instantiate `AVPlayer` or call `play()` while inactive/backgrounded
        // (`PlayerRemoteXPC err=-12860` when `UIBackgroundModes: audio` keeps the process awake).
        guard isApplicationActive else {
            onReadyChanged(false)
            destroyPlayerInstance()
            return
        }

        if currentURL != url {
            destroyPlayerInstance()
            currentURL = url
            onReadyChanged(false)

            var assetOptions: [String: Any] = [:]
            if !headers.isEmpty {
                assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = headers
            }
            let asset = AVURLAsset(url: url, options: assetOptions)
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 6.0

            let avPlayer = AVPlayer(playerItem: item)
            avPlayer.isMuted = true
            avPlayer.allowsExternalPlayback = false
            avPlayer.actionAtItemEnd = .none
            avPlayer.preventsDisplaySleepDuringVideoPlayback = false
            avPlayer.audiovisualBackgroundPlaybackPolicy = .pauses
            avPlayer.automaticallyWaitsToMinimizeStalling = true

            playerLayer.player = avPlayer
            self.player = avPlayer

            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
                onReadyChanged(layer.isReadyForDisplay)
            }

            itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                if observedItem.status == .failed {
                    onReadyChanged(false)
                } else if observedItem.status == .readyToPlay {
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.shouldBePlaying,
                              self.isApplicationActive,
                              UIApplication.shared.applicationState == .active else { return }
                        self.player?.play()
                    }
                }
            }

            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self,
                          self.isApplicationActive,
                          UIApplication.shared.applicationState == .active,
                          let activePlayer = self.player else { return }
                    activePlayer.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                        Task { @MainActor [weak self] in
                            guard finished,
                                  let self,
                                  self.shouldBePlaying,
                                  self.isApplicationActive,
                                  UIApplication.shared.applicationState == .active else { return }
                            self.player?.play()
                        }
                    }
                }
            }
        }

        if isPlaying && UIApplication.shared.applicationState == .active {
            player?.play()
        } else {
            player?.pause()
        }
    }

    private func destroyPlayerInstance() {
        readyObservation?.invalidate()
        readyObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        playerLayer.player = nil
        player?.replaceCurrentItem(with: nil)
        player = nil
        currentURL = nil
    }

    func teardown() {
        pendingConfiguration = nil
        shouldBePlaying = false
        for token in lifecycleObservers {
            NotificationCenter.default.removeObserver(token)
        }
        lifecycleObservers.removeAll()
        destroyPlayerInstance()
    }
}
