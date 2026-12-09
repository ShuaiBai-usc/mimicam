// A muted video that loops, optionally only a time range of the file.
// Owner: P5. Used by Take review for the Original and Yours clips.

import AVFoundation
import SwiftUI

struct LoopingVideo: UIViewRepresentable {
    let url: URL
    /// Seconds within the file; nil plays the whole file.
    var range: ClosedRange<Double>?

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.play(url: url, range: range)
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {}

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.stop()
    }

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        private var looper: AVPlayerLooper?

        func play(url: URL, range: ClosedRange<Double>?) {
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer()
            player.isMuted = true
            if let range, range.upperBound > range.lowerBound {
                let start = CMTime(seconds: range.lowerBound, preferredTimescale: 600)
                let end = CMTime(seconds: range.upperBound, preferredTimescale: 600)
                looper = AVPlayerLooper(player: player, templateItem: item,
                                        timeRange: CMTimeRange(start: start, end: end))
            } else {
                looper = AVPlayerLooper(player: player, templateItem: item)
            }
            playerLayer.player = player
            playerLayer.videoGravity = .resizeAspectFill
            player.play()
        }

        func stop() {
            playerLayer.player?.pause()
            looper = nil
            playerLayer.player = nil
        }
    }
}
