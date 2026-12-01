import AVFoundation
import SwiftUI
import UIKit

/// Muted seamless looping `.mp4` Motion Artwork overlay using `AVPlayerLooper` + `AVQueuePlayer`,
/// matching PWA `23-gestures-resize-and-motion-video.js`.
struct MotionArtworkOverlayView: View {
    let videoURL: URL
    let headers: [String: String]
    let isPlaying: Bool
    var cornerRadius: CGFloat = 22
    var showBadge: Bool = true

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
            .animation(.easeInOut(duration: 0.45), value: isReadyToDisplay)

            if showBadge && isReadyToDisplay {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles.tv.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text("MOTION")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(.ultraThinMaterial, in: Capsule())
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
    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var readyObservation: NSKeyValueObservation?
    private var currentURL: URL?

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
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            let newLooper = AVPlayerLooper(player: player, templateItem: item)

            playerLayer.player = player
            self.queuePlayer = player
            self.looper = newLooper

            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
                onReadyChanged(layer.isReadyForDisplay)
            }
        }

        if isPlaying {
            queuePlayer?.play()
        } else {
            queuePlayer?.pause()
        }
    }

    func teardown() {
        readyObservation?.invalidate()
        readyObservation = nil
        looper?.disableLooping()
        looper = nil
        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        queuePlayer = nil
        playerLayer.player = nil
        currentURL = nil
    }
}
