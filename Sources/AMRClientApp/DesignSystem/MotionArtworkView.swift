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
    private let playerLayer = AVPlayerLayer()
    private var player: AVPlayer?
    private var readyObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var currentURL: URL?
    private var shouldBePlaying = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        playerLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }

    func configure(
        url: URL,
        headers: [String: String],
        isPlaying: Bool,
        onReadyChanged: @escaping @Sendable (Bool) -> Void
    ) {
        shouldBePlaying = isPlaying

        if currentURL != url {
            teardown()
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
            avPlayer.actionAtItemEnd = .none
            avPlayer.preventsDisplaySleepDuringVideoPlayback = false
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
                        guard let self, self.shouldBePlaying else { return }
                        self.player?.play()
                    }
                }
            }

            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                guard let self, let activePlayer = self.player else { return }
                activePlayer.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    guard let self, self.shouldBePlaying else { return }
                    self.player?.play()
                }
            }
        }

        if isPlaying {
            player?.play()
        } else {
            player?.pause()
        }
    }

    func teardown() {
        readyObservation?.invalidate()
        readyObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        playerLayer.player = nil
        currentURL = nil
    }
}
