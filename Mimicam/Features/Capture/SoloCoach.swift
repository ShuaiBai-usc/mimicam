// Self-shoot mode's coach (fixed shots with a person on camera, see CaptureView):
// once the phone is on its stand and the person steps in, it turns the
// person-versus-stand-in comparison into one cue at a time and says it aloud,
// because the person in front of the phone cannot read the screen.
// Owner: P4. Plan: Docs "P4 技术路线调研" section 0.4A.
//
// DESIGN-GAP: spoken cues and their pill texts are not in Figma.

import AVFoundation

/// One instruction for the person in front of the phone, from their point of view.
enum SoloCue: Equatable {
    case stepIn, stepLeft, stepRight, closer, back, holdStill

    var text: String {
        switch self {
        case .stepIn: "Step onto the ring"
        case .stepLeft: "Step to your left"
        case .stepRight: "Step to your right"
        case .closer: "Come a little closer"
        case .back: "Step back a little"
        case .holdStill: "Hold still"
        }
    }

    var systemImage: String {
        switch self {
        case .stepIn: "figure.walk"
        case .stepLeft, .stepRight: "arrow.left.and.right"
        case .closer, .back: "arrow.up.and.down"
        case .holdStill: "checkmark"
        }
    }

    /// Sideways first, then distance. The person faces the phone, so the screen's
    /// right is their left.
    static func from(_ fit: PersonFit?) -> SoloCue {
        guard let fit, fit.detected else { return .stepIn }
        if fit.dx > PersonFit.lateralTolerance { return .stepLeft }
        if fit.dx < -PersonFit.lateralTolerance { return .stepRight }
        if let ratio = fit.sizeRatio {
            if ratio < 1 - PersonFit.sizeTolerance { return .closer }
            if ratio > 1 + PersonFit.sizeTolerance { return .back }
        }
        return .holdStill
    }
}

/// Speaks cues through the phone's speaker, without repeating itself too often.
@MainActor
final class VoiceCoach {
    private let synthesizer = AVSpeechSynthesizer()
    private var lastText: String?
    private var lastTime = Date.distantPast

    /// `now` interrupts whatever is being said (countdown numbers).
    func say(_ text: String, now: Bool = false) {
        let time = Date()
        if !now {
            // The same cue at most every 4 s, any cue at most every 1.5 s.
            if text == lastText, time.timeIntervalSince(lastTime) < 4 { return }
            if time.timeIntervalSince(lastTime) < 1.5 { return }
        }
        prepareAudio()
        if now || synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
        lastText = text
        lastTime = time
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        lastText = nil
    }

    /// ARKit records audio for the take, so play through the speaker alongside it.
    private func prepareAudio() {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord || !session.categoryOptions.contains(.defaultToSpeaker) else { return }
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
        try? session.setActive(true)
    }
}
