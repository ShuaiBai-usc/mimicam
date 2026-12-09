// Writes a take: the clean camera feed (ARFrame.capturedImage, no overlays)
// plus the AR session's audio, to a .mov file.
// Every method runs on the AR session's delegate queue (ARCaptureService.queue).
// Owner: P4. Task card: Docs/tasks/P4-05.md
//
// Fallback if this misbehaves on a device (task card): stop the AR session once
// the phone is aligned and record with AVCaptureSession instead.

import ARKit
import AVFoundation
import CoreImage

final class TakeRecorder {
    enum RecorderError: Error {
        case notStarted
        case writerFailed
    }

    private var pendingURL: URL?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sessionStarted = false
    /// Digital zoom for this take, fixed when the writer is set up.
    private var zoom: Double = 1
    private lazy var context = CIContext(options: [.cacheIntermediates: false])

    var isRecording: Bool { pendingURL != nil }

    /// The writer is created on the next frame, once the frame size is known.
    func begin(url: URL) {
        pendingURL = url
        sessionStarted = false
    }

    /// `zoom` above 1 crops the center of the frame and scales it back up (digital zoom
    /// to the plan's lens). It is read once, when the take's writer is set up.
    func append(frame: ARFrame, zoom: Double = 1) {
        guard let url = pendingURL else { return }
        if writer == nil {
            self.zoom = zoom
            setUpWriter(url: url, pixelBuffer: frame.capturedImage)
        }
        guard let writer, let videoInput, let adaptor, writer.status == .writing else { return }
        let time = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
        if !sessionStarted {
            writer.startSession(atSourceTime: time)
            sessionStarted = true
        }
        if videoInput.isReadyForMoreMediaData, let buffer = zoomed(frame.capturedImage, pool: adaptor.pixelBufferPool) {
            adaptor.append(buffer, withPresentationTime: time)
        }
    }

    /// ARKit stamps audio and frames with the same host clock, so audio lines up
    /// with the session started at the first video frame.
    func append(audio sampleBuffer: CMSampleBuffer) {
        guard sessionStarted, let audioInput, audioInput.isReadyForMoreMediaData else { return }
        audioInput.append(sampleBuffer)
    }

    func finish(completion: @escaping (Result<URL, Error>) -> Void) {
        defer {
            writer = nil
            videoInput = nil
            audioInput = nil
            adaptor = nil
            pendingURL = nil
            sessionStarted = false
            zoom = 1
        }
        guard let writer, sessionStarted else {
            writer?.cancelWriting()
            completion(.failure(RecorderError.notStarted))
            return
        }
        let url = writer.outputURL
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        writer.finishWriting { [writer] in
            if writer.status == .completed {
                completion(.success(url))
            } else {
                completion(.failure(writer.error ?? RecorderError.writerFailed))
            }
        }
    }

    private func setUpWriter(url: URL, pixelBuffer: CVPixelBuffer) {
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else {
            pendingURL = nil
            return
        }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: CVPixelBufferGetWidth(pixelBuffer),
            AVVideoHeightKey: CVPixelBufferGetHeight(pixelBuffer),
        ])
        video.expectsMediaDataInRealTime = true
        // The sensor image is landscape; rotate so the take plays upright in portrait.
        video.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: CVPixelBufferGetWidth(pixelBuffer),
            kCVPixelBufferHeightKey as String: CVPixelBufferGetHeight(pixelBuffer),
        ])

        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44_100,
            AVEncoderBitRateKey: 64_000,
        ])
        audio.expectsMediaDataInRealTime = true

        if writer.canAdd(video) { writer.add(video) }
        if writer.canAdd(audio) { writer.add(audio) }
        guard writer.startWriting() else {
            pendingURL = nil
            return
        }
        self.writer = writer
        self.videoInput = video
        self.audioInput = audio
        self.adaptor = adaptor
    }

    /// The frame itself at 1x; otherwise its center, cropped by `zoom` and scaled back up.
    private func zoomed(_ buffer: CVPixelBuffer, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        guard zoom > 1.01 else { return buffer }
        guard let pool else { return buffer }
        var output: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output)
        guard let output else { return buffer }
        let image = CIImage(cvPixelBuffer: buffer)
        let extent = image.extent
        let crop = CGRect(x: extent.midX - extent.width / (2 * zoom), y: extent.midY - extent.height / (2 * zoom),
                          width: extent.width / zoom, height: extent.height / zoom)
        let scaled = image.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(zoom), y: CGFloat(zoom)))
        context.render(scaled, to: output)
        return output
    }
}
