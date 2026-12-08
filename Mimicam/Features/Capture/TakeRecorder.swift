// Writes a take: the clean camera feed (ARFrame.capturedImage, no overlays)
// plus the AR session's audio, to a .mov file.
// Every method runs on the AR session's delegate queue (ARCaptureService.queue).
// Owner: P4. Task card: Docs/tasks/P4-05.md
//
// Fallback if this misbehaves on a device (task card): stop the AR session once
// the phone is aligned and record with AVCaptureSession instead.

import ARKit
import AVFoundation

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

    var isRecording: Bool { pendingURL != nil }

    /// The writer is created on the next frame, once the frame size is known.
    func begin(url: URL) {
        pendingURL = url
        sessionStarted = false
    }

    func append(frame: ARFrame) {
        guard let url = pendingURL else { return }
        if writer == nil { setUpWriter(url: url, pixelBuffer: frame.capturedImage) }
        guard let writer, let videoInput, let adaptor, writer.status == .writing else { return }
        let time = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
        if !sessionStarted {
            writer.startSession(atSourceTime: time)
            sessionStarted = true
        }
        if videoInput.isReadyForMoreMediaData {
            adaptor.append(frame.capturedImage, withPresentationTime: time)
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
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)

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
}
